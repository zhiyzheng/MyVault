import Foundation
import CryptoKit
umask(0o077)
signal(SIGPIPE,SIG_IGN)
let support=URL(fileURLWithPath:CommandLine.arguments[1])
func path(_ n:String)->URL {support.appendingPathComponent(n)}
func fixture(_ n:String)->URL {URL(fileURLWithPath:"Tests/Office/"+n)}
Office.script=URL(fileURLWithPath:"build/.myvault.noindex/Resources/office.py")
func reject(_ fn:()throws->Void) { do {try fn();fatalError("expected refusal")} catch {} }
func run()throws {
    let pw="Testing-Office-"+UUID().uuidString
    let v=try Vault.create(pw),root=try v.unlock(pw)
    for (ext,src,edit) in [("csv",path("data.csv"),path("edited.xlsx")),("pptx",fixture("demo.pptx"),path("edit.pptx")),("xlsm",path("v0.xlsm"),path("v1.xlsm"))] {
        let target=path("a."+ext+".mv")
        try Transfer.encrypt(src,target,v,root)
        var s=try Session.prepare(target:target,folder:support,vault:v,root:root)
        let work=try read(s.file)
        try require(work.starts(with:[0xd0,0xcf,0x11,0xe0]),"expected encrypted file")
        reject{_=try Office.convert(work,"open",s.key.workExt,"Wrong")}
        let edited=try read(edit)
        try Office.convert(edited,"seal",s.key.workExt,s.key.password).write(to:s.file,options:.atomic)
        try require(try s.sync(),"sync")
        try require(try !s.sync(),"duplicate event")
        let dest=path("result."+ext)
        try Recovery.extract(target,dest,pw)
        let expected=ext=="csv" ? Data("Code,Data,Text\r\n000001,12345678901234567890,Changed\r\n".utf8):edited
        try require(try read(dest)==expected,"post-edit recovery")
        if ext=="csv" {
            let before=try read(target)
            let invalid=try read(path("bad.xlsx"))
            try Office.convert(invalid,"seal","xlsx",s.key.password).write(to:s.file)
            reject{_=try s.sync()}
            try require(try read(target)==before,"changed despite error")
            let rescue=path("rescue.xlsx.mv")
            try Session.recover(target:target,folder:support,vault:v,root:root,out:rescue)
            try Recovery.extract(rescue,path("saved.xlsx"),pw)
            try require(try read(path("saved.xlsx"))==invalid,"rescue")
            print("PASS unsupported CSV formula blocked; XLSX rescue preserved all workbook bytes")
        } else {try s.finish()}
        print("PASS",ext,"encrypted session, edit, save, duplicate, recovery")
    }
    let markerA=try read(path("check0.xlsm")),markerB=try read(path("check1.xlsm"))
    let markerWork=try Office.convert(markerB,"seal","xlsm",pw)
    reject{_=try Office.convert(be(markerA.count)+markerA+markerWork,"sync","xlsm",pw)}
    print("PASS changed VBA entry rejected (inert test bytes)")
    for (ext,n) in [("doc","v0.doc"),("xls","v0.xls"),("ppt","demo.ppt")] {
        let target=path("old."+ext+".mv")
        let data=try read(fixture(n))
        try Transfer.encrypt(fixture(n),target,v,root)
        let s=try External(StreamReader(target,v,root),check:{})
        try require(try read(s.temp)==data,"temporary bytes")
        let before=try read(target)
        try Data("wrong format".utf8).write(to:s.temp,options:.atomic)
        reject{try s.finish(save:true)}
        try require(try read(target)==before && fm.fileExists(atPath:s.temp.path),"invalid replacement")
        try data.write(to:s.temp,options:.atomic)
        try s.finish(save:true)
        try require(try read(target) != before && !fm.fileExists(atPath:s.temp.path),"no replacement")
        let output=path("back."+ext)
        try Recovery.extract(target,output,pw)
        try require(try read(output)==data,"legacy roundtrip")
        print("PASS",ext,"temporary session, invalid format rejected, valid rewrap, cleanup, password-only recovery")
    }
    try require(!External.remains(),"residue")
}
do{try run()}catch{print("FAIL",error);exit(1)}
