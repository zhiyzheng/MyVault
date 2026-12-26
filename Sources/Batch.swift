import Foundation
import CryptoKit

final class TransferJob {
    private let lock=NSLock()
    private var aborted=false
    func cancel(){lock.lock();aborted=true;lock.unlock()}
    func check()throws{lock.lock();defer{lock.unlock()};if aborted{throw CancellationError()}}
}
struct Selection {
    var files=[URL]()
    var skipped=0
    var errors=[String]()
    var total:Int64=0
    var relative=[URL:String]()
    init(_ entries:[URL], decrypt:Bool,job:TransferJob)throws{
        var seen=Set<String>()
        let props:Set<URLResourceKey>=[.isRegularFileKey,.isDirectoryKey,.isPackageKey,.isSymbolicLinkKey,.isHiddenKey,.fileSizeKey]
        var parent=""
        func accept(_ u:URL,_ v:URLResourceValues) {
            guard v.isRegularFile==true, v.isSymbolicLink != true, v.isHidden != true, u.suffixName != "mvkey", (u.suffixName=="mv")==decrypt else {skipped+=1;return}
            guard seen.insert(u.standardizedFileURL.path).inserted else{return}
            let rel=String(u.standardizedFileURL.path.dropFirst(parent.count))
            relative[u] = rel.trimmingCharacters(in:CharacterSet(charactersIn:"/"))
            files.append(u);total+=Int64(v.fileSize ?? 0)
        }
        for u in entries {
            try job.check()
            parent=u.standardizedFileURL.deletingLastPathComponent().path
            let v=try u.resourceValues(forKeys:props)
            if v.isSymbolicLink==true || v.isPackage==true || v.isHidden==true {skipped+=1;continue}
            if v.isDirectory != true {accept(u,v);continue}
            var failures=[String]()
            guard let en=fm.enumerator(at:u,includingPropertiesForKeys:Array(props),options:[.skipsPackageDescendants,.skipsHiddenFiles],errorHandler:{ url,err in failures.append(url.lastPathComponent+" · "+err.localizedDescription);return true }) else {throw Problem("无法扫描所选目录。")}
            for case let item as URL in en {
                try job.check()
                do {
                    let attrs=try item.resourceValues(forKeys:props)
                    if attrs.isDirectory==true {if attrs.isSymbolicLink==true || attrs.isPackage==true {en.skipDescendants()};continue}
                    accept(item,attrs)
                } catch {failures.append(item.lastPathComponent+" · "+error.localizedDescription)}
            }
            errors+=failures
        }
        files.sort{$0.path.localizedStandardCompare($1.path) == .orderedAscending}
    }
    func mirrored(_ u:URL,in output:URL) throws -> URL {
        guard let rel=relative[u], !rel.isEmpty, !rel.split(separator:"/").contains("..") else {throw Problem("目录结构不安全。")}
        let base=output.appendingPathComponent(rel)
        var folder=output
        for part in rel.split(separator:"/").dropLast() {
            folder=folder.appendingPathComponent(String(part))
            try directory(folder)
        }
        return base
    }
    func process(_ v:Vault,_ root:SymmetricKey,decrypt:Bool,job:TransferJob,output:URL?=nil,progress:(Int,URL)->Void)->(Int,[String]) {
        var ok=0,issues=errors
        for (i,u) in files.enumerated(){
            do {
                try job.check()
                progress(i,u)
                var base=u
                if let output {
                    base=try mirrored(u,in:output)
                }
                let out=decrypt ? base.original:base.appendingPathExtension("mv")
                try require(!fm.fileExists(atPath:out.path),"同名文件已存在")
                if decrypt {try Transfer.decrypt(u,out,v,root,check:job.check)}
                else {try Transfer.encrypt(u,out,v,root,check:job.check)}
                ok+=1
            } catch is CancellationError {issues.append("已停止，剩余 "+String(files.count-i)+" 项未完成。");break}
            catch {issues.append(u.path+" · "+error.localizedDescription)}
        }
        return (ok,issues)
    }
}
