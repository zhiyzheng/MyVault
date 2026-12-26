import Foundation
import CryptoKit
umask(0o077)
signal(SIGPIPE,SIG_IGN)
let a=CommandLine.arguments
let dir=URL(fileURLWithPath:a[1])
Office.script=URL(fileURLWithPath:a[2])
func check() throws {
    let v=try Vault.load(dir.appendingPathComponent("sample.mvkey"))
    var root:SymmetricKey? = try v.unlock("FixtureOnly-9284")
    let file=dir.appendingPathComponent("sample.docx.mv")
    var s=try Session.prepare(target:file,folder:dir,vault:v,root:root!)
    root=nil
    let w=try read(dir.appendingPathComponent("edited.docx"))
    try w.write(to:s.file)
    do { _=try Office.convert(w,"open","docx",s.key.password); fatalError("should reject") } catch { print("PASS strict Agile refuses Standard") }
    try require(try s.sync(),"sync failed")
    try require(try !s.sync(),"wrote twice")
    let raw=try s.key.unpack(read(file))
    try require(try raw == Office.convert(w,"wps","docx",s.key.password),"WPS bytes")
    try s.finish()
    print("PASS WPS Standard locked sync + duplicate event + end")
}
do {try check()} catch {print(error);exit(1)}
