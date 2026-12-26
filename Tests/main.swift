import Foundation
import CryptoKit
umask(0o077)
signal(SIGPIPE,SIG_IGN)
let dir = URL(fileURLWithPath:CommandLine.arguments[1])
Office.script = URL(fileURLWithPath:CommandLine.arguments[2])
func expectFail(_ name:String,_ fn:() throws->Void) {
    do { try fn(); fatalError("unexpected success "+name) }
    catch {print("PASS reject "+name)}
}
func test() throws {
    let pw = UUID().uuidString
    let v = try Vault.create(pw)
    var master: SymmetricKey? = try v.backup(dir.appendingPathComponent("one.mvkey"),pw)
    expectFail("bad master"){ _ = try v.unlock("wrong") }
    let pw2 = UUID().uuidString
    let updated = try Vault.create(pw2,id:v.id,root:master!)
    let second = try updated.backup(dir.appendingPathComponent("two.mvkey"),pw2)
    expectFail("previous master on new backup"){ _ = try updated.unlock(pw) }
    for ext in ["docx","xlsx"] {
        master = try v.unlock(pw)
        let file = dir.appendingPathComponent("example."+ext+".mv")
        let fk = try FileKey(master!,v,ext)
        let raw = try read(dir.appendingPathComponent("v0."+ext))
        let data = try fk.pack(raw)
        try writeChecked(data,to:file)
        expectFail("duplicate"){try writeChecked(data,to:file)}
        var corrupt = data
        corrupt[90] ^= 1
        expectFail("tamper"){_ = try fk.unpack(corrupt)}
        let before = try FileKey(second,updated,data).unpack(data)
        precondition(before == raw)
        var session = try Session.prepare(target:file,folder:dir,vault:v,root:master!)
        let encrypted = try read(session.file)
        expectFail("wrong WPS password"){_ = try Office.convert(encrypted,"open",ext,"wrong")}
        for i in 1...2 {
            if i == 2 { master = nil }
            let change = try read(dir.appendingPathComponent("v"+String(i)+"."+ext))
            let office = try Office.convert(change,"seal",ext,fk.password)
            try office.write(to:session.file,options:.atomic)
            try require(try session.sync(),"sync")
            try require(try fk.unpack(read(file)) == change,"changed")
            print("PASS",ext,"save",i,"locked",master==nil)
        }
        let stable = try read(file)
        try raw.write(to:session.file)
        expectFail("unencrypted WPS output"){_ = try session.sync()}
        try require(try read(file) == stable,"replaced")
        try encrypted.write(to:session.file)
        expectFail("stale recovery"){_ = try Session.prepare(target:file,folder:dir,vault:v,root:second)}
        let recovered = dir.appendingPathComponent("recovered."+ext+".mv")
        try Session.recover(target:file,folder:dir,vault:v,root:second,out:recovered)
        let r = try read(recovered)
        try require(try FileKey(second,v,r).unpack(r)==raw,"recovery")
        var again = try Session.prepare(target:file,folder:dir,vault:v,root:second)
        try data.write(to:file)
        expectFail("external edit"){_ = try again.sync()}
        try require(try read(file)==data,"conflict")
        try stable.write(to:file)
        try again.finish()
        print("PASS",ext,"recovery, conflict and close")
    }
    print("ALL PASS")
}
do {try test()} catch {print("FAIL",error.localizedDescription);exit(1)}
