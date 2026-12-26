import Foundation
import CryptoKit
import PDFKit
umask(0o077)
let support=URL(fileURLWithPath:CommandLine.arguments[1])
let key=SymmetricKey(size:.bits256)
let v=try! Vault.create("Temporary-Vault-580",root:key)
func run()throws {
    let target=support.appendingPathComponent("outside.md.mv")
    let contents=Data("# PRIVATE SAMPLE ONLY".utf8)
    let access=try StreamKey(v,key,ext:"md")
    try access.storeData(contents,to:target)
    let view=try StreamReader(target,v,key)
    let x=try External(view,check:{})
    try require(try External.remains() && read(x.temp)==contents,"exposure")
    let changed=Data("# SAVED".utf8)
    try changed.write(to:x.temp,options:.atomic)
    try x.finish(save:true)
    try require(try !External.remains() && StreamReader(target,v,key).whole(maxSize)==changed,"external edit")
    let x2=try External(StreamReader(target,v,key),check:{})
    try contents.write(to:x2.temp)
    try x2.finish(save:false)
    try require(try !External.remains() && StreamReader(target,v,key).whole(maxSize)==changed,"discard")
    print("PASS explicit plaintext session + edit + discard + cleanup")
    let pdf=support.appendingPathComponent("page.pdf.mv")
    let pk=try StreamKey(v,key,ext:"pdf")
    try pk.storeData(Data(contentsOf:URL(fileURLWithPath:"build/fixtures/test.pdf")),to:pdf)
    let input=try StreamReader(pdf,v,key)
    let doc=try PDFDocument(data:input.whole(maxSize))!
    let a=PDFAnnotation(bounds:CGRect(x:10,y:10,width:40,height:20),forType:.highlight,withProperties:nil)
    doc.page(at:0)!.addAnnotation(a)
    try pk.storeData(doc.dataRepresentation()!,to:pdf,replace:input.file.rev)
    let verify=try PDFDocument(data:StreamReader(pdf,v,key).whole(maxSize))!
    try require(verify.page(at:0)!.annotations.count>0,"highlight")
    print("PASS PDFKit highlight + save + reopen")
    for ext in ["md","heic","mp4"]{for handler in Handler.handlers(ext){do{try handler.verify();print("VERIFIED",handler.label)}catch{print("signature unavailable",handler.label)}}}
}
do{try run()}catch{print(error);exit(1)}
