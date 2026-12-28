import Foundation
import CryptoKit

umask(0o077)
signal(SIGPIPE,SIG_IGN)
let d=URL(fileURLWithPath:CommandLine.arguments[1])
func path(_ s:String)->URL { d.appendingPathComponent(s) }
func fixture(_ name:String)->URL {URL(fileURLWithPath:"Tests/Fixtures/"+name)}
Office.script=URL(fileURLWithPath:"build/.myvault.noindex/Resources/office.py")
let p="示例-MV-test-360!_Only",p2="test-replacement-2026!"
func reject(_ s:String,_ action:()throws->Void) {
    do {try action();fatalError("accepted "+s)}
    catch {print("PASS reject "+s)}
}
func run() throws {
    let v=try Vault.create(p),root=try v.backup(path("test.mvkey"),p)
    let json=try JSONEncoder().encode(v)
    let local=try JSONSerialization.data(withJSONObject:["vault":JSONSerialization.jsonObject(with:json),"removeOriginal":false])
    try local.write(to:path("Local.json"))
    try require(try JSONDecoder().decode(Vault.self,from:json).recovery==nil && !String(decoding:json,as:UTF8.self).contains(bytes(v.recovery!).base64EncodedString()),"secret serialized")
    let disk=try Vault.load(path("test.mvkey"))
    let (restored,r)=try disk.activated(p)
    try require(r==root && restored.recovery==v.recovery,"restore")
    let rescue=bytes(SymmetricKey(size:.bits256)).base64EncodedString()
    let alt=try Vault.create(rescue,id:v.id,root:root)
    try require(try alt.backup(path("rescue.mvkey"),rescue)==root,"emergency")
    print("PASS JSON excludes recovery key, backup and independent emergency backup")
    let dir=path("only");try directory(dir)
    let fixtures=try fm.contentsOfDirectory(at:URL(fileURLWithPath:"build/fixtures"),includingPropertiesForKeys:nil)
    for input in fixtures+[fixture("v0.docx"),fixture("v0.xlsx")] {
        let out=dir.appendingPathComponent(input.lastPathComponent+".mv")
        try Transfer.encrypt(input,out,restored,r)
        let layout=try Layout(Disk(out))
        try require(layout.envelope != nil && layout.office==input.office,"new mode")
        try require(try layout.access(alt,root)==layout.envelope!.withPassword(p),"wrong dek")
    }
    print("PASS created MYV3 for",fixtures.count+2,"formats")
    let t=path("a.bin.mv"),raw=Data(repeating:47,count:chunk+82)
    let file=try StreamKey(v,root,ext:"bin")
    try file.storeData(raw,to:t)
    let before=try Data(contentsOf:t)
    let output=path("bad.bin")
    reject("wrong password"){try Recovery.extract(t,output,"incorrect")}
    reject("wrong extension"){try Recovery.extract(t,path("bad.txt"),p)}
    let other=try Vault.create(p)
    reject("other vault same password via vault slot"){_=try StreamReader(t,other,other.unlock(p))}
    reject("cancelled extract"){try Recovery.extract(t,output,p,check:{throw CancellationError()})}
    for idx in [0,4,20,42,110,162,185,300,340,before.count-1] {
        var b=before;b[idx]^=1;try b.write(to:t)
        reject("tamper "+String(idx)){try Recovery.extract(t,output,p)}
        try require(!fm.fileExists(atPath:output.path),"partial result")
    }
    try Data(before.dropLast()).write(to:t)
    reject("truncated"){try Recovery.extract(t,output,p)}
    let changed=try Vault.create(p2,id:v.id,root:root)
    reject("upgrade corrupt file"){try Recovery.update(t,changed,root)}
    try require(try Data(contentsOf:t)==before.dropLast(),"corrupt input replaced")
    try before.write(to:t)
    var steps=0
    reject("cancel mid update"){try Recovery.update(t,changed,root,check:{steps+=1;if steps==3 {throw CancellationError()}})}
    try require(try Data(contentsOf:t)==before,"cancel overwrote old file")
    reject("concurrent change"){try Recovery.update(t,changed,root,check:{steps+=1;if steps==6 {try Data("elsewhere".utf8).write(to:t,options:.atomic)}})}
    try require(try Data(contentsOf:t)==Data("elsewhere".utf8),"overwrite")
    try before.write(to:t)
    try require(try Recovery.update(t,changed,root),"rotate")
    try require(try !Recovery.update(t,changed,root),"idempotent")
    try require(try Data(contentsOf:t).dropFirst(184)==before.dropFirst(184),"payload rewritten")
    reject("old password after update"){try Recovery.extract(t,output,p)}
    try Recovery.extract(t,output,p2)
    try require(try Data(contentsOf:output)==raw && StreamReader(t,v,root).hash()==digest(raw),"rotation")
    reject("overwrite"){try Recovery.extract(t,output,p2)}
    print("PASS rewrap unchanged payload, new password, old backup, repeat verification")
    let c=path("legacy.md.mv"),source=Data("old md 恢复".utf8)
    let pref=Data(("MYV2"+v.id.uuidString+UUID().uuidString).utf8)+digest(Data("md".utf8))
    let legacy=HKDF<SHA256>.deriveKey(inputKeyMaterial:root,salt:pref,info:Data("MV2/file".utf8),outputByteCount:32)
    let hdr=pref+be(source.count)+bytes(SymmetricKey(size:.bits128))
    let old=try hdr+seal(Data(),legacy,hdr)+seal(source,legacy,hdr+be(0))
    try old.write(to:c)
    reject("MYV2 without key"){try Recovery.extract(c,path("old.md"),p)}
    try require(try StreamReader(c,v,root).hash()==digest(source),"old read")
    try Recovery.update(c,v,root)
    try Recovery.extract(c,path("old.md"),p)
    try require(try read(path("old.md"))==source,"MYV2 recovery")
    let stream=try StreamReader(c,v,root)
    try stream.access.storeData(raw,to:c,replace:stream.file.rev)
    try Recovery.extract(c,path("edit.md"),p)
    try require(try read(path("edit.md"))==raw,"edited")
    print("PASS MYV2 migration and edits")
    let doc=path("old.docx.mv"),pwd="FixtureOnly-9284"
    let (office,original)=try Vault.load(fixture("sample.mvkey")).activated(pwd)
    try fm.copyItem(at:fixture("sample.docx.mv"),to:doc)
    let initial=try read(doc)
    reject("MYV1 without key"){try Recovery.extract(doc,path("fail.docx"),pwd)}
    try Recovery.update(doc,office,original)
    try require(try read(doc).dropFirst(184)==initial,"office payload")
    var s=try Session.prepare(target:doc,folder:d,vault:office,root:original)
    let edited=try read(fixture("edited.docx"))
    try edited.write(to:s.file)
    try require(try s.sync(),"standard")
    try s.finish()
    let next=try Vault.create(p2,id:office.id,root:original)
    try Recovery.update(doc,next,original)
    reject("previous password on updated Office"){try Recovery.extract(doc,path("fail.docx"),pwd)}
    try Recovery.extract(doc,path("changed.docx"),p2)
    try require(try read(path("changed.docx"))==Office.convert(edited,"wps","docx",s.key.password),"WPS")
    print("PASS authentic MYV1 fixture migration, WPS Standard save, rotation, password recovery")
    for name in ["test.mvkey","rescue.mvkey","Local.json"] { try fm.removeItem(at:path(name)) }
    print("PASS test backup and local configuration removed")
}
do {try run()} catch {print("FAIL",error);exit(1)}
