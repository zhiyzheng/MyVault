import Foundation
import CryptoKit

// Only the active file key survives a lock. Keep MYV1 and MYV2 payloads unchanged in kind.
struct WorkKey {
    static let formats = ["csv","pptx","xlsm","docx","xlsx"]
    let ext:String, token:String, password:String
    private let office:FileKey?
    private let stream:StreamKey?
    var workExt:String {ext=="csv" ? "xlsx":ext}
    init(_ target:URL,_ v:Vault,_ root:SymmetricKey) throws {
        let layout=try Layout(Disk(target))
        let type=target.original.suffixName
        try require(Self.formats.contains(type),"此文件不支持加密工作副本。")
        try layout.validateType(type)
        let dek=try layout.access(v,root)
        ext=type
        if layout.office {
            let k=try FileKey(layout,dek)
            office=k;stream=nil;password=k.password;token=k.token
        } else {
            office=nil;stream=try StreamKey(layout,dek)
            token=digest(layout.id).map{String(format:"%02x",$0)}.joined()
            password=Data(HMAC<SHA256>.authenticationCode(for:Data("MyVault stream WPS v1".utf8),using:dek)).base64EncodedString()
        }
    }
    func content(_ url:URL) throws -> Data {
        if let office {return try office.unpack(read(url))}
        return try StreamReader(Disk(url),stream!).whole(ext=="csv" ? 8*1024*1024:maxSize)
    }
    func decoded(_ work:Data,original:Data) throws -> Data {
        if ext=="csv" || ext=="xlsm" {
            return try Office.convert(be(original.count)+original+work,"sync",ext,password)
        }
        return try Office.convert(work,"wps",ext,password)
    }
    func replace(_ raw:Data,_ target:URL,_ rev:Revision,_ expected:Data) throws {
        try require(raw.count<=maxSize,"文档超过 64 MiB。")
        if let office {
            let new=try office.pack(raw)
            try require(try office.unpack(new)==raw,"回写校验失败。")
            try writeChecked(new,to:target,replacing:expected)
        } else { try stream!.storeData(raw,to:target,replace:rev) }
    }
    func location(_ folder:URL)->URL {
        folder.appendingPathComponent(token).appendingPathComponent("MyVault-"+String(token.prefix(10))+"."+workExt)
    }
}

struct Session {
    let target:URL, file:URL, key:WorkKey
    var expected:Data, saved:Data
    var stamp:Date?
    var folder:URL {file.deletingLastPathComponent()}
    static func prepare(target:URL,folder:URL,vault:Vault,root:SymmetricKey) throws -> Session {
        let hash=try digest(read(target))
        let key=try WorkKey(target,vault,root)
        let raw=try key.content(target)
        let url=key.location(folder)
        try directory(url.deletingLastPathComponent())
        var saved:Data
        if fm.fileExists(atPath:url.path) {
            let old=try read(url)
            guard let candidate=try? key.decoded(old,original:raw),candidate==raw else {
                throw Problem("发现未同步的工作副本。请关闭 WPS 中的文档，再用「恢复副本」另存为新密文。")
            }
            saved=digest(old)
        } else {
            let encrypted=try Office.convert(raw,"seal",key.ext,key.password)
            try require(encrypted.count<=maxSize+1048576,"工作副本过大。")
            try writeChecked(encrypted,to:url)
            saved=digest(encrypted)
        }
        try require(try digest(read(target))==hash,"打开过程中原件已变化，请重试。")
        return Session(target:target,file:url,key:key,expected:hash,saved:saved)
    }
    static func recover(target:URL,folder:URL,vault:Vault,root:SymmetricKey,out:URL) throws {
        let key=try WorkKey(target,vault,root)
        _=try key.content(target)
        let url=key.location(folder)
        let old=try read(url)
        // Rescue the workbook itself when CSV cannot represent WPS edits.
        let raw=try Office.convert(old,"wps",key.workExt,key.password)
        try require(out.suffixName=="mv" && out.original.suffixName==key.workExt && raw.count<=maxSize,"恢复文件格式或大小不符。")
        if ["docx","xlsx"].contains(key.workExt) {
            let new=try FileKey(root,vault,key.workExt)
            try writeChecked(new.pack(raw),to:out)
            try require(try new.unpack(read(out))==raw,"恢复失败。")
        } else {
            try StreamKey(vault,root,ext:key.workExt).storeData(raw,to:out)
        }
        if try read(url)==old {
            let archive=url.deletingLastPathComponent().appendingPathComponent("Recovered-"+UUID().uuidString+"."+key.workExt)
            try fm.moveItem(at:url,to:archive)
        }
    }
    mutating func sync() throws -> Bool {
        let work=try read(file),h=digest(work)
        let rev=try Revision.at(target)
        let previous=try read(target)
        try require(digest(previous)==expected,"仓库文件被其他程序修改。已暂停同步，请关闭文档后恢复到新文件。")
        if h==saved {return false}
        let original=try key.content(target)
        let raw=try key.decoded(work,original:original)
        try require(try digest(read(file))==h && Revision.at(target)==rev,"写入期间文件发生变化，请重试。")
        if raw==original {saved=h;return false}
        let fallback=folder.appendingPathComponent("Previous.mv")
        let prior=fm.fileExists(atPath:fallback.path) ? try digest(read(fallback)):nil
        try writeChecked(previous,to:fallback,replacing:prior)
        try key.replace(raw,target,rev,expected)
        let newHash=try digest(read(target))
        try require(try key.content(target)==raw && digest(read(target))==newHash,"回写校验失败，工作副本已保留。")
        expected=newHash;saved=h
        return true
    }
    func finish() throws {
        try require(try digest(read(file))==saved && digest(read(target))==expected,"仍有未同步的修改，暂时无法结束。")
        try fm.removeItem(at:file)
        try? fm.removeItem(at:folder.appendingPathComponent("Previous.mv"))
    }
}
