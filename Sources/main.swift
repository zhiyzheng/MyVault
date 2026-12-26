import SwiftUI
import Cocoa
import CryptoKit

let teal = Color(red:0.02,green:0.48,blue:0.44)
struct Action:View {
    var label:String,icon:String,primary:Bool,action:()->Void
    init(_ l:String,_ i:String,_ p:Bool=false,_ a:@escaping()->Void){label=l;icon=i;primary=p;action=a}
    var body:some View {
        Button(action:action){
            Label(label,systemImage:icon).font(.system(size:13,weight:.medium))
                .padding(.horizontal,14).frame(height:36)
                .foregroundStyle(primary ? Color.white:Color.primary)
                .background(primary ? teal:Color.primary.opacity(0.06),in:RoundedRectangle(cornerRadius:9))
        }.buttonStyle(.plain)
    }
}
struct MainView:View {
    @ObservedObject var m:Model
    var open:Bool {m.root != nil}
    var body:some View {
        VStack(alignment:.leading,spacing:19){
            HStack(spacing:12){
                Image(systemName:"lock.shield.fill").font(.system(size:27)).foregroundStyle(.white).frame(width:48,height:48).background(LinearGradient(colors:[teal,.indigo],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:14))
                VStack(alignment:.leading,spacing:2){
                    Text("MyVault").font(.system(size:24,weight:.bold,design:.rounded))
                    Text(m.local.map{"本机仓库  /  "+String($0.vault.id.uuidString.prefix(8))} ?? "本地文件加密").foregroundStyle(.secondary).font(.caption)
                }
                Spacer()
                if open {Action("锁定仓库","lock"){m.lock()}}
                if m.local != nil && !m.busy {Button{m.advanced.toggle()}label:{Image(systemName:m.advanced ? "xmark.circle":"gearshape").font(.title2)}.buttonStyle(.plain).help("仓库设置")}
            }
            if m.leftovers && m.external == nil {
                HStack{Label("发现上次遗留的临时明文",systemImage:"exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Spacer();Button("在访达检查"){NSWorkspace.shared.open(exposedDir)}
                    Button("刷新"){m.leftovers=External.remains()}
                }
            }
            if m.fromFinder && !open && (m.pending != nil || !m.selection.isEmpty) {
                Text("访达待加密 · "+(m.pending?.lastPathComponent ?? String(m.selection.count)+" 项")+" · 建库或解锁后请确认").lineLimit(1)
            }
            if m.advanced {settings}
            else if m.local == nil {
                card("lock.shield","创建你的文档仓库","用一个主密码保护文档、照片、影音和其他文件。首次建库需验证备份。已有新版密文可直接在下方恢复。"){
                    Action("创建仓库","plus",true){m.create()}
                    Action("从备份恢复","arrow.counterclockwise"){m.restore()}
                }
            } else {
                if !open {
                    card("lock","仓库已锁定",m.pending?.lastPathComponent ?? "解锁后，每份文件仍需单独确认。"){
                        Action("使用主密码","key",true){m.unlock()}
                        if m.local?.touch != nil {Action("Touch ID","touchid"){m.unlock(touch:true)}}
                    }
                }
                if let win=m.viewer {
                    card("lock.doc",win.url.lastPathComponent,"受保护窗口正在使用此文件。关闭该窗口后可继续选择其他文件。"){
                        Action("显示窗口","macwindow",true){win.present()}
                        Action("关闭文件","xmark"){win.w.performClose(nil)}
                    }
                } else if let x=m.external {
                    card("exclamationmark.triangle",x.target.lastPathComponent,"临时放行中 · 磁盘存在可读明文。请先保存并关闭外部文件，再结束放行。"){
                        Action("回写并结束","checkmark",true){m.finishExternal(true)}
                        Action("放弃修改","xmark"){m.finishExternal(false)}
                        Button("定位明文"){NSWorkspace.shared.activateFileViewerSelecting([x.temp])}
                    }
                } else if let s=m.active {
                    card("arrow.triangle.2.circlepath",s.target.lastPathComponent,"WPS 中显示为 "+s.file.lastPathComponent+"。按 ⌘S 后自动回写。请先在 WPS 关闭文档，再结束编辑。"){
                        if open {
                            Action("辅助填密","key.fill",true){m.fill()}
                            Action("查看文件密码","eye"){m.showPassword()}
                        }
                        Action("同步","arrow.clockwise"){m.sync()}
                        Action("结束编辑","checkmark"){m.finish()}
                    }
                    if m.failure {Button("保留副本并停止同步"){m.detach()}}
                } else if open {
                    if !m.selection.isEmpty {
                        card("folder",(m.fromFinder ? "访达加密" : "批量处理")+" · 已选 "+String(m.selection.count)+" 项",m.selection.prefix(2).map{$0.path}.joined(separator:"\n")+"\n包含子目录，保留所有原件，不覆盖同名文件。"){
                            Action("批量加密","lock",true){m.processBatch(false)}
                            if !m.fromFinder {Action("批量解密","lock.open"){m.processBatch(true)}}
                            Action("重新选择","folder"){m.pickInputs()}
                            Action("取消","xmark"){m.selection=[]}
                        }
                    } else if let u=m.pending {
                        let mv=u.pathExtension.lowercased()=="mv"
                        card(mv ? "doc.badge.gearshape":"doc.badge.plus",u.lastPathComponent,u.deletingLastPathComponent().path){
                            if mv && WorkKey.formats.contains(u.original.suffixName) {
                                Action("用 WPS 打开","arrow.up.forward.app",true){m.open()}
                                if u.original.suffixName=="csv" {Action("文本编辑","text.alignleft"){m.openPrivate()}}
                                Action("导出","square.and.arrow.up"){if m.legacy {m.output()} else {m.exportGeneral()}}
                                Action("恢复副本","clock.arrow.circlepath"){m.output(true)}
                            } else if mv {
                                let ext=u.original.suffixName
                                if Kind.show(ext){
                                    Action(Kind.text.contains(ext) ? "安全编辑" : Kind.media.contains(ext) ? "安全播放":"安全查看","lock.shield",true){m.openPrivate()}
                                }
                                Action("导出","square.and.arrow.up",!Kind.show(ext) && !Handler.oldOffice.contains(ext)){m.exportGeneral()}
                                let apps=Handler.handlers(ext)
                                if Handler.oldOffice.contains(ext),let wps=apps.first {
                                    Action("用 WPS 打开（临时明文）","exclamationmark.shield"){m.externalOpen(wps)}
                                } else if !apps.isEmpty {
                                    Menu("临时放行…"){ForEach(apps,id:\.label){app in Button(app.label){m.externalOpen(app)}}}.fixedSize()
                                }
                            } else {
                                Action("加密到原目录","lock",true){m.encryptOne()}
                                Text(m.local?.removeOriginal==true ? "校验后询问是否移除原件":"保留明文原件").font(.caption).foregroundStyle(.secondary)
                            }
                            Action("取消","xmark"){m.pending=nil;m.note("已取消")}
                        }
                    } else {
                        card("folder.badge.plus","选择文件或文件夹","从访达拖入一个或多个项目，或打开已有的 .mv。文件夹会包含子目录。"){
                            Action("选择文件或文件夹","folder",true){m.pickInputs()}
                            Text("文件名可见 · 内容加密").foregroundStyle(.secondary).font(.caption)
                        }
                    }
                }
            }
            if m.free && !m.advanced && !m.fromFinder {
                if open,let u=m.pending,u.suffixName=="mv" {
                    Text(m.recoveryHint).font(.callout).foregroundStyle(.secondary)
                }
                HStack {
                    Button("仅凭密码恢复文件…"){m.manageRecovery(updating:false)}
                    if open {Button("升级密文或更新恢复密码…"){m.manageRecovery(updating:true)}}
                }
                if !open {Text("仅限新版 .mv，直接另存为明文，无需创建或替换仓库。").font(.caption).foregroundStyle(.secondary)}
            }
            if let folder=m.resultFolder {Button("在访达显示输出文件夹"){NSWorkspace.shared.activateFileViewerSelecting([folder])}}
            if !m.issues.isEmpty { Button("查看未完成项目"){m.showIssues()} }
            if m.job != nil {Button("停止处理"){m.job?.cancel()}}
            Spacer(minLength:0)
            Divider()
            HStack(spacing:9){
                if m.busy { ProgressView().controlSize(.small) } else {Image(systemName:m.failure ? "exclamationmark.triangle.fill":"checkmark.circle").foregroundStyle(m.failure ? Color.orange:teal)}
                Text(m.busy ? (m.progress.isEmpty ? "正在校验并同步…":m.progress) : m.message).font(.callout).lineLimit(3).textSelection(.enabled)
                Spacer()
                Text("0.7.0  ·  本机版").font(.caption).foregroundStyle(.secondary)
            }
        }.padding(26).frame(minWidth:710,idealWidth:740,minHeight:600,idealHeight:620)
        .background(Color(nsColor:.windowBackgroundColor))
        .onDrop(of:["public.file-url"],isTargeted:nil){items in
            guard !items.isEmpty else{return false}
            let group=DispatchGroup()
            var urls=[URL]()
            let e=m.epoch
            for item in items {
                group.enter()
                item.loadDataRepresentation(forTypeIdentifier:"public.file-url"){data,_ in
                    mainLater {
                        if let data,let u=URL(dataRepresentation:data,relativeTo:nil),u.isFileURL {urls.append(u)}
                        group.leave()
                    }
                }
            }
            group.notify(queue:.main){if e==m.epoch && urls.count==items.count {m.requests(urls)}}
            return true
        }
    }
    func card<Content:View>(_ icon:String,_ title:String,_ subtitle:String,@ViewBuilder actions:()->Content)->some View {
        VStack(alignment:.leading,spacing:14){
            Label(title,systemImage:icon).font(.system(size:19,weight:.semibold)).lineLimit(1).truncationMode(.middle)
            Text(subtitle).font(.system(size:13)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true).lineLimit(3)
            HStack(spacing:8){actions()}.disabled(m.busy)
        }.padding(24).frame(maxWidth:.infinity,alignment:.leading)
        .background(Color(nsColor:.controlBackgroundColor),in:RoundedRectangle(cornerRadius:16))
        .overlay(RoundedRectangle(cornerRadius:16).stroke(Color.primary.opacity(0.07)))
    }
    var settings:some View {
        VStack(alignment:.leading,spacing:18){
            Text("仓库设置").font(.title2.bold())
            if open {
                Toggle("启用 Touch ID",isOn:Binding(get:{m.local?.touch != nil},set:{_ in m.setting(true)}))
                Toggle("加密校验后询问是否将明文移入废纸篓",isOn:Binding(get:{m.local?.removeOriginal==true},set:{_ in m.setting(false)}))
                HStack {
                    Action("修改主密码并重新备份","key"){m.create(change:true)}
                    Action("重新备份","externaldrive"){m.backupAgain()}
                    Action("创建应急备份","lifepreserver"){m.backupAgain(emergency:true)}
                }
                HStack {
                    Action("升级密文或更新恢复密码","arrow.triangle.2.circlepath"){m.manageRecovery(updating:true)}
                    Action("验证已有备份","checkmark.shield"){m.checkBackup()}
                }
            } else {Text("解锁后可修改密码及 Touch ID 设置。")}
            HStack {
                Action("从 .mvkey 恢复仓库","arrow.counterclockwise"){m.restore()}
                Action("仅凭密码恢复文件","lock.open"){m.manageRecovery(updating:false)}
            }
            Text("修改主密码后，请选中全部相关 .mv 更新恢复密码。未更新的新版文件仍用原密码恢复。旧版文件需先升级。").foregroundStyle(.secondary)
            Divider()
            Text("锁屏、休眠或 5 分钟未在 MyVault 中操作时锁定。已打开的文档仍可保存。加密工作副本请在 WPS 关闭后点击「结束编辑」。临时放行会产生明文，必须单独结束。\n\n请妥善保存密钥备份。辅助填密需要 macOS 辅助功能权限。文件名、剪贴板及 WPS 产生的其他副本不在保护范围内。").foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
        }.toggleStyle(.switch).disabled(!m.free)
    }
}
final class Delegate:NSObject,NSApplicationDelegate,NSWindowDelegate {
    let model=Model()
    var window:NSWindow!
    func applicationDidFinishLaunching(_ notification:Notification){
        let menu=NSMenu(),main=NSMenuItem()
        menu.addItem(main)
        let sub=NSMenu();main.submenu=sub
        sub.addItem(withTitle:"锁定仓库",action:#selector(lockNow),keyEquivalent:"l").target=self
        sub.addItem(withTitle:"退出 MyVault",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        sub.addItem(withTitle:"关闭窗口",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        let edit=NSMenuItem();menu.addItem(edit)
        let edits=NSMenu(title:"编辑");edit.submenu=edits
        for (n,k,s) in [("撤销","z","undo:"),("剪切","x","cut:"),("复制","c","copy:"),("粘贴","v","paste:"),("全选","a","selectAll:")] {edits.addItem(withTitle:n,action:NSSelectorFromString(s),keyEquivalent:k)}
        NSApp.mainMenu=menu
        window=NSWindow(contentRect:NSRect(x:0,y:0,width:740,height:620),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        window.contentView=NSHostingView(rootView:MainView(m:model))
        window.title="MyVault";window.isReleasedWhenClosed=false; window.delegate=self;window.center()
        present()
        let dn=DistributedNotificationCenter.default(),wn=NSWorkspace.shared.notificationCenter
        dn.addObserver(self,selector:#selector(screenOff),name:Notification.Name("com.apple.screenIsLocked"),object:nil)
        dn.addObserver(self,selector:#selector(screenOn),name:Notification.Name("com.apple.screenIsUnlocked"),object:nil)
        for n in [NSWorkspace.willSleepNotification,NSWorkspace.sessionDidResignActiveNotification,NSWorkspace.screensDidSleepNotification] {wn.addObserver(self,selector:#selector(lockNow),name:n,object:nil)}
        wn.addObserver(self,selector:#selector(terminated(_:)),name:NSWorkspace.didTerminateApplicationNotification,object:nil)
    }
    @objc func screenOff(){model.screenLocked=true;model.lock()}
    @objc func screenOn(){model.screenLocked=false}
    @objc func lockNow(){model.lock()}
    @objc func terminated(_ n:Notification){
        if let a=n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, a.processIdentifier==model.pid {
            model.lock();model.pid=nil;model.sync()
        }
    }
    func present(){window?.makeKeyAndOrderFront(nil);NSApp.activate(ignoringOtherApps:true)}
    func application(_ application:NSApplication,open urls:[URL]){
        present()
        model.requests(urls)
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool{present();return true}
    func windowWillClose(_ notification:Notification){model.lock()}
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        if model.busy || model.working {present();return .terminateCancel}
        if let editor=model.viewer {editor.w.performClose(nil);if model.viewer != nil {return .terminateCancel}}
        if model.external != nil {present();model.problem(Problem("请先结束临时放行，避免遗留明文。"));return .terminateCancel}
        if model.active != nil && !confirm("仍有工作副本","请先保存并关闭 WPS 文档，再结束编辑。现在退出会保留工作副本，可能需要手动恢复。","保留副本并退出"){present();return .terminateCancel}
        return .terminateNow
    }
}
umask(0o077)
signal(SIGPIPE,SIG_IGN)
let app=NSApplication.shared
let delegate=Delegate()
app.delegate=delegate
app.setActivationPolicy(.regular)
app.run()
