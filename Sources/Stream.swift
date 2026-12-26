import Foundation
import CryptoKit

let chunk = 1024*1024
func be(_ i:Int)->Data { var n = UInt64(i).bigEndian; return withUnsafeBytes(of:&n){Data($0)} }
extension URL {
    var suffixName:String { pathExtension.lowercased() }
    var original:URL { deletingPathExtension() }
    var office:Bool { ["docx","xlsx"].contains(suffixName) }
}
struct Revision:Equatable {
    let inode:UInt64, size:Int, sec:Int, nano:Int, dev:Int32
    init(_ s:stat) throws {
        try require(s.st_mode & S_IFMT == S_IFREG && s.st_size >= 0 && s.st_size < (1<<52),"仅处理普通文件，不跟随符号链接。")
        inode=s.st_ino;size=Int(s.st_size);sec=s.st_mtimespec.tv_sec;nano=s.st_mtimespec.tv_nsec;dev=s.st_dev
    }
    static func at(_ u:URL) throws -> Revision {
        var s=stat()
        try require(lstat(u.path,&s)==0,"文件不可用。")
        return try Revision(s)
    }
}
final class Disk {
    let handle:FileHandle, rev:Revision, url:URL
    init(_ url:URL) throws {
        self.url=url
        let fd=Darwin.open(url.path,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC)
        guard fd>=0 else {throw Problem("无法读取文件，或文件是符号链接。")}
        handle=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        var s=stat()
        try require(fstat(fd,&s)==0,"无法读取文件信息。")
        rev=try Revision(s)
    }
    func unchanged() throws {
        try require(try Revision.at(url)==rev,"文件发生变化，已停止写入。")
    }
    func get(_ offset:Int,_ n:Int) throws -> Data {
        try require(offset>=0 && n>=0 && offset<=rev.size-n,"文件长度不符。")
        if n==0 {return Data()}
        var result=Data(count:n)
        try result.withUnsafeMutableBytes{ buf in
            var pos=0
            while pos<n {
                let k=pread(handle.fileDescriptor,buf.baseAddress!.advanced(by:pos),n-pos,off_t(offset+pos))
                if k<0 && errno==EINTR {continue}
                try require(k>0,"无法读取完整数据。");pos+=k
            }
        }
        return result
    }
}

func staged(_ out:URL, replace:Revision?=nil, _ body:(FileHandle,URL)throws->Void) throws {
    let temp=out.deletingLastPathComponent().appendingPathComponent(".myvault-"+UUID().uuidString)
    let fd=Darwin.open(temp.path,O_CREAT|O_EXCL|O_WRONLY|O_CLOEXEC,0o600)
    guard fd>=0 else {throw Problem("不能在此目录写入。")}
    let h=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
    defer {try? h.close();try? fm.removeItem(at:temp)}
    try body(h,temp)
    try h.synchronize()
    try h.close()
    if let r=replace {
        try require(try Revision.at(out)==r,"检测到其他修改，未覆盖文件。")
        try require(rename(temp.path,out.path)==0,"无法提交更新。")
    } else {
        try require(renamex_np(temp.path,out.path,UInt32(RENAME_EXCL))==0,"已存在同名文件或目录不可写。")
    }
}

struct StreamKey {
    let prefix:Data, key:SymmetricKey, wrap:Data
    init(_ v:Vault,_ root:SymmetricKey,ext:String,id:UUID=UUID()) throws {
        prefix=Data(("MYV2"+v.id.uuidString+id.uuidString).utf8)+digest(Data(ext.lowercased().utf8))
        key=SymmetricKey(size:.bits256)
        wrap=try Envelope.make(prefix,key,v,root).raw
    }
    init(_ layout:Layout,_ dek:SymmetricKey) throws {
        try require(!layout.office,"不是分块文件。")
        prefix=layout.id;key=dek;wrap=layout.envelope?.raw ?? Data()
    }
    func store(_ url:URL,size:Int, replace:Revision?=nil, check:()throws->Void={}, get:(Int,Int)throws->Data) throws {
        let hdr=prefix+be(size)+bytes(SymmetricKey(size:.bits128))
        try staged(url,replace:replace){f,tmp in
            try f.write(contentsOf:wrap+hdr+seal(Data(),key,hdr))
            var hasher=SHA256()
            for offset in stride(from:0,to:size,by:chunk){
                try autoreleasepool {
                    let n=min(chunk,size-offset),raw=try get(offset,n)
                    try require(raw.count==n,"源文件读取中断。")
                    hasher.update(data:raw)
                    try f.write(contentsOf:seal(raw,key,hdr+be(offset)))
                }
            }
            try f.synchronize()
            let copy=try StreamReader(Disk(tmp),self)
            try require(try copy.hash()==Data(hasher.finalize()),"回读验证失败。")
            try check()
        }
    }
    func storeData(_ data:Data,to url:URL,replace:Revision?=nil) throws {
        try store(url,size:data.count,replace:replace){o,n in data.subdata(in:o..<(o+n))}
    }
    func storeFile(_ source:Disk,to url:URL,replace:Revision?=nil,check:()throws->Void={}) throws {
        try store(url,size:source.rev.size,replace:replace,check:{try source.unchanged();try check()}){o,n in try check();return try source.get(o,n)}
    }
}
final class StreamReader {
    let file:Disk, access:StreamKey, size:Int, header:Data
    private var recent: (Int,Data)?
    private let mutex=NSLock()
    convenience init(_ url:URL,_ v:Vault,_ root:SymmetricKey) throws {
        let f=try Disk(url)
        let layout=try Layout(f)
        try layout.validateType(url.original.suffixName)
        try self.init(f,StreamKey(layout,layout.access(v,root)))
    }
    init(_ disk:Disk,_ a:StreamKey) throws {
        let off=a.wrap.count
        try require(try disk.get(0,off)==a.wrap,"文件密钥信息已变化。")
        file=disk;access=a;header=try disk.get(off,132)
        try require(header.prefix(108)==a.prefix,"仓库或原始扩展名不匹配。")
        _=try unseal(disk.get(off+132,28),a.key,header)
        let n=header[108..<116].reduce(UInt64(0)) {($0<<8)|UInt64($1)}
        try require(n<1<<52,"文件过大。")
        size=Int(n)
        try require(disk.rev.size==off+160+size+((size+chunk-1)/chunk)*28,"文件不完整。")
    }
    func range(_ from:Int,_ count:Int)throws->Data{
        try require(count>=0 && from>=0 && from<=size-count,"读取超出范围。")
        mutex.lock();defer{mutex.unlock()}
        var o=from,result=Data()
        while o<from+count {
            let idx=o/chunk,start=idx*chunk
            if recent?.0 != idx {
                let data=try file.get(access.wrap.count+160+idx*(chunk+28),min(chunk,size-start)+28)
                recent=(idx,try unseal(data,access.key,header+be(start)))
            }
            let n=min(from+count-o,chunk-(o-start))
            result.append(recent!.1[(o-start)..<(o-start+n)]);o+=n
        }
        return result
    }
    func whole(_ limit:Int) throws->Data{
        try require(size<=limit,"超过内置查看器上限，请选择导出。")
        return try range(0,size)
    }
    func hash(check:()throws->Void={}) throws -> Data {
        var h=SHA256()
        for o in stride(from:0,to:size,by:chunk){try check();try autoreleasepool{h.update(data:try range(o,min(chunk,size-o)))}}
        return Data(h.finalize())
    }
    func extract(_ url:URL,check:()throws->Void={}) throws {
        try staged(url){h,_ in
            for o in stride(from:0,to:size,by:chunk) {
                try check()
                try autoreleasepool {try h.write(contentsOf:range(o,min(chunk,size-o)))}
            }
            try file.unchanged();try check()
        }
    }
}

enum Transfer {
    static func encrypt(_ u:URL,_ out:URL,_ v:Vault,_ root:SymmetricKey,check:()throws->Void={}) throws {
        try require(!["mv","mvkey"].contains(u.suffixName),"已加密文件及密钥备份不参与加密。")
        let inputRevision=try Revision.at(u)
        if u.office,let data=try? read(u,limit:maxSize), (try? Office.convert(data,"seal",u.suffixName,UUID().uuidString)) != nil {
            let k=try FileKey(root,v,u.suffixName)
            let b=try k.pack(data)
            try require(try k.unpack(b)==data,"加密未通过验证。")
            try check()
            try require(try Revision.at(u)==inputRevision,"原件已改变。")
            try writeChecked(b,to:out)
        } else {
            try StreamKey(v,root,ext:u.suffixName).storeFile(Disk(u),to:out,check:check)
        }
    }
    static func legacy(_ u:URL)->Bool { (try? Layout(Disk(u)).office)==true }
    static func decrypt(_ u:URL,_ out:URL,_ v:Vault,_ root:SymmetricKey,check:()throws->Void={}) throws {
        if legacy(u) {
            let b=try read(u),k=try FileKey(root,v,b)
            try require(out.suffixName==k.ext,"请保留原始扩展名。")
            let d=try k.unpack(b)
            try check();try writeChecked(d,to:out)
        } else {
            try require(out.suffixName==u.original.suffixName,"请保留原始扩展名。")
            try StreamReader(u,v,root).extract(out,check:check)
        }
    }
}
