import Foundation
import CryptoKit
umask(0o077)
let args=CommandLine.arguments
guard (args.count==3 || args.count==4), isatty(STDIN_FILENO)==1 else {
    print("仅凭密码：mv-recover 文档.docx.mv 新的明文.docx\n使用备份：mv-recover 仓库.mvkey 文档.docx.mv 新的明文.docx\n需要交互终端。请注意，导出后的文件不再加密。")
    exit(2)
}
do {
    let input=URL(fileURLWithPath:args[args.count-2])
    let output=URL(fileURLWithPath:args.last!)
    func prompt() throws -> String {
        var old=termios()
        guard tcgetattr(STDIN_FILENO,&old)==0 else {throw Problem("终端不可用。")}
        var hidden=old
        hidden.c_lflag &= ~tcflag_t(ECHO)
        guard tcsetattr(STDIN_FILENO,TCSAFLUSH,&hidden)==0 else {throw Problem("无法隐藏输入，已停止。")}
        defer { _ = tcsetattr(STDIN_FILENO,TCSANOW,&old);fputs("\n",stderr) }
        fputs("主密码：",stderr)
        guard let password=readLine() else {throw Problem("未读取到密码。")}
        return password
    }
    if args.count==3 {
        try Recovery.extract(input,output,prompt())
    } else {
        let v=try Vault.load(URL(fileURLWithPath:args[1]))
        try Transfer.decrypt(input,output,v,v.unlock(prompt()))
    }
    print("已验证并导出明文，请注意保管。")
} catch {fputs(error.localizedDescription+"\n",stderr);exit(1)}
