import Foundation
import CryptoKit
import AVFoundation
import PDFKit
import ImageIO
import CoreGraphics
umask(0o077)
let d=URL(fileURLWithPath:CommandLine.arguments[1])
let key=SymmetricKey(size:.bits256)
let vault=try! Vault.create(UUID().uuidString,root:key)
func run() throws {
    for ext in ["mp4","mov","mp3","flac","wav","m4a","jpg","png","heic","pdf","txt","md","bin","empty","noext"] {
        let src=d.appendingPathComponent(ext=="noext" ? "noext":"test."+ext),url=src.appendingPathExtension("mv")
        let t=Date()
        try Transfer.encrypt(src,url,vault,key)
        let r=try StreamReader(url,vault,key)
        let raw=try Data(contentsOf:src)
        try require(try r.hash()==digest(raw),"hash")
        if raw.count>chunk+150 {
            try require(try r.range(chunk-17,100)==raw[(chunk-17)..<(chunk+83)],"boundary")
        }
        let out=d.appendingPathComponent("copy-"+src.lastPathComponent)
        try Transfer.decrypt(url,out,vault,key)
        try require(try Data(contentsOf:out)==raw,"export")
        print("OK",ext,raw.count,"roundtrip ms",Int(Date().timeIntervalSince(t)*1000))
        if Kind.media.contains(ext) {
            let m=MediaStream(r)
            let a=m.asset
            if ext=="mp4" || ext=="mov" {
                let g=AVAssetImageGenerator(asset:a)
                g.requestedTimeToleranceAfter = .zero;g.requestedTimeToleranceBefore = .zero
                for s in [0,32,5] {
                    let before=Date()
                    let image=try g.copyCGImage(at:CMTime(value:Int64(s),timescale:1),actualTime:nil)
                    print("frame",s,image.width,"ms",Int(Date().timeIntervalSince(before)*1000))
                }
            } else {
                guard let track=a.tracks(withMediaType:.audio).first else {throw Problem("no track "+ext)}
                let reader=try AVAssetReader(asset:a)
                reader.timeRange=CMTimeRange(start:CMTime(value:2,timescale:1),duration:CMTime(value:1,timescale:1))
                let stream=AVAssetReaderTrackOutput(track:track,outputSettings:[AVFormatIDKey:kAudioFormatLinearPCM])
                reader.add(stream);reader.startReading()
                var samples=0
                while let buf=stream.copyNextSampleBuffer(){samples+=CMSampleBufferGetNumSamples(buf)}
                try require(samples>0,"audio decode")
                print("audio decoded",ext,samples)
            }
            m.stop()
        } else if Kind.images.contains(ext) {
            let src=CGImageSourceCreateWithData(try r.whole(maxSize) as CFData,nil)!
            try require(CGImageSourceCreateImageAtIndex(src,0,nil) != nil,"image")
        } else if ext=="pdf" {
            try require(try PDFDocument(data:r.whole(maxSize))?.pageCount == 1,"PDF")
        } else if Kind.text.contains(ext){
            let p=try PlainText(r.whole(maxSize))
            let edited=try p.data(p.string+"锁定后修改")
            try r.access.storeData(edited,to:url,replace:r.file.rev)
            try require(try StreamReader(url,vault,key).whole(maxSize)==edited,"save")
            do {try r.access.storeData(raw,to:url,replace:r.file.rev);fatalError("conflict")} catch {print("conflict rejected")}
        } else if ext=="bin" {
            var data=try Data(contentsOf:url)
            data[chunk+250]^=1;try data.write(to:url)
            let dest=d.appendingPathComponent("bad.bin")
            do {try Transfer.decrypt(url,dest,vault,key);fatalError("modified")}catch{try require(!fm.fileExists(atPath:dest.path),"partial plaintext");print("corruption rejected")}
        }
    }
}
do {try run();print("DONE")}catch{print("ERROR",error);exit(1)}
