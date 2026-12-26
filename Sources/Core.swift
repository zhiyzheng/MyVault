import Foundation
import CryptoKit
import CommonCrypto
import LocalAuthentication
import Security

struct Problem: LocalizedError {
    var errorDescription: String?
    init(_ s: String) { errorDescription = s }
}
func require(_ condition: Bool, _ message: String) throws {
    if !condition { throw Problem(message) }
}
let fm = FileManager.default
let maxSize = 64 * 1024 * 1024
func read(_ url: URL, limit: Int = maxSize + 1048576) throws -> Data {
    let fd = Darwin.open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
    guard fd >= 0 else { throw Problem("无法读取文件，或文件已移动。") }
    let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer { try? handle.close() }
    var st = stat()
    try require(fstat(fd, &st) == 0 && (st.st_mode & S_IFMT) == S_IFREG && st.st_size > 0 && st.st_size <= limit, "请选择普通文件，文档上限 64 MiB。")
    let data = try handle.read(upToCount: limit + 1) ?? Data()
    try require(data.count == st.st_size, "读取时文件发生了变化，请重试。")
    return data
}
func directory(_ dir: URL) throws {
    try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let a = try fm.attributesOfItem(atPath: dir.path)
    try require(a[.type] as? FileAttributeType == .typeDirectory && a[.ownerAccountID] as? UInt32 == getuid() && ((a[.posixPermissions] as? Int ?? 777) & 0o077) == 0, "工作目录权限不安全。")
}
func digest(_ data: Data) -> Data { Data(SHA256.hash(data:data)) }
func writeChecked(_ data: Data, to url: URL, replacing previous: Data? = nil) throws {
    let tmp = url.deletingLastPathComponent().appendingPathComponent(".myvault-" + UUID().uuidString)
    try data.write(to: tmp, options: .withoutOverwriting)
    defer { try? fm.removeItem(at: tmp) }
    let h = try FileHandle(forWritingTo: tmp)
    try h.synchronize()
    try h.close()
    try require(try read(tmp) == data, "磁盘写入校验失败。")
    if let previous {
        try require(try digest(read(url)) == previous, "目标已经改变。已暂停回写，请保留工作副本。")
        try require(rename(tmp.path, url.path) == 0, "无法替换文件，旧文件仍保留。")
    } else {
        try require(renamex_np(tmp.path, url.path, UInt32(RENAME_EXCL)) == 0, "目标已存在或无法写入，请选择新文件名。")
    }
}
func bytes(_ key: SymmetricKey) -> Data { key.withUnsafeBytes { Data($0) } }
func passwordKey(_ password:String, _ salt:Data) throws -> SymmetricKey {
    let p = Array(password.utf8)
    try require(!p.isEmpty && salt.count == 16, "请输入密码，或检查备份格式。")
    var out = [UInt8](repeating:0,count:32)
    let status = salt.withUnsafeBytes { s in
        p.withUnsafeBytes { b in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), b.bindMemory(to:CChar.self).baseAddress, p.count, s.bindMemory(to:UInt8.self).baseAddress,16,CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),600000,&out,32)
        }
    }
    try require(status == kCCSuccess, "密钥生成失败。")
    return SymmetricKey(data:out)
}
func seal(_ data:Data,_ key:SymmetricKey,_ aad:Data) throws -> Data {
    try AES.GCM.seal(data,using:key,authenticating:aad).combined!
}
func unseal(_ data:Data,_ key:SymmetricKey,_ aad:Data) throws -> Data {
    do { return try AES.GCM.open(AES.GCM.SealedBox(combined:data),using:key,authenticating:aad) }
    catch { throw Problem("密码不正确，或文件完整性校验失败。") }
}
struct Vault:Codable {
    let version:Int
    let id:UUID
    let salt:Data
    let box:Data
    // Active session only. Never serialize a password-derived wrapping key.
    var recovery:SymmetricKey? = nil
    enum CodingKeys:String,CodingKey {case version,id,salt,box}
    func activated(_ p:String) throws -> (Vault,SymmetricKey) {
        try require(version==1 && box.count==60,"密钥备份格式错误。")
        let kdf=try passwordKey(p,salt)
        let root=try SymmetricKey(data:unseal(box,kdf,Data(("MyVault1"+id.uuidString).utf8)))
        var live=self
        live.recovery=Envelope.passwordBase(kdf,salt)
        return (live,root)
    }
    static func create(_ password:String, id:UUID = UUID(), root:SymmetricKey = SymmetricKey(size:.bits256)) throws -> Vault {
        try require(password.count >= 12 && password.utf8.count <= 128,"主密码至少 12 个字符，最多 128 字节。")
        let salt = bytes(SymmetricKey(size:.bits128))
        let kdf=try passwordKey(password,salt)
        return try Vault(version:1,id:id,salt:salt,box:seal(bytes(root),kdf,Data(("MyVault1"+id.uuidString).utf8)),recovery:Envelope.passwordBase(kdf,salt))
    }
    func unlock(_ password:String) throws -> SymmetricKey {
        try require(version == 1 && box.count == 60, "密钥备份格式错误。")
        return try SymmetricKey(data:unseal(box,passwordKey(password,salt),Data(("MyVault1"+id.uuidString).utf8)))
    }
    static func load(_ u:URL) throws -> Vault { try JSONDecoder().decode(Self.self,from:read(u,limit:16384)) }
    func backup(_ u:URL,_ password:String) throws -> SymmetricKey {
        let expected = try unlock(password)
        try writeChecked(JSONEncoder().encode(self),to:u)
        let actual = try Vault.load(u).unlock(password)
        try require(bytes(expected) == bytes(actual),"备份恢复验证失败。")
        return actual
    }
}
struct Touch:Codable {
    let blob:Data, peer:Data, wrapped:Data
    static func derive(_ k: SecureEnclave.P256.KeyAgreement.PrivateKey, _ pub:Data,_ vault:Vault) throws -> SymmetricKey {
        let secret = try k.sharedSecretFromKeyAgreement(with:P256.KeyAgreement.PublicKey(x963Representation:pub))
        return secret.hkdfDerivedSymmetricKey(using:SHA256.self,salt:vault.salt,sharedInfo:Data("MyVault Touch 1".utf8),outputByteCount:32)
    }
    static func enroll(_ vault:Vault,_ root:SymmetricKey) throws -> Touch {
        let ctx = LAContext()
        guard SecureEnclave.isAvailable,ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,error:nil),ctx.biometryType == .touchID,
              let acl = SecAccessControlCreateWithFlags(nil,kSecAttrAccessibleWhenUnlockedThisDeviceOnly,[.privateKeyUsage,.biometryCurrentSet],nil) else { throw Problem("此设备没有可用的 Touch ID。") }
        ctx.localizedReason = "为 MyVault 启用 Touch ID"
        let k = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl:acl,authenticationContext:ctx)
        let temp = P256.KeyAgreement.PrivateKey()
        let secret = try temp.sharedSecretFromKeyAgreement(with:k.publicKey)
        let sym = secret.hkdfDerivedSymmetricKey(using:SHA256.self,salt:vault.salt,sharedInfo:Data("MyVault Touch 1".utf8),outputByteCount:32)
        guard let base=vault.recovery else {throw Problem("请先用密码解锁。")}
        let t = try Touch(blob:k.dataRepresentation,peer:temp.publicKey.x963Representation,wrapped:seal(bytes(root)+bytes(base),sym,vault.box))
        try require(try t.open(vault).1 == root,"Touch ID 校验失败。")
        return t
    }
    func open(_ vault:Vault) throws -> (Vault,SymmetricKey) {
        let ctx = LAContext()
        ctx.localizedReason = "解锁 MyVault"
        defer { ctx.invalidate() }
        let k = try SecureEnclave.P256.KeyAgreement.PrivateKey(dataRepresentation:blob, authenticationContext:ctx)
        let clear=try unseal(wrapped,Self.derive(k,peer,vault),vault.box)
        try require(clear.count==32 || clear.count==64,"Touch ID 数据异常。")
        var live=vault
        live.recovery=clear.count==64 ? SymmetricKey(data:clear.suffix(32)):nil
        return (live,SymmetricKey(data:clear.prefix(32)))
    }
}
struct FileKey {
    let header:Data, key:SymmetricKey, wrap:Data
    var ext:String { String(decoding:header.suffix(4),as:UTF8.self) }
    var token:String { digest(header).map{String(format:"%02x",$0)}.joined() }
    var password:String { Data(HMAC<SHA256>.authenticationCode(for:Data("WPS work v1".utf8),using:key)).base64EncodedString() }
    init(_ root:SymmetricKey,_ vault:Vault,_ ext:String,id:UUID = UUID()) throws {
        try require(["docx","xlsx"].contains(ext),"此版只支持 DOCX 和 XLSX。")
        header = Data(("MYV1"+vault.id.uuidString+id.uuidString+ext).utf8)
        key=SymmetricKey(size:.bits256)
        wrap=try Envelope.make(header,key,vault,root).raw
    }
    init(_ root:SymmetricKey,_ vault:Vault,_ data:Data) throws {
        let layout=try Layout(data)
        try self.init(layout,layout.access(vault,root))
    }
    init(_ layout:Layout,_ dek:SymmetricKey) throws {
        try require(layout.office,"不是 Office 工作文档。")
        header=layout.id;key=dek;wrap=layout.envelope?.raw ?? Data()
        try layout.validateType(ext)
    }
    func pack(_ raw:Data) throws -> Data {
        try require(raw.count <= maxSize,"文档超过 64 MiB，保留工作副本。")
        return try wrap + header + seal(raw,key,header)
    }
    func unpack(_ data:Data) throws -> Data {
        try require(data.starts(with:wrap+header),"文件标识不符。")
        return try unseal(Data(data.dropFirst(wrap.count+80)),key,header)
    }
}
enum Office {
    static var script: URL = Bundle.main.resourceURL!.appendingPathComponent("office.py")
    static func convert(_ data:Data,_ op:String,_ ext:String,_ pw:String) throws -> Data {
        try require(!pw.isEmpty && pw.utf8.count < 100 && !pw.contains("\n") && !pw.contains("\r"),"文件密码格式错误。")
        let p = Process(), input = Pipe(), output = Pipe()
        p.executableURL = URL(fileURLWithPath:"/usr/bin/python3")
        p.arguments = ["-I","-S","-B",script.path,op,ext]
        p.environment = ["PATH":"/usr/bin:/bin","LC_CTYPE":"UTF-8"]
        p.standardInput = input
        p.standardOutput = output
        p.standardError = FileHandle.nullDevice
        try p.run()
        do {
            try input.fileHandleForWriting.write(contentsOf:Data((pw+"\n").utf8))
            try input.fileHandleForWriting.write(contentsOf:data)
            try input.fileHandleForWriting.close()
        } catch { try? input.fileHandleForWriting.close(); p.terminate(); throw error }
        let result = output.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let failure = ext=="csv" ? "CSV 转换未通过。请用内置编辑器，或关闭 WPS 后通过「恢复副本」另存为加密 XLSX。原密文未被覆盖。" : "Office 校验失败，请检查格式、密码、宏、大小和 Python 3.9 环境。"
        try require(p.terminationStatus == 0 && !result.isEmpty,failure)
        return result
    }
}
