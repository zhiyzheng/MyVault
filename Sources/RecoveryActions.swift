import Cocoa
import CryptoKit

extension Model {
    func refreshHint() {
        legacy=false;recoveryHint=""
        guard let u=pending,u.suffixName=="mv" else{return}
        guard let layout=try? Layout(Disk(u)) else {recoveryHint="文件头不可读，请检查文件。";return}
        legacy=layout.office
        guard let env=layout.envelope else {recoveryHint="旧版密文 · 请先升级，才能仅凭密码恢复。";return}
        if let v=local?.vault,let root,let base=v.recovery,
           let dek=try? env.withVault(v,root) {
            recoveryHint=env.salt==v.salt && (try? env.withBase(base))==dek
                ? "文件头已验证 · 支持用当前主密码单独恢复。"
                : "恢复信息与当前仓库不同 · 建议更新恢复密码。"
        } else {recoveryHint="新版密文 · 可用文件对应的密码尝试恢复。"}
    }
    func backupAgain(emergency:Bool=false){
        run {
            guard free,let v=local?.vault,let root else{return}
            let e=epoch
            var pass=try password("验证仓库主密码")
            try require(try v.unlock(pass)==root && e==epoch,"验证未通过。")
            var backup=v
            if emergency {
                pass=bytes(SymmetricKey(size:.bits256)).base64EncodedString()
                let alert=NSAlert()
                alert.messageText="请离线记下应急码"
                alert.informativeText="应急码仅配合本次应急备份使用。请分开保管。恢复仓库后请立即修改主密码。\n\n"+pass
                alert.addButton(withTitle:"已记录，验证应急码")
                alert.addButton(withTitle:"取消")
                alert.window.sharingType = .none
                guard alert.runModal() == .alertFirstButtonReturn,e==epoch else{return}
                try require(try password("重新输入应急码")==pass,"应急码不一致，未写入备份。")
                backup=try Vault.create(pass,id:v.id,root:root)
            }
            let name=(emergency ? "MyVault-应急-":"MyVault-备份-")+String(UUID().uuidString.prefix(8))+".mvkey"
            let u=try destination(name,title:"请将备份和密码分开保管")
            try require(e==epoch && !screenLocked,"已锁定。")
            try require(try backup.backup(u,pass)==root,"备份校验失败。")
            note("已验证新备份。仓库及原文件未改变。")
        }
    }
    func checkBackup() {
        run {
            guard free,let v=local?.vault,let root else{return}
            let e=epoch
            let b=try Vault.load(pick(["mvkey"],title:"验证备份，不替换仓库"))
            let k=try b.unlock(password("输入该备份对应的密码或应急码"))
            try require(e==epoch && b.id==v.id && k==root,"备份与当前仓库不匹配，或验证已取消。")
            note("备份可以恢复当前仓库。未更改本机配置。")
        }
    }
    func manageRecovery(updating:Bool) {
        run {
            guard free,!screenLocked,!updating || root != nil else{return}
            let e=epoch
            var inputs:[URL]
            if !advanced,let u=pending,u.suffixName=="mv" {inputs=[u]}
            else if !advanced && !selection.isEmpty {inputs=selection}
            else {
                let p=NSOpenPanel()
                p.title=updating ? "选择要更新的 .mv 或文件夹":"选择要用相同密码恢复的 .mv 或文件夹"
                p.canChooseDirectories=true;p.canChooseFiles=true;p.allowsMultipleSelection=true
                guard p.runModal() == .OK else{return}
                inputs=p.urls
            }
            guard epoch==e else{return}
            advanced=false;issues=[];resultFolder=nil
            background("正在查找密文…",{job in try Selection(inputs,decrypt:true,job:job)}){plan in
                self.run {
                    self.issues=plan.errors
                    guard let first=plan.files.first else {throw Problem("未找到可处理的 .mv，已忽略隐藏项、包和符号链接。")}
                    let count=plan.files.count
                    let summary=String(count)+" 份密文，含子目录。忽略隐藏项、包和符号链接。\n"+plan.files.prefix(3).map{$0.path}.joined(separator:"\n")
                    if updating {
                        guard let v=self.local?.vault,let root=self.root else{return}
                        guard confirm("升级或更新恢复密码？",summary+"\n\n将用当前主密码更新所选仓库文件。逐份验证并原位替换，旧版应用无法读取。请先备份并关闭编辑器。停止时已完成的更新会保留。","确认更新"),self.epoch==e else{return}
                        self.runFiles(plan,updating:true,folder:nil){u,_,job in
                            try Recovery.update(u,v,root,check:job.check)
                        }
                    } else {
                        if count==1,try Layout(Disk(first)).envelope==nil {throw Problem("旧版文件需要原仓库或 .mvkey，无法仅凭主密码恢复。")}
                        let p=try password("仅凭密码恢复 "+String(count)+" 份文件",note:summary+"\n\n输入加密或上次更新恢复信息时的密码。将另存为明文，其他应用和同步服务可能读取。不会替换本机仓库。")
                        let folder:URL?,single:URL?
                        if count==1 {
                            single=try destination("恢复-"+first.original.lastPathComponent,title:"另存为明文，请选择安全位置")
                            folder=nil
                        } else {
                            let picker=NSOpenPanel()
                            picker.canChooseFiles=false;picker.canChooseDirectories=true;picker.canCreateDirectories=true
                            picker.prompt="选择明文输出位置"
                            guard picker.runModal() == .OK,let parent=picker.url else{return}
                            folder=parent.appendingPathComponent("MyVault-恢复-"+String(UUID().uuidString.prefix(8)))
                            single=nil
                        }
                        guard self.epoch==e else{return}
                        if let folder {try require(mkdir(folder.path,0o700)==0,"输出目录创建失败。")}
                        self.runFiles(plan,updating:false,folder:folder){u,plan,job in
                            let out:URL
                            if let single {out=single}
                            else if let folder {out=try plan.mirrored(u,in:folder).original}
                            else {throw Problem("输出位置不可用。")}
                            try Recovery.extract(u,out,p,check:job.check)
                            return true
                        }
                    }
                }
            }
        }
    }
    private func runFiles(_ plan:Selection,updating:Bool,folder:URL?,operation:@escaping(URL,Selection,TransferJob)throws->Bool) {
        let task=beginJob("正在验证文件…")
        let n=plan.files.count
        DispatchQueue.global(qos:.userInitiated).async {
            var errors=plan.errors,changed=0,current=0
            for (i,u) in plan.files.enumerated() {
                do {
                    try task.check()
                    mainLater {if self.job === task {self.progress="正在校验 "+String(i+1)+" / "+String(n)}}
                    if try operation(u,plan,task) {changed+=1} else {current+=1}
                } catch is CancellationError {break}
                catch {errors.append(u.path+" · "+error.localizedDescription)}
            }
            let result=(updating ? "已更新 "+String(changed)+" 份，已是最新 "+String(current)+" 份":"已恢复明文 "+String(changed)+" 份")+"，共 "+String(n)+" 份。"
            let failures=errors
            mainLater {
                self.doneJob()
                if (try? task.check())==nil {self.note("操作已停止。"+result);return}
                self.refreshHint();self.issues=failures;self.resultFolder=folder
                if failures.isEmpty {self.note(result)}
                else {self.problem(Problem(result+"请查看未完成项目。"+(n==1 ? failures[0].components(separatedBy:" · ").last!:"")))}
            }
        }
    }
}
