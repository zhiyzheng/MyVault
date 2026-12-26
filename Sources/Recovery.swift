import CryptoKit
import Foundation

enum Recovery {
    static func passwordKeyForFile(_ layout:Layout,_ p:String) throws -> SymmetricKey {
        guard let env=layout.envelope else {throw Problem("旧版密文不能仅凭密码恢复。请先使用原仓库或对应 .mvkey 解锁并升级。")}
        return try env.withPassword(p)
    }
    static func extract(_ input:URL,_ out:URL,_ p:String,check:()throws->Void={}) throws {
        let f=try Disk(input), layout=try Layout(f)
        let key=try passwordKeyForFile(layout,p)
        try layout.validateType(out.suffixName)
        try check()
        if layout.office {
            let clear=try officeData(f,layout,key)
            try f.unchanged();try check()
            try staged(out){h,_ in try h.write(contentsOf:clear);try check()}
        } else {
            try StreamReader(f,StreamKey(layout,key)).extract(out,check:check)
        }
    }
    private static func officeData(_ f:Disk,_ layout:Layout,_ key:SymmetricKey) throws -> Data {
        try require(f.rev.size<=maxSize+layout.skip+108,"Office 文件超出限制。")
        return try FileKey(layout,key).unpack(f.get(0,f.rev.size))
    }
    // Authorize the old header, copy only ciphertext, authenticate the entire
    // staged result with both slots, then commit if the source is unchanged.
    @discardableResult
    static func update(_ url:URL,_ v:Vault,_ root:SymmetricKey,check:()throws->Void={}) throws -> Bool {
        try check()
        let f=try Disk(url),old=try Layout(f)
        try old.validateType(url.original.suffixName)
        let dek=try old.access(v,root)
        guard let base=v.recovery else {throw Problem("请用主密码重新解锁。")}
        func verify(_ file:Disk,_ layout:Layout) throws {
            guard let box=layout.envelope else {throw Problem("缺少恢复信息。")}
            try require(try box.withVault(v,root)==dek && box.withBase(base)==dek,"双通道验证失败。")
            if layout.office {_=try officeData(file,layout,dek)}
            else {_=try StreamReader(file,StreamKey(layout,dek)).hash(check:check)}
            try check()
        }
        if old.envelope?.salt==v.salt {
            try verify(f,old);try f.unchanged()
            return false
        }
        let env=try Envelope.make(old.id,dek,v,root)
        try staged(url,replace:f.rev){h,tmp in
            try h.write(contentsOf:env.raw)
            for offset in stride(from:old.skip,to:f.rev.size,by:chunk) {
                try check()
                try autoreleasepool {try h.write(contentsOf:f.get(offset,min(chunk,f.rev.size-offset)))}
            }
            try h.synchronize()
            let copy=try Disk(tmp),layout=try Layout(copy)
            try require(layout.envelope?.raw==env.raw && layout.id==old.id,"密文头回读失败。")
            try verify(copy,layout)
            try f.unchanged();try check()
        }
        return true
    }
}
