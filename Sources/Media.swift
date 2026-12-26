import Foundation
import AVFoundation
import UniformTypeIdentifiers

final class MediaStream:NSObject,AVAssetResourceLoaderDelegate {
    private let q=DispatchQueue(label:"MyVault.media",qos:.userInitiated)
    let source:StreamReader, ext:String
    var active=true
    lazy var asset:AVURLAsset = {
        let u=URL(string:"myvaultstream://private/"+UUID().uuidString+"."+ext)!
        let item=AVURLAsset(url:u)
        item.resourceLoader.setDelegate(self,queue:q)
        return item
    }()
    init(_ r:StreamReader){
        source=r;ext=r.file.url.original.suffixName;super.init()
    }
    func stop(){q.async{ self.active=false }}
    func resourceLoader(_ loader:AVAssetResourceLoader,shouldWaitForLoadingOfRequestedResource r:AVAssetResourceLoadingRequest)->Bool {
        if let info=r.contentInformationRequest {
            info.contentType=UTType(filenameExtension:ext)?.identifier
            info.contentLength=Int64(source.size)
            info.isByteRangeAccessSupported=true
        }
        guard let d=r.dataRequest else {r.finishLoading();return true}
        let start=Int(d.requestedOffset)
        guard start>=0 && start<=source.size && d.requestedLength>=0 else {r.finishLoading(with:Problem("无效媒体范围"));return true}
        let last=d.requestsAllDataToEndOfResource ? source.size : start+min(source.size-start,d.requestedLength)
        send(r,start,last)
        return true
    }
    private func send(_ r:AVAssetResourceLoadingRequest,_ offset:Int,_ last:Int) {
        guard !r.isCancelled && !r.isFinished else{return}
        guard active else {r.finishLoading(with:CancellationError());return}
        do {
            let n=min(131072,last-offset)
            if n>0 { r.dataRequest?.respond(with:try source.range(offset,n)) }
            if offset+n>=last {r.finishLoading()}
            else {q.async{ [weak self] in self?.send(r,offset+n,last) }}
        } catch {r.finishLoading(with:error)}
    }
}

enum Kind {
    static let text=["txt","md","markdown","log","csv","json","yaml","yml","xml","swift","py","ini","toml","srt","js","css","html","rst"]
    static let images=["jpg","jpeg","png","heic","heif","tiff","tif","gif","webp","bmp"]
    static let media=["mp4","mov","m4v","mp3","m4a","flac","wav","aif","aiff","aac","caf"]
    static func show(_ ext:String)->Bool { (text+images+media+["pdf"]).contains(ext) }
}
struct PlainText {
    let string:String, encoding:String.Encoding, bom:Data
    init(_ bytes:Data)throws {
        if bytes.starts(with:[0xff,0xfe]) {encoding = .utf16LittleEndian;bom=Data([0xff,0xfe])}
        else if bytes.starts(with:[0xfe,0xff]) {encoding = .utf16BigEndian;bom=Data([0xfe,0xff])}
        else {encoding = .utf8;bom=bytes.starts(with:[0xef,0xbb,0xbf]) ? Data([0xef,0xbb,0xbf]):Data()}
        guard let s=String(data:bytes.dropFirst(bom.count),encoding:encoding),!s.utf8.contains(0) else {throw Problem("文本编码不支持。支持 UTF-8 和带 BOM 的 UTF-16。")}
        string=s
    }
    func data(_ string:String)throws->Data {
        guard let b=string.data(using:encoding) else{throw Problem("文本无法按原编码保存。")}
        return bom+b
    }
}
