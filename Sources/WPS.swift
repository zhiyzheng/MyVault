import Cocoa
import Security
import ApplicationServices

enum WPS {
    static let path = URL(fileURLWithPath:"/Applications/wpsoffice.app")
    static let identifier = "com.kingsoft.wpsoffice.mac"
    static func requirement() throws -> SecRequirement {
        var req:SecRequirement?
        let rule = "anchor apple generic and identifier \"com.kingsoft.wpsoffice.mac\" and certificate leaf[subject.OU] = \"YK4WKE5WAM\""
        guard SecRequirementCreateWithString(rule as CFString,[],&req) == errSecSuccess, let req else { throw Problem("无法创建签名校验规则。") }
        return req
    }
    static func verify() throws {
        var code:SecStaticCode?
        guard SecStaticCodeCreateWithPath(path as CFURL,[],&code) == errSecSuccess,let code,
              try SecStaticCodeCheckValidity(code,[],requirement()) == errSecSuccess else { throw Problem("无法验证本机 WPS Office 的身份，已停止打开。") }
    }
    static func running(_ pid:pid_t) throws {
        var code:SecCode?
        let attrs = [kSecGuestAttributePid as String:NSNumber(value:pid)] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil,attrs,[],&code) == errSecSuccess,let code,
              try SecCodeCheckValidity(code,[],requirement()) == errSecSuccess else { throw Problem("WPS 进程校验失败。") }
    }
    static func holds(_ file:URL, _ pid:pid_t) -> Bool {
        let proc = Process(), pipe = Pipe()
        proc.executableURL = URL(fileURLWithPath:"/usr/sbin/lsof")
        proc.arguments = ["-nP","-a","-p",String(pid),"-Fp",file.path]
        proc.standardOutput = pipe; proc.standardError = FileHandle.nullDevice
        do { try proc.run() } catch { return false }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        return proc.terminationStatus == 0 && String(decoding:data,as:UTF8.self).split(separator:"\n").contains(Substring("p"+String(pid)))
    }
    static func value(_ e:AXUIElement,_ name:String) -> CFTypeRef? {
        var v:CFTypeRef?
        guard AXUIElementCopyAttributeValue(e,name as CFString,&v) == .success else { return nil }
        return v
    }
    static func element(_ e:AXUIElement,_ name:String) -> AXUIElement? {
        guard let item = value(e,name),CFGetTypeID(item)==AXUIElementGetTypeID() else {return nil}
        return (item as! AXUIElement)
    }
    static func fill(_ s:Session,_ pid:pid_t) throws {
        try require(AXIsProcessTrusted(),"未授权辅助功能。可在系统设置中自行授权，或查看单份文档密码。")
        try running(pid)
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app,1)
        let failure = Problem("无法确认密码框对应本文件，已停止。请核对 WPS 后手动输入单份文档密码。")
        guard let dialog = element(app,kAXFocusedWindowAttribute),
              value(dialog,kAXTitleAttribute) as? String == "文档已加密",
              let field = element(app,kAXFocusedUIElementAttribute),
              value(field,kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole,
              let win = element(field,kAXWindowAttribute), CFEqual(win,dialog),
              let val = value(field,kAXValueAttribute) as? String, val.isEmpty,
              holds(s.file,pid),try digest(read(s.file)) == s.saved else { throw failure }
        if let ref = value(dialog,kAXDocumentAttribute) as? String,!ref.isEmpty {
            guard ref == s.file.path || URL(string:ref)?.path == s.file.path else {throw failure}
        }
        guard let still = element(app,kAXFocusedUIElementAttribute),CFEqual(still,field),
              AXUIElementSetAttributeValue(field,kAXValueAttribute as CFString,s.key.password as CFString) == .success else {throw failure}
        // Never synthesize keystrokes, click another window or put secrets on the pasteboard.
    }
}
