import Cocoa
import Security

let exposedDir=support.appendingPathComponent("TemporaryPlaintext")
struct Handler {
    static let oldOffice=["doc","xls","ppt"]
    let url:URL, rule:String
    var label:String {url.deletingPathExtension().lastPathComponent}
    static func handlers(_ ext:String)->[Handler] {
        var apps=[Handler]()
        if oldOffice.contains(ext) {
            apps.append(Handler(url:URL(fileURLWithPath:"/Applications/wpsoffice.app"),rule:"anchor apple generic and identifier \"com.kingsoft.wpsoffice.mac\" and certificate leaf[subject.OU] = \"YK4WKE5WAM\""))
        }
        func system(_ name:String){apps.append(Handler(url:URL(fileURLWithPath:"/System/Applications/"+name+".app"),rule:"anchor apple"))}
        if ["md","markdown"].contains(ext) {apps.append(Handler(url:URL(fileURLWithPath:"/Applications/Typora.app"),rule:"anchor apple generic and identifier \"abnerworks.Typora\" and certificate leaf[subject.OU] = \"9HWK5273G4\""))}
        if ["md","markdown","txt","log"].contains(ext){system("TextEdit")}
        if Kind.images.contains(ext)||ext=="pdf" {system("Preview")}
        if Kind.media.contains(ext){
            apps.append(Handler(url:URL(fileURLWithPath:"/Applications/IINA.app"),rule:"anchor apple generic and identifier \"com.colliderli.iina\" and certificate leaf[subject.OU] = \"67CQ77V27R\""))
            system("QuickTime Player")
        }
        return apps.filter{fm.fileExists(atPath:$0.url.path)}
    }
    func verify()throws{
        var r:SecRequirement?,c:SecStaticCode?
        guard SecRequirementCreateWithString(rule as CFString,[],&r)==errSecSuccess,let r,
            SecStaticCodeCreateWithPath(url as CFURL,[],&c)==errSecSuccess,let c,
            SecStaticCodeCheckValidity(c,[],r)==errSecSuccess else {throw Problem("未通过应用签名检查。")}
    }
}
struct External {
    let access:StreamKey, target:URL, temp:URL, base:Revision, initial:Revision
    init(_ reader:StreamReader,check:()throws->Void)throws{
        let ext=reader.file.url.original.suffixName
        if Handler.oldOffice.contains(ext) {
            _=try Office.convert(reader.whole(maxSize),"legacy",ext,"check")
            try check()
        }
        try directory(support);try directory(exposedDir)
        access=reader.access;target=reader.file.url;base=reader.file.rev
        let dir=exposedDir.appendingPathComponent(UUID().uuidString)
        try directory(dir)
        let file=dir.appendingPathComponent("MyVault."+target.original.suffixName)
        try reader.extract(file,check:check)
        temp=file;initial=try Revision.at(file)
    }
    func finish(save:Bool)throws {
        let src=try Disk(temp)
        if save && src.rev != initial {
            if Handler.oldOffice.contains(temp.suffixName) {
                let raw=try read(temp,limit:maxSize)
                _=try Office.convert(raw,"legacy",temp.suffixName,"check")
                try src.unchanged()
                try access.storeData(raw,to:target,replace:base)
            } else {try access.storeFile(src,to:target,replace:base)}
        }
        try src.unchanged()
        try fm.removeItem(at:temp)
        let dir=temp.deletingLastPathComponent()
        _=rmdir(dir.path)
    }
    static func remains()->Bool {
        guard let it=fm.enumerator(at:exposedDir,includingPropertiesForKeys:nil) else {return false}
        for case let u as URL in it where (try? Revision.at(u)) != nil {return true}
        return false
    }
}
