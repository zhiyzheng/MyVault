import SwiftUI
import AppKit
import CryptoKit
import UniformTypeIdentifiers

let support = fm.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("MyVaultLocal")
let workDir = support.appendingPathComponent("Sessions")
let settingsFile = support.appendingPathComponent("Local.json")
struct Local:Codable {
    var vault:Vault
    var touch:Touch?
    var removeOriginal = false
    func save() throws {
        try directory(support)
        let old = fm.fileExists(atPath:settingsFile.path) ? try digest(read(settingsFile)) : nil
        try writeChecked(JSONEncoder().encode(self),to:settingsFile,replacing:old)
    }
}

func confirm(_ title:String,_ detail:String,_ action:String) -> Bool {
    let alert = NSAlert()
    alert.messageText = title; alert.informativeText = detail
    alert.addButton(withTitle:action)
    alert.addButton(withTitle:"取消").keyEquivalent = "\u{1b}"
    return alert.runModal() == .alertFirstButtonReturn
}
func password(_ title:String, twice:Bool = false, note:String = "") throws -> String {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = note
    let a = NSSecureTextField(), b = NSSecureTextField()
    a.placeholderString = "输入密码"; b.placeholderString = "再次输入密码"
    let stack = NSStackView(views:twice ? [a,b] : [a])
    stack.orientation = .vertical; stack.spacing = 8
    for f in [a,b] { f.widthAnchor.constraint(equalToConstant:310).isActive = true }
    stack.frame = NSRect(x:0,y:0,width:310,height:twice ? 60:26)
    alert.accessoryView = stack; alert.window.initialFirstResponder = a
    a.nextKeyView = b
    alert.addButton(withTitle:"继续")
    alert.addButton(withTitle:"取消").keyEquivalent = "\u{1b}"
    defer { a.stringValue = ""; b.stringValue = "" }
    guard alert.runModal() == .alertFirstButtonReturn else { throw CancellationError() }
    try require(!a.stringValue.isEmpty && (!twice || a.stringValue.utf8.elementsEqual(b.stringValue.utf8)),"密码为空或两次输入不一致。")
    return a.stringValue
}
func pick(_ exts:[String],title:String) throws -> URL {
    let panel = NSOpenPanel()
    panel.title = title; panel.allowsMultipleSelection = false; panel.canChooseDirectories = false
    panel.allowedContentTypes = exts.compactMap {UTType(filenameExtension:$0)}
    guard panel.runModal() == .OK, let u = panel.url else {throw CancellationError()}
    try require(exts.contains(u.pathExtension.lowercased()),"文件类型不支持。")
    return u
}
func destination(_ name:String, title:String) throws -> URL {
    let panel = NSSavePanel()
    panel.title = title; panel.nameFieldStringValue = name
    panel.isExtensionHidden = false
    guard panel.runModal() == .OK, let url = panel.url else {throw CancellationError()}
    let ext = (name as NSString).pathExtension
    try require(url.pathExtension.lowercased()==ext.lowercased() && !fm.fileExists(atPath:url.path),"请使用新文件名并保留 ."+ext+" 后缀。")
    return url
}
final class Model: ObservableObject {
    @Published var local:Local?
    @Published var root:SymmetricKey?
    @Published var active:Session?
    @Published var pending:URL?
    @Published var message = "仅在本机处理文档"
    @Published var failure = false
    @Published var busy = false
    @Published var advanced = false
    @Published var viewer:DocumentWindow?
    @Published var external:External?
    @Published var fromFinder=false
    @Published var selection=[URL]()
    @Published var issues=[String]()
    @Published var resultFolder:URL?
    @Published var progress=""
    @Published var legacy=false
    @Published var recoveryHint=""
    @Published var leftovers=External.remains()
    @Published var job:TransferJob?
    var pid:pid_t?
    var deadline = Date.distantPast
    var epoch = 0
    var lastUse = Date()
    var timer: Timer?
    var working = false
    var screenLocked = false
    var badStamp:Date?
    init(){
        if fm.fileExists(atPath:settingsFile.path) {
            do { local = try JSONDecoder().decode(Local.self,from:read(settingsFile,limit:65536)) }
            catch { problem(Problem("配置无法读取。可从备份恢复仓库，或仅凭密码恢复新版文件。")) }
        }
        timer = Timer.scheduledTimer(withTimeInterval:2,repeats:true){ [weak self] _ in self?.tick() }
    }
    func note(_ s:String) {message=s; failure=false}
    func problem(_ e:Error) {message=e.localizedDescription;failure=true}
    func run(_ body:() throws -> Void) {
        guard !working else {return}
        working=true; lastUse=Date()
        defer { working=false }
        do {try body()} catch is CancellationError {} catch {problem(error)}
    }
    func lock() {
        local?.vault.recovery=nil;job?.cancel();fromFinder=false;resultFolder=nil;selection=[];issues=[];epoch += 1; root=nil; pending=nil; deadline = .distantPast
        if !failure {note(external != nil ? "已锁定，临时明文仍存在" : active != nil || viewer != nil ? "已锁定 · 仅保留当前文档授权":"仓库已锁定")}
        if let modal = NSApp.modalWindow,!(modal is NSSavePanel) { NSApp.abortModal() }
    }
    func install(_ next:Local,_ k:SymmetricKey,_ previous:Int) throws {
        try require(previous == epoch && !screenLocked,"已锁定，请重试。")
        try next.save()
        local = next; root = k; lastUse=Date(); refreshHint()
        note("仓库已解锁 · 密钥备份已验证")
    }
    func create(change:Bool=false) {
        var offer=false
        run {
            let e=epoch
            try require(free,"请先结束编辑。")
            if change {
                guard let l=local, let root else {throw Problem("请先解锁。")}
                try require(try bytes(l.vault.unlock(password("验证当前主密码"))) == bytes(root),"密码错误。")
            } else {try require(local==nil && !fm.fileExists(atPath:settingsFile.path),"已有配置，请使用恢复功能。")}
            let p=try password(change ? "更改主密码" : "创建本机仓库",twice:true,note:"请设至少 12 个字符的强密码。任何人取得新版密文和密码都能恢复内容。下一步需保存并验证备份，请与密码分开保管。"+(change ? "随后请选择密文更新恢复密码。未更新的文件仍用原密码恢复。旧备份与旧密码仍有效。需重新启用 Touch ID。" : ""))
            try require(epoch==e && !screenLocked && (!change || root != nil),"已锁定。")
            let v = try Vault.create(p,id:local?.vault.id ?? UUID(),root:root ?? SymmetricKey(size:.bits256))
            let u = try destination("MyVault-"+String(UUID().uuidString.prefix(8))+".mvkey",title:"保存新密钥备份")
            try require(epoch==e && !screenLocked,"操作已取消。")
            try install(Local(vault:v,removeOriginal:local?.removeOriginal ?? false),v.backup(u,p),e)
            offer=change
        }
        if offer {
            note("仓库密码已更改。未更新的文件仍需原恢复密码。")
            if confirm("现在更新文件的恢复密码？","请选择存放 .mv 的文件或文件夹。未选中的文件、离线副本和历史版本不会改变。旧备份仍有效。","选择密文…"){manageRecovery(updating:true)}
        }
    }
    func restore(){
        run {
            let e=epoch
            try require(free,"请先结束编辑。")
            let backup = try Vault.load(pick(["mvkey"],title:"选择密钥备份"))
            let (v,key) = try backup.activated(password("输入此备份的主密码或应急码"))
            if local != nil && !confirm("替换本机仓库配置？","请确保已保留原仓库的备份和密码。不会改动任何 .mv 文档。","恢复配置"){return}
            try install(Local(vault:v),key,e)
        }
    }
    func unlock(touch:Bool=false){
        run {
            guard let l=local else{return}
            let e=epoch
            var pair:(Vault,SymmetricKey)
            if touch,let bio=l.touch {
                pair=try bio.open(l.vault)
                if pair.0.recovery==nil {
                    pair=try l.vault.activated(password("补充验证主密码",note:"旧版 Touch ID 不含恢复信息。解锁后请关闭并重新启用 Touch ID。"))
                }
            } else {pair=try l.vault.activated(password("解锁 MyVault"))}
            try require(e==epoch && !screenLocked,"解锁已取消。")
            local?.vault=pair.0
            root=pair.1; refreshHint();note("仓库已解锁 · 每份文件需单独确认")
        }
    }
    func setting(_ bio:Bool) {
        run {
            guard var l=local, let root else {return}
            let e=epoch
            if bio {
                if l.touch == nil {l.touch=try Touch.enroll(l.vault,root)} else {l.touch=nil}
            } else { l.removeOriginal.toggle() }
            try require(e==epoch,"操作已取消。")
            try l.save(); local=l; note("设置已更新")
        }
    }
    func open(){
        run {
            guard let u=pending,let root,let l=local else{return}
            try require(free,"请先结束当前编辑。")
            let e=epoch
            let ext=u.original.suffixName
            let warning=ext=="csv" ? "\nCSV 将作为加密 XLSX 打开。仅回写现有单元格的文本，格式不保留。公式、清空数据、增删行列等请改用内置编辑。无法回写时可恢复为 XLSX。" : ext=="xlsm" ? "\n仅打开可信文件，不要启用宏。VBA 项目变化时将停止自动回写。" : ""
            guard confirm("授权 WPS 编辑这份文档？",u.lastPathComponent+warning+"\nWPS 保存后可能改用 Office Standard 加密，缺少正文认证。允许本次会话在核验密码、文档结构与 ZIP 校验码后自动回写，包括锁定期间。仅在可信环境中继续。","允许本次回写") else{return}
            try require(e==epoch && !screenLocked,"授权已取消。")
            try WPS.verify();try directory(support);try directory(workDir)
            let s=try Session.prepare(target:u,folder:workDir,vault:l.vault,root:root)
            try require(epoch==e && !screenLocked,"已取消本次授权。")
            active=s;pending=nil;pid=nil;badStamp=nil
            note("正在打开加密工作副本…")
            NSWorkspace.shared.open([s.file],withApplicationAt:WPS.path,configuration:.init()){ [weak self] app,err in
                DispatchQueue.main.async {
                    guard let self,self.active?.file==s.file else{return}
                    if let err {self.problem(err);return}
                    self.pid=app?.processIdentifier
                    if self.epoch==e {
                        self.deadline=Date().addingTimeInterval(60)
                        self.note("WPS 弹出密码框后，回到这里确认填入。")
                    }
                }
            }
        }
    }
    func fill(){
        run {
            guard let s=active,root != nil,let pid else {return}
            try require(Date()<deadline,"已超过填密时限，请手动输入文件密码。")
            guard confirm("仅为当前文档填入密码？",s.target.lastPathComponent+"\n请确认 WPS 只在等待这份文档的密码。窗口没有可靠的文件标识，若有其他请求请取消。","确认填入") else{return}
            try require(root != nil && Date()<deadline,"已锁定或请求过期。")
            deadline = .distantPast
            try WPS.fill(s,pid)
            note("已填入单文件密码，请在 WPS 确认打开。")
        }
    }
    func showPassword(){
        run {
            guard let s=active, root != nil,let l=local else{return}
            let e=epoch
            _ = try l.vault.unlock(password("验证主密码后显示文件密码",note:"仅在安全环境下查看。此密码只适用于该文档的 WPS 工作副本。"))
            guard epoch==e else{return}
            let a=NSAlert();a.messageText=s.file.lastPathComponent
            a.informativeText=s.key.password;a.addButton(withTitle:"隐藏")
            a.window.sharingType = .none
            let timer=Timer(timeInterval:30,repeats:false){_ in NSApp.abortModal()}
            RunLoop.main.add(timer,forMode:.modalPanel)
            _=a.runModal();timer.invalidate()
        }
    }
    func output(_ recover:Bool=false){
        run {
            guard let u=pending,let root,let l=local else{return}
            let e=epoch
            let name=u.deletingPathExtension().deletingPathExtension().lastPathComponent
            if recover {
                try require(free,"请先停止当前同步。")
                guard confirm("恢复未同步副本？","请确认此工作文档已经在 WPS 中关闭。Standard 格式缺少正文认证。仅恢复可信副本，将另存为新密文。","恢复") else{return}
                let ext=u.original.suffixName
                let dest=try destination(name+"-恢复."+(ext=="csv" ? "xlsx":ext)+".mv",title:"恢复到新密文")
                try require(epoch==e,"已锁定。")
                try Session.recover(target:u,folder:workDir,vault:l.vault,root:root,out:dest)
                pending=dest;refreshHint();note("已恢复到新的密文。");return
            }
            let data=try read(u), k=try FileKey(root,l.vault,data)
            let raw=try k.unpack(data)
            let mode=NSAlert()
            mode.messageText="独立导出"
            mode.informativeText="导出的文件可以在没有 MyVault 的设备打开。请勿将主密码交给他人。"
            ["独立密码","沿用仓库密码","导出明文…","取消"].forEach{mode.addButton(withTitle:$0)}
            let option=mode.runModal().rawValue-1000
            guard (0...2).contains(option) else{return}
            var out=raw
            if option==2 {
                guard confirm("导出后其他应用可读取正文","请确认目标目录不被同步或扫描。","仍要导出") else{return}
            } else {
                let p=try password(option==0 ? "设置独立密码" : "再次输入仓库主密码",twice:option==0,note:"建议使用独立密码，至少 12 个字符。")
                if option==1 {_ = try l.vault.unlock(p)}
                try require(p.count>=12,"密码至少 12 个字符。")
                out=try Office.convert(raw,"seal",k.ext,p)
            }
            let dest=try destination(name+"-导出."+k.ext,title:"导出文档")
            try require(e==epoch,"已锁定。")
            try writeChecked(out,to:dest);note(option==2 ? "已导出明文" : "已导出带打开密码的 Office 文档")
        }
    }
    func tick(){
        if root != nil && Date().timeIntervalSince(lastUse)>300 {lock()}
        guard let s=active,!busy,!working else{return}
        let date = (try? fm.attributesOfItem(atPath:s.file.path)[.modificationDate]) as? Date
        if date == nil { if !failure {problem(Problem("工作副本不可用，请检查文件或停止同步。"))};return }
        if date != s.stamp && date != badStamp {sync()}
    }
    func sync(end:Bool=false){
        guard let s=active,!busy else{return}
        busy=true
        let date = (try? fm.attributesOfItem(atPath:s.file.path)[.modificationDate]) as? Date
        DispatchQueue.global(qos:.userInitiated).async {
            let result=Result { () throws -> (Session,Bool) in
                var t=s
                let changed=try t.sync();t.stamp=date
                if end {try t.finish()}
                return (t,changed)
            }
            DispatchQueue.main.async {
                self.busy=false
                switch result {
                case .success(let (t,changed)):
                    self.badStamp=nil
                    self.active=end ? nil:t
                    if end {self.pid=nil;self.note("同步完成，已结束授权。")}
                    else if changed {self.note("已校验并同步到密文 · "+Date().formatted(date:.omitted,time:.standard))}
                    else if self.failure {self.note("已核对，密文与工作副本一致。")}
                case .failure(let err): self.badStamp=date;self.problem(err)
                }
            }
        }
    }
    func finish(){
        run {
            guard let s=active,!busy else{return}
            guard confirm("已在 WPS 保存并关闭这份文档？",s.file.lastPathComponent+"\n结束后将校验最后一次保存，并移除工作副本。未保存的编辑无法同步。","已关闭，结束编辑") else{return}
            if let pid, WPS.holds(s.file,pid) {throw Problem("WPS 仍持有工作副本，请先关闭对应文档。")}
            sync(end:true)
        }
    }
    func detach(){
        guard !busy,let s=active,confirm("保留工作副本并停止同步？","请先关闭 WPS 中的文档。再选择原 .mv 使用「恢复副本」。","保留并停止") else{return}
        active=nil;pid=nil;pending=s.target;refreshHint();note("已保留工作副本，请恢复到新文件。")
    }
}
