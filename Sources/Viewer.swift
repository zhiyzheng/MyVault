import Cocoa
import PDFKit
import AVKit
import ImageIO

final class DocumentWindow:NSObject,NSWindowDelegate,NSTextViewDelegate {
    let source:StreamReader, url:URL, w:NSWindow
    var rev:Revision, afterClose:(()->Void)?
    var text:NSTextView?, original:PlainText?, pdf:PDFView?, player:AVPlayerView?, media:MediaStream?
    var dirty=false, editor:NSScrollView?, preview:NSTextView?, markdown=false
    let status=NSTextField(labelWithString:"仅在内存中解密")
    let actions=NSStackView()
    var observer:NSKeyValueObservation?
    var saveButton:NSButton?
    init(_ src:StreamReader) throws {
        source=src; rev=src.file.rev;url=src.file.url
        w=NSWindow(contentRect:NSRect(x:0,y:0,width:910,height:650),styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
        super.init()
        w.title=url.original.lastPathComponent+"  ·  MyVault"
        w.isReleasedWhenClosed=false;w.delegate=self;w.isRestorable=false
        w.minSize=NSSize(width:580,height:380);w.center();w.sharingType = .none
        w.collectionBehavior.insert(.fullScreenPrimary)
        let root=w.contentView!
        actions.orientation = .horizontal;actions.spacing=12
        status.textColor = .secondaryLabelColor;status.lineBreakMode = .byTruncatingMiddle
        actions.addArrangedSubview(status)
        let spacer=NSView();spacer.setContentHuggingPriority(.defaultLow,for:.horizontal);actions.addArrangedSubview(spacer)
        let ext=url.original.suffixName
        let body:NSView
        if Kind.text.contains(ext) {
            let p=try PlainText(src.whole(12*1024*1024))
            original=p
            let scroll=NSTextView.scrollableTextView()
            let t=scroll.documentView as! NSTextView
            t.isRichText=false;t.importsGraphics=false;t.allowsUndo=true;t.usesFindBar=true
            t.isAutomaticSpellingCorrectionEnabled=false;t.isAutomaticTextReplacementEnabled=false
            t.isAutomaticQuoteSubstitutionEnabled=false;t.isAutomaticDashSubstitutionEnabled=false
            t.isAutomaticLinkDetectionEnabled=false;t.isContinuousSpellCheckingEnabled=false
            t.isGrammarCheckingEnabled=false;t.isAutomaticDataDetectionEnabled=false
            if #available(macOS 15,*) {t.writingToolsBehavior = .none}
            t.font = .monospacedSystemFont(ofSize:15,weight:.regular)
            t.textContainerInset=NSSize(width:28,height:24)
            t.string=p.string;t.delegate=self;text=t;editor=scroll;body=scroll
            if ["md","markdown"].contains(ext){
                button("预览排版",#selector(toggleMD))
            }
            button("保存密文",#selector(saveAction),"s")
            w.initialFirstResponder=t
        } else if ext=="pdf" {
            guard let doc=try PDFDocument(data:src.whole(160*1024*1024)) else {throw Problem("无法解析 PDF。")}
            if doc.isLocked {
                let p=try password("输入 PDF 原有的打开密码")
                try require(doc.unlock(withPassword:p),"PDF 密码错误。")
            }
            let view=PDFView();view.document=doc;view.autoScales=true;view.displayMode = .singlePageContinuous
            pdf=view;body=view
            button("缩小",#selector(less));button("放大",#selector(more))
            if !doc.isEncrypted && doc.allowsCommenting {
                button("高亮选区",#selector(highlight));button("保存密文",#selector(saveAction),"s")
            } else { status.stringValue="受限制的 PDF · 只读" }
        } else if Kind.images.contains(ext) {
            guard let source=CGImageSourceCreateWithData(try src.whole(128*1024*1024) as CFData,nil),
                  let cg=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:8192,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary) else {throw Problem("系统无法显示这张图片。")}
            let view=NSImageView(image:NSImage(cgImage:cg,size:NSSize(width:cg.width,height:cg.height)))
            view.imageScaling = .scaleProportionallyUpOrDown
            view.isEditable=false;view.allowsCutCopyPaste=false
            let scroll=NSScrollView();scroll.documentView=view;scroll.allowsMagnification=true
            scroll.minMagnification=0.02;scroll.maxMagnification=12
            scroll.hasHorizontalScroller=true;scroll.hasVerticalScroller=true
            editor=scroll;body=scroll
            button("适合窗口",#selector(fit));button("缩小",#selector(less));button("放大",#selector(more))
            status.stringValue="图片预览 · 只读"
        } else if Kind.media.contains(ext) {
            let m=MediaStream(src);media=m
            let view=AVPlayerView();let item=AVPlayerItem(asset:m.asset)
            view.player=AVPlayer(playerItem:item);view.controlsStyle = .floating;view.showsFullScreenToggleButton=true
            player=view;body=view
            status.stringValue="按需解密 · 点击播放"
            observer=item.observe(\.status,options:[.initial,.new]){[weak self] i,_ in
                if i.status == .failed { DispatchQueue.main.async {self?.status.stringValue="解码失败，请确认格式或导出后使用其他播放器。"} }
            }
        } else {throw Problem("此格式可完整加密与导出，暂不支持内置查看。")}
        for v in [actions,body] { v.translatesAutoresizingMaskIntoConstraints=false;root.addSubview(v) }
        NSLayoutConstraint.activate([actions.leadingAnchor.constraint(equalTo:root.leadingAnchor,constant:18),actions.trailingAnchor.constraint(equalTo:root.trailingAnchor,constant:-18),actions.topAnchor.constraint(equalTo:root.topAnchor),actions.heightAnchor.constraint(equalToConstant:52),body.topAnchor.constraint(equalTo:actions.bottomAnchor),body.leadingAnchor.constraint(equalTo:root.leadingAnchor),body.trailingAnchor.constraint(equalTo:root.trailingAnchor),body.bottomAnchor.constraint(equalTo:root.bottomAnchor)])
        root.layoutSubtreeIfNeeded()
        if Kind.images.contains(ext) {fit()}
    }
    func button(_ name:String,_ action:Selector,_ key:String=""){
        let b=NSButton(title:name,target:self,action:action)
        if !key.isEmpty {b.keyEquivalent=key;b.keyEquivalentModifierMask = .command;saveButton=b}
        actions.addArrangedSubview(b)
    }
    func present(){w.makeKeyAndOrderFront(nil)}
    @objc func fit(){
        guard let s=editor,let v=s.documentView else{return}
        s.magnification=max(0.02,min(s.contentSize.width/max(1,v.frame.width),s.contentSize.height/max(1,v.frame.height),1))
    }
    @objc func more(){pdf?.zoomIn(nil);if let s=editor{s.magnification=min(12,s.magnification*1.3)}}
    @objc func less(){pdf?.zoomOut(nil);if let s=editor{s.magnification=max(0.02,s.magnification/1.3)}}
    @objc func toggleMD(_ sender:NSButton) {
        guard let t=text,let scroll=editor else{return}
        if markdown {
            scroll.documentView=t;preview=nil;markdown=false;sender.title="预览排版";w.makeFirstResponder(t);return
        }
        guard t.string.utf8.count<1024*1024 else{status.stringValue="超过 1 MiB，请在源码模式编辑";return}
        let v=NSTextView(frame:scroll.contentView.bounds)
        v.isEditable=false;v.autoresizingMask=[.width];v.isVerticallyResizable=true
        v.textContainer?.widthTracksTextView=true;v.textContainerInset=NSSize(width:32,height:24)
        let result=NSMutableAttributedString()
        var code=false
        for part in t.string.components(separatedBy:"\n"){
            if part.hasPrefix("```") {code.toggle();continue}
            let level=part.prefix(while:{$0=="#"}).count
            let heading = !code && level>0 && level<=6 && part.dropFirst(level).first==" "
            let s=heading ? String(part.dropFirst(level+1)) : (part.hasPrefix("- ") && !code ? "• "+String(part.dropFirst(2)):part)
            let font:NSFont = code ? .monospacedSystemFont(ofSize:14,weight:.regular):heading ? .boldSystemFont(ofSize:CGFloat(30-level*2)):.systemFont(ofSize:16)
            let a=NSMutableAttributedString(string:s+"\n",attributes:[.font:font,.foregroundColor:NSColor.textColor])
            if !code && !heading,let reg=try? NSRegularExpression(pattern:"\\*\\*([^*]+)\\*\\*") {
                for m in reg.matches(in:s,range:NSRange(s.startIndex...,in:s)).reversed(){
                    a.replaceCharacters(in:m.range,with:NSAttributedString(string:(s as NSString).substring(with:m.range(at:1)),attributes:[.font:NSFont.boldSystemFont(ofSize:16),.foregroundColor:NSColor.textColor]))
                }
            }
            result.append(a)
        }
        v.textStorage?.setAttributedString(result);preview=v;scroll.documentView=v;markdown=true;sender.title="继续编辑"
    }
    @objc func highlight(){
        guard let selection=pdf?.currentSelection else{status.stringValue="请先选择要高亮的文字";return}
        for line in selection.selectionsByLine(){for page in line.pages{
            let a=PDFAnnotation(bounds:line.bounds(for:page),forType:.highlight,withProperties:nil)
            a.color=NSColor.systemYellow.withAlphaComponent(0.45);page.addAnnotation(a);changed()
        }}
        pdf?.clearSelection()
    }
    func changed(){dirty=true;w.isDocumentEdited=true;status.stringValue="未保存 · ⌘S 更新密文"}
    func textDidChange(_ notification:Notification){changed()}
    @objc func saveAction(){_ = save()}
    func save()->Bool {
        guard dirty else{return true}
        do {
            let bytes:Data
            if let t=text,let original {bytes=try original.data(t.string)}
            else if let doc=pdf?.document,let data=doc.dataRepresentation(),PDFDocument(data:data)?.pageCount==doc.pageCount {bytes=data}
            else {throw Problem("文档不能保存。")}
            try source.access.storeData(bytes,to:url,replace:rev)
            rev=try Revision.at(url)
            dirty=false;w.isDocumentEdited=false;status.stringValue="已加密保存 · "+Date().formatted(date:.omitted,time:.standard)
            return true
        } catch {status.stringValue=error.localizedDescription;return false}
    }
    func windowShouldClose(_ sender:NSWindow)->Bool {
        guard dirty else{return true}
        let a=NSAlert();a.messageText="保存对这份文档的更改？";a.informativeText=url.lastPathComponent
        for s in ["保存密文","取消","放弃修改"] {a.addButton(withTitle:s)}
        switch a.runModal().rawValue {case 1000:return save();case 1002:return true;default:return false}
    }
    func windowWillClose(_ notification:Notification){
        observer=nil;player?.player?.pause();player?.player=nil;media?.stop()
        afterClose?()
    }
}
