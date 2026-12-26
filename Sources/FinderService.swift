import Cocoa

enum FinderInput {
    static func files(_ pasteboard:NSPasteboard) throws -> [URL] {
        let options:[NSPasteboard.ReadingOptionKey:Any] = [.urlReadingFileURLsOnly:true]
        let legacy=NSPasteboard.PasteboardType("NSFilenamesPboardType")
        let urls:[URL]
        if let paths=pasteboard.propertyList(forType:legacy) as? [String], !paths.isEmpty {
            try require(paths.allSatisfy{$0.hasPrefix("/")}, "选择中包含无效路径。")
            urls=paths.map{URL(fileURLWithPath:$0)}
        } else {
            urls=(pasteboard.readObjects(forClasses:[NSURL.self],options:options) as? [URL]) ?? []
        }
        try require(!urls.isEmpty,"请在访达中选择文件或文件夹。")
        var seen=Set<String>()
        let files=urls.filter{u in
            u.isFileURL && (u.host ?? "").isEmpty && !["mv","mvkey"].contains(u.suffixName)
                && seen.insert(u.standardizedFileURL.path).inserted
        }
        try require(!files.isEmpty,"已跳过密文和密钥备份。要打开 .mv，请用 MyVault 打开。")
        return files
    }
}

extension Delegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider=self
    }
    @objc(myVaultEncrypt:userData:error:)
    func myVaultEncrypt(_ board:NSPasteboard, userData:String?, error errorOut:AutoreleasingUnsafeMutablePointer<NSString?>) {
        do {
            try require(model.free && !model.working && !model.screenLocked && NSApp.modalWindow == nil,"请先结束当前操作，再从访达选择文件。")
            let urls=try FinderInput.files(board)
            model.requests(urls,fromFinder:true)
            present()
        } catch {
            errorOut.pointee=error.localizedDescription as NSString
        }
    }
}
