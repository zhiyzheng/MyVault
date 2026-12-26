import Foundation
import CryptoKit

struct Session {
    let target:URL, file:URL, key:FileKey
    var expected:Data, saved:Data
    var stamp:Date?
    var folder:URL { file.deletingLastPathComponent() }
    static func prepare(target:URL, folder:URL, vault:Vault, root:SymmetricKey) throws -> Session {
        let blob = try read(target)
        let key = try FileKey(root,vault,blob)
        let raw = try key.unpack(blob)
        try require(target.deletingPathExtension().pathExtension.lowercased() == key.ext,"文件后缀与原始文档格式不符。")
        let dir = folder.appendingPathComponent(key.token)
        try directory(dir)
        let url = dir.appendingPathComponent("MyVault-"+String(key.token.prefix(10))+"."+key.ext)
        let hash = digest(blob)
        var saved:Data
        if fm.fileExists(atPath:url.path) {
            let old = try read(url)
            let candidate = try Office.convert(old,"wps",key.ext,key.password)
            if candidate != raw {
                throw Problem("发现未同步的加密工作副本。请先关闭 WPS 中的这份文档，再用「恢复副本」另存为新的 .mv。")
            }
            saved = digest(old)
        } else {
            let encrypted = try Office.convert(raw,"seal",key.ext,key.password)
            try writeChecked(encrypted,to:url)
            saved = digest(encrypted)
        }
        try require(try digest(read(target)) == hash,"打开过程中原件已变化，请重试。")
        return Session(target:target,file:url,key:key,expected:hash,saved:saved)
    }
    static func recover(target:URL, folder:URL, vault:Vault, root:SymmetricKey, out:URL) throws {
        let blob = try read(target), key = try FileKey(root,vault,blob)
        _ = try key.unpack(blob)
        let dir = folder.appendingPathComponent(key.token)
        let url = dir.appendingPathComponent("MyVault-"+String(key.token.prefix(10))+"."+key.ext)
        let old = try read(url)
        let raw = try Office.convert(old,"wps",key.ext,key.password)
        let new = try FileKey(root,vault,key.ext)
        try writeChecked(new.pack(raw),to:out)
        try require(try new.unpack(read(out)) == raw,"恢复失败。")
        if try read(url) == old {
            let archive = dir.appendingPathComponent("Recovered-"+UUID().uuidString+"."+key.ext)
            try fm.moveItem(at:url,to:archive)
        }
    }
    mutating func sync() throws -> Bool {
        let work = try read(file)
        let h = digest(work)
        try require(try digest(read(target)) == expected,"仓库文件已被其他程序修改，暂停同步。请关闭文档后恢复到新文件。")
        if h == saved { return false }
        let raw = try Office.convert(work,"wps",key.ext,key.password)
        let new = try key.pack(raw)
        try require(try key.unpack(new) == raw && digest(read(file)) == h,"正在写入，请稍后重试。")
        let previous = try read(target)
        try require(digest(previous) == expected, "目标有更新，已保留副本。")
        let fallback = folder.appendingPathComponent("Previous.mv")
        let prior = fm.fileExists(atPath:fallback.path) ? try digest(read(fallback)) : nil
        try writeChecked(previous,to:fallback,replacing:prior)
        try writeChecked(new,to:target,replacing:expected)
        try require(try read(target) == new,"回写校验失败。已保留工作副本。")
        expected = digest(new); saved = h
        return true
    }
    func finish() throws {
        try require(try digest(read(file)) == saved && digest(read(target)) == expected,"仍有未同步的修改，暂时无法结束。")
        try fm.removeItem(at:file)
        try? fm.removeItem(at:folder.appendingPathComponent("Previous.mv"))
    }
}
