import Foundation
import CryptoKit
umask(0o077)
let base=URL(fileURLWithPath:CommandLine.arguments[1])
let src=base.appendingPathComponent("原目录")
let second=src.appendingPathComponent("二级")
let root=SymmetricKey(size:.bits256),v=try! Vault.create("MyVault-Tests-Only-2026",root:root)
let job=TransferJob()
func tests()throws{
    try directory(second)
    let list=[src.appendingPathComponent("a.txt"),second.appendingPathComponent("b.md"),second.appendingPathComponent("abc"),second.appendingPathComponent("pic.heic")]
    for (i,f) in (list+[src.appendingPathComponent(".secret"),src.appendingPathComponent("key.mvkey")]).enumerated(){
        try Data(("合成样本"+String(i)).utf8).write(to:f)
    }
    try fm.createSymbolicLink(at:src.appendingPathComponent("link"),withDestinationURL:list[0])
    let plan=try Selection([src,second,list[1]],decrypt:false,job:job)
    try require(plan.files.count==4,"skip/dedupe")
    let outDir=base.appendingPathComponent("separate");try directory(outDir)
    let sep=plan.process(v,root,decrypt:false,job:job,output:outDir){_,_ in}
    try require(sep.0==4 && fm.fileExists(atPath:outDir.appendingPathComponent("原目录/二级/b.md.mv").path),"hierarchy")
    print("PASS independent folder hierarchy")
    let result=plan.process(v,root,decrypt:false,job:job){_,_ in}
    try require(result.0==4,"encrypt")
    let duplicate=plan.process(v,root,decrypt:false,job:job){_,_ in}
    try require(duplicate.0==0 && duplicate.1.count==4,"overwrite")
    print("PASS recursive + duplicate + no overwrite + symlink + hidden + key exclusion")
    let dec=try Selection([src],decrypt:true,job:job)
    let first=dec.process(v,root,decrypt:true,job:job){_,_ in}
    try require(first.0==0 && first.1.count==4,"conflicts")
    for f in list {try fm.moveItem(at:f,to:base.appendingPathComponent(f.lastPathComponent))}
    let back=dec.process(v,root,decrypt:true,job:job){_,_ in}
    try require(back.0==4,"restore")
    for f in list {try require(try Data(contentsOf:f)==Data(contentsOf:base.appendingPathComponent(f.lastPathComponent)),"compare")}
    print("PASS batch decrypt byte for byte")
    let u=list[0].appendingPathExtension("mv")
    let r=try StreamReader(u,v,root)
    do {try r.extract(base.appendingPathComponent("incomplete.txt"),check:{throw CancellationError()});fatalError("cancel")}catch is CancellationError{}
    try require(!fm.fileExists(atPath:base.appendingPathComponent("incomplete.txt").path),"residue")
    let iv=try Vault.create("Independent-Sample-Pass")
    let newKey=try iv.backup(base.appendingPathComponent("independent.mvkey"),"Independent-Sample-Pass")
    let out=base.appendingPathComponent("independent.txt.mv")
    try StreamKey(iv,newKey,ext:"txt").store(out,size:r.size,get:r.range)
    try require(try StreamReader(out,iv,newKey).hash()==r.hash(),"portable")
    do {_ = try StreamReader(out,v,root);fatalError("wrong key")}catch{}
    print("PASS cancel + portable export + wrong vault")
    let big=base.appendingPathComponent("big.dat")
    let bigKey=try StreamKey(v,root,ext:"dat")
    let payload=Data(repeating:0x4b,count:chunk)
    let time=Date()
    try bigKey.store(big.appendingPathExtension("mv"),size:256*chunk){_,_ in payload}
    print("PASS 256 MiB encrypt and verify",Date().timeIntervalSince(time))
    job.cancel()
    do{_=try Selection([src],decrypt:false,job:job);fatalError("cancel")}catch is CancellationError{}
    print("DONE")
}
do{try tests()}catch{print(error);exit(1)}
