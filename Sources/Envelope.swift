import CryptoKit
import Foundation

// MYV3: magic | KDF salt | random file salt | vault slot | password slot | header tag.
// The inner MYV1/MYV2 identity is authenticated by both slots. No vault root in the file.
struct Envelope {
    static let magic = Data("MYV3".utf8)
    static let length = 184
    let raw: Data
    let identity: Data
    var salt: Data { raw.subdata(in:4..<20) }
    var nonce: Data { raw.subdata(in:20..<36) }
    var binding: Data { raw.prefix(36) + identity }

    static func derive(_ key:SymmetricKey,_ salt:Data,_ label:String) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial:key,salt:salt,info:Data(("MyVault/v3/"+label).utf8),outputByteCount:32)
    }
    static func passwordBase(_ kdf:SymmetricKey,_ salt:Data)->SymmetricKey {
        derive(kdf,salt,"password-only")
    }
    static func make(_ id:Data,_ key:SymmetricKey,_ v:Vault,_ root:SymmetricKey) throws -> Envelope {
        guard let recovery=v.recovery else {throw Problem("请使用主密码解锁后再加密，并重新启用 Touch ID。")}
        let random=bytes(SymmetricKey(size:.bits128))
        var header=magic+v.salt+random
        let aad=header+id
        header += try seal(bytes(key),derive(root,random,"vault"),aad)
        header += try seal(bytes(key),derive(recovery,random,"file"),aad)
        header += try seal(Data(),derive(key,random,"check"),header+id)
        let env=Envelope(raw:header,identity:id)
        try require(try env.withVault(v,root)==key && env.withBase(recovery)==key,"文件双通道自检失败。")
        return env
    }
    private func openSlot(_ start:Int,_ k:SymmetricKey) throws -> SymmetricKey {
        let dek=try SymmetricKey(data:unseal(raw.subdata(in:start..<(start+60)),k,binding))
        _=try unseal(Data(raw.suffix(28)),Self.derive(dek,nonce,"check"),raw.prefix(156)+identity)
        return dek
    }
    func withVault(_ v:Vault,_ root:SymmetricKey) throws -> SymmetricKey {
        try require(identity.dropFirst(4).prefix(36)==Data(v.id.uuidString.utf8),"不属于当前仓库。可尝试仅凭密码恢复。")
        return try openSlot(36,Self.derive(root,nonce,"vault"))
    }
    func withBase(_ base:SymmetricKey) throws -> SymmetricKey {
        try openSlot(96,Self.derive(base,nonce,"file"))
    }
    func withPassword(_ p:String) throws -> SymmetricKey {
        try withBase(Self.passwordBase(passwordKey(p,salt),salt))
    }
}

struct Layout {
    let id:Data, envelope:Envelope?
    var office:Bool {id.count==80}
    var skip:Int {envelope == nil ? 0:Envelope.length}
    init(_ d:Disk) throws {
        try self.init(d.get(0,min(Envelope.length+108,d.rev.size)))
    }
    init(_ data:Data) throws {
        let start=data.starts(with:Envelope.magic) ? Envelope.length:0
        let prefix=data.dropFirst(start)
        let n:Int
        if prefix.starts(with:Data("MYV1".utf8)) {n=80}
        else if prefix.starts(with:Data("MYV2".utf8)) {n=108}
        else {throw Problem("无法识别密文格式，或文件头损坏。")}
        try require(prefix.count>=n,"不完整的文件头。")
        let identity=Data(prefix.prefix(n))
        id=identity
        envelope=start==0 ? nil:Envelope(raw:Data(data.prefix(start)),identity:identity)
    }
    func access(_ v:Vault,_ root:SymmetricKey) throws -> SymmetricKey {
        if let envelope {return try envelope.withVault(v,root)}
        try require(id.dropFirst(4).prefix(36)==Data(v.id.uuidString.utf8),"旧文件不属于当前仓库。")
        let label=office ? "MyVault file v1":"MV2/file"
        return HKDF<SHA256>.deriveKey(inputKeyMaterial:root,salt:id,info:Data(label.utf8),outputByteCount:32)
    }
    func validateType(_ ext:String) throws {
        if office {
            try require(["docx","xlsx"].contains(ext) && id.suffix(4)==Data(ext.utf8),"请保留原 Office 扩展名。")
        } else {try require(id.suffix(32)==digest(Data(ext.lowercased().utf8)),"原始扩展名不匹配。")}
    }
}
