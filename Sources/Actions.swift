import SwiftUI
import CryptoKit

func mainLater(_ block:@escaping ()->Void){DispatchQueue.main.async(execute:block)}
extension Model {
    var free:Bool {active==nil && viewer==nil && external==nil && !busy}
    func pickInputs(){
        let p=NSOpenPanel();p.allowsMultipleSelection=true;p.canChooseDirectories=true;p.canChooseFiles=true
        p.title="选择文件或文件夹";p.prompt="选择"
        if p.runModal() == .OK {requests(p.urls)}
    }
    func requests(_ urls:[URL],fromFinder:Bool=false){
        guard !screenLocked && free && !working && !urls.isEmpty && urls.allSatisfy({$0.isFileURL}) else {note("请先结束当前操作。");return}
        self.fromFinder=fromFinder
        issues=[];resultFolder=nil;advanced=false;pending=nil;selection=[]
        if urls.count==1,let u=urls.first,(try? Revision.at(u)) != nil {
            if u.suffixName=="mvkey" {problem(Problem("请在设置中恢复密钥备份。"));return}
            pending=u;refreshHint()
        } else {selection=urls}
        note(root==nil ? "请先解锁后确认文件" : "请核对路径，再选择操作")
    }
    func beginJob(_ message:String)->TransferJob {
        let t=TransferJob();job=t;busy=true;progress=message;return t
    }
    func doneJob(){busy=false;job=nil;progress="";lastUse=Date()}
    func background<T>(_ message:String,_ task:@escaping(TransferJob)throws->T,_ apply:@escaping(T)->Void) {
        let t=beginJob(message)
        DispatchQueue.global(qos:.userInitiated).async {
            let result=Result{try t.check();return try task(t)}
            mainLater{
                self.doneJob()
                do {let value=try result.get();try t.check();apply(value)}
                catch is CancellationError {self.note("操作已停止，请检查已完成的文件。")}
                catch {self.problem(error)}
            }
        }
    }
    func encryptOne(){
        guard free,let u=pending,let root,let l=local else{return}
        let dest=u.appendingPathExtension("mv")
        background("正在加密并逐块校验…",{ job -> (Revision,Revision) in
            let r=try Revision.at(u)
            try Transfer.encrypt(u,dest,l.vault,root,check:job.check)
            return (r,try Revision.at(dest))
        }){ versions in
            self.requests([dest]);self.note("已加密并验证。原目录仍有明文。")
            if l.removeOriginal {
                self.run {
                    guard confirm("将明文原件移入废纸篓？",u.path+"\n请先关闭原文件。废纸篓和备份仍可能含明文。","移入废纸篓"),self.root != nil else{return}
                    try require(try Revision.at(u)==versions.0 && Revision.at(dest)==versions.1,"文件已变化，保留原件。")
                    try fm.trashItem(at:u,resultingItemURL:nil)
                    self.note("原件已移入废纸篓。")
                }
            }
        }
    }
    func processBatch(_ decrypt:Bool){
        guard free,root != nil else{return}
        guard !decrypt || !fromFinder else{return}
        let items=selection
        background("正在检查所选目录…",{try Selection(items,decrypt:decrypt,job:$0)}){ plan in
            self.issues=plan.errors
            if plan.files.isEmpty {self.problem(Problem("没有可处理的文件。已跳过隐藏项目、符号链接、包和不匹配的格式。"));return}
            self.run {
                let info=ByteCountFormatter.string(fromByteCount:plan.total,countStyle:.file)
                let title=(decrypt ? "导出明文" : "创建密文")+" · "+String(plan.files.count)+" 项 · "+info
                let notice = decrypt ? "导出的明文可被其他应用和同步服务读取。保留密文。" : "批量操作保留全部明文原件。"
                let mode=NSAlert()
                mode.messageText="选择输出位置"
                mode.informativeText=decrypt ? "建议选择未同步的本地目录，新建文件夹并保留层级。" : "可将密文集中到新的文件夹，再仅同步该文件夹。"
                for n in ["另存到新文件夹","在原位置生成","取消"] {mode.addButton(withTitle:n)}
                let option=mode.runModal().rawValue
                guard (1000...1001).contains(option),self.root != nil else{return}
                var location:URL?
                if option==1000 {
                    let p=NSOpenPanel();p.canChooseFiles=false;p.canChooseDirectories=true;p.canCreateDirectories=true;p.prompt="选择父目录"
                    guard p.runModal() == .OK,let dir=p.url else{return}
                    location=dir.appendingPathComponent((decrypt ? "MyVault-明文-":"MyVault-密文-")+String(UUID().uuidString.prefix(8)))
                }
                let folder=location
                let whereTo = folder?.path ?? "原位置"
                guard confirm(title,notice+"\n目标 · "+whereTo+"\n含子目录。跳过隐藏文件、包、密钥和符号链接。不覆盖同名文件。\n\n"+plan.files.prefix(4).map{$0.lastPathComponent}.joined(separator:"\n"),decrypt ? "确认导出明文" : "开始加密"),
                      let key=self.root,let v=self.local?.vault else{return}
                if let folder { try require(mkdir(folder.path,0o700)==0,"无法新建目标目录。") }
                let j=self.beginJob(title)
                DispatchQueue.global(qos:.userInitiated).async {
                    let (count,errors)=plan.process(v,key,decrypt:decrypt,job:j,output:folder){ i,u in
                        if i%10==0 || i+1==plan.files.count {
                            mainLater {if self.job === j {self.progress="正在处理 "+String(i+1)+" / "+String(plan.files.count)}}
                        }
                    }
                    mainLater{
                        self.doneJob();self.selection=[]
                        self.issues=self.root==nil ? []:errors;self.resultFolder=self.root==nil ? nil:folder
                        self.note("完成 "+String(count)+" / "+String(plan.files.count)+" 项 · 原件均保留"+(errors.isEmpty ? "" : " · 有未完成项目"))
                    }
                }
            }
        }
    }
    func openPrivate(){
        run{
            guard free,let u=pending,let v=local?.vault,let root else{return}
            let e=epoch
            let editor=try DocumentWindow(StreamReader(u,v,root))
            guard e==epoch else{return}
            viewer=editor;pending=nil
            editor.afterClose={ [weak self] in self?.viewer=nil;self?.note("已关闭文件。") }
            editor.present();note("已授权这份文件。锁定后仍可使用当前窗口。")
        }
    }
    func externalOpen(_ app:Handler){
        run {
            guard free,let u=pending,let v=local?.vault,root != nil else{return}
            let warning=Handler.oldOffice.contains(u.original.suffixName) ? u.lastPathComponent+"\n旧版 Office 格式将使用磁盘明文。仅打开可信文件，不要启用宏。请保存并关闭后手动回写。\n" : ""
            guard confirm("允许 "+app.label+" 读取临时明文？",warning+"仅在本次打开时生成明文。AI、同账户进程、缓存与备份可能读取它，锁定仓库也不会清除它。关闭外部应用中的文件后，必须回到这里结束放行。","临时放行"),let root else{return}
            try app.verify()
            let r=try StreamReader(u,v,root)
            let j=beginJob("正在创建已授权的临时明文…")
            DispatchQueue.global(qos:.userInitiated).async {
                let result=Result{try External(r,check:j.check)}
                mainLater {
                    self.doneJob()
                    do {
                        let session=try result.get()
                        if self.root==nil || (try? j.check())==nil {try session.finish(save:false);return}
                        self.external=session;self.pending=nil;self.note("当前存在临时明文。请在编辑完成后结束放行。")
                        NSWorkspace.shared.open([session.temp],withApplicationAt:app.url,configuration:.init()){_,error in
                            if let error {mainLater {
                                guard self.external?.temp==session.temp else{return}
                                if (try? Revision.at(session.temp))==session.initial,
                                   (try? session.finish(save:false)) != nil {self.external=nil}
                                self.leftovers=External.remains()
                                self.problem(error)
                            }}
                        }
                    } catch {self.problem(error);self.leftovers=External.remains()}
                }
            }
        }
    }
    func finishExternal(_ save:Bool){
        guard !busy,let s=external else{return}
        run{
            guard confirm(save ? "已保存并关闭外部文件？" : "放弃临时文件中的修改？",save ? "若有更改，将重新加密回原文件，然后移除本次临时文件。":"移除此临时明文。未同步的修改将丢失，原密文保留。",save ? "回写并结束" : "放弃并结束") else{return}
            busy=true;progress="正在处理临时文件…"
            DispatchQueue.global(qos:.userInitiated).async {
                let result=Result{try s.finish(save:save)}
                mainLater{
                    self.doneJob()
                    do {try result.get();self.external=nil;self.note("已移除本次临时文件。");self.leftovers=External.remains()}
                    catch {self.problem(error)}
                }
            }
        }
    }
    func exportGeneral(){
        run{
            guard free,let u=pending,root != nil else{return}
            let mode=NSAlert();mode.messageText="导出 "+u.original.lastPathComponent
            mode.informativeText="独立包包含 .mv 和独立备份。接收方只需 .mv 与对应密码，建议另设新密码。导出明文后，其他应用可以读取。"
            for t in ["新密码","沿用主密码","导出明文…","取消"]{mode.addButton(withTitle:t)}
            let i=mode.runModal().rawValue-1000
            guard (0...2).contains(i),let v=local?.vault,let key=root else{return}
            let e=epoch
            let reader=try StreamReader(u,v,key)
            if i==2 {
                let dest=try destination(u.original.lastPathComponent,title:"导出明文，注意同步目录")
                guard epoch==e else{return}
                background("正在验证并导出明文…",{try reader.extract(dest,check:$0.check)}){self.note("已导出明文，请注意保管。")}
            } else {
                let p=try password(i==0 ? "独立密码，至少 12 个字符" : "输入当前主密码",twice:i==0)
                if i==1 {_=try v.unlock(p)}
                let vault=try Vault.create(p)
                let dir=try destination(u.original.lastPathComponent+"-独立包.myvault",title:"创建独立加密文件夹")
                guard epoch==e else{return}
                background("正在创建新的独立加密包…",{j in
                    try require(mkdir(dir.path,0o700)==0,"无法新建导出文件夹。")
                    let backup=dir.appendingPathComponent("独立密钥.mvkey")
                    let r=try vault.backup(backup,p)
                    let a=try StreamKey(vault,r,ext:u.original.suffixName)
                    try a.store(dir.appendingPathComponent(u.lastPathComponent),size:reader.size,check:{try j.check();try reader.file.unchanged()},get:{o,n in try j.check();return try reader.range(o,n)})
                }){self.note("独立包已创建。请分开传递密码。")}
            }
        }
    }
    func showIssues(){
        let a=NSAlert();a.messageText="未处理项目 · "+String(issues.count)
        let view=NSTextView.scrollableTextView();view.frame=NSRect(x:0,y:0,width:490,height:250)
        let t=view.documentView as! NSTextView;t.isEditable=false;t.string=issues.joined(separator:"\n\n")
        a.accessoryView=view;a.runModal()
    }
}
