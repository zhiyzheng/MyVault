# MyVault

**English** · [简体中文](README.zh-CN.md)　｜　[Download for Mac](https://github.com/zhiyzheng/MyVault/releases/latest) · [Release notes (中文)](CHANGELOG.md)

**Encrypt individual files on your Mac before syncing a folder or sharing it with an AI assistant.** This guide covers MyVault 0.7.0 on Apple silicon running macOS 26 or later. Chinese labels below match the app.

[Get started](#start) · [Finder and folders](#finder) · [Open files](#open) · [WPS Office](#wps) · [Share](#share) · [Recovery](#recover) · [Change passwords](#upgrade) · [Privacy](#privacy) · [FAQ](#faq) · [Build](#build)

<a id="why"></a>
## Why I built MyVault

I back up notes to GitHub and use AI to organize drafts. A folder of project notes can also contain a private journal or a financial spreadsheet. I wanted to choose which files those tools could read without moving my entire workspace.

![Keep Journal.md local, encrypt it as Journal.md.mv and send only the encrypted copy to your sync folder](docs/images/protect-en.svg)

MyVault adds `.mv` to the filename. You decide where the encrypted copy goes. You can open it directly in MyVault and save edits back to the encrypted file. MyVault does not monitor folders, upload files or change another app’s permissions.

> **Originals stay on disk by default.** For a backup, use batch encryption to a new folder. Inspect the output and sync only the encrypted copies.
>
> **Moving to another Mac?** A [MYV3 file and its recovery password](#recover) are enough to recover the document. Older MYV1 and MYV2 files also require access to the original vault or its matching key backup.

A **vault** is a set of files that share a vault key. They can live on different drives. A `.mvkey` backup holds keys only. Back up your documents separately.

<a id="start"></a>
## Start with a file you can afford to lose

1. Download `MyVault-0.7.0-macOS.zip` and `SHA256SUMS.txt` from [Releases](https://github.com/zhiyzheng/MyVault/releases). Run `shasum -a 256 -c SHA256SUMS.txt` in the download folder to check integrity. The build is ad hoc signed and has not been notarized by Apple or independently audited. If macOS blocks it, verify the source and review [Apple’s guidance](https://support.apple.com/guide/mac-help/open-a-mac-app-from-an-unknown-developer-mh40616/mac).
2. Extract the ZIP and move `MyVault.app` to Applications. When updating, save and end all editing sessions, quit MyVault and **replace** `/Applications/MyVault.app`. Keep the ZIP and `mv-recover` offline. Remove extra extracted app copies to avoid duplicate search results.
3. Create a vault with a unique passphrase of at least 12 characters and at most 128 UTF-8 bytes. There is no default password. Save the `.mvkey` backup and let MyVault read it back to verify it. Store it separately from the password.
4. Copy a sample from `试用文件` to a local, unsynced folder. Drag it into MyVault and choose **加密到原目录**. Open the new `.mv` and check the content.
5. Close the file, press ⌘L and choose **仅凭密码恢复文件…**. Restore to a separate folder and compare the result with the original before relying on MyVault for important files.

<a id="finder"></a>
## Work with files and folders in Finder

| Goal | Action | What happens |
|---|---|---|
| Encrypt one file | Right-click → Services → 用 MyVault 加密, check the path and confirm | A sibling `.mv` appears. Settings can prompt you to move the original to Trash after verification. |
| Back up a folder tree | Select folders and individual files together → 批量加密 → 另存到新文件夹 | Relative paths are preserved. All originals stay in place. |
| Encrypt files in place | Choose 在原位置生成 | Both originals and encrypted copies remain in the same tree. |
| Restore a batch | Select files or folders in MyVault → 批量解密 | Check the output location for plaintext. The Finder service only encrypts. |

For example, keep `Work/Journal.md` outside the synced tree, put `Sync/Journal.md.mv` in it, and keep `Vault.mvkey` on a separate offline drive.

Batch operations descend into subfolders, deduplicate inputs and skip hidden items, packages, symbolic links and key backups. Encryption skips existing `.mv` files. Empty directories and full filesystem metadata are not preserved. Occupied destinations are skipped. Stopping or locking leaves completed files intact. Check **查看未完成项目** for the rest.

Editing the original does not update its encrypted copy. Encrypt again to a fresh location or edit the `.mv` directly. Avoid concurrent writes from multiple Macs. If plaintext has already been committed, adding ciphertext later leaves the old revisions in [Git history](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/removing-sensitive-data-from-a-repository).

<a id="open"></a>
## Open, edit and lock

Double-click a `.mv` or choose **Open With → MyVault**. Unlock the vault and choose an action for that file. Finish the current document before opening another.

| Format | Action | Limits |
|---|---|---|
| Markdown, TXT, JSON, source code | 安全编辑, then ⌘S | 12 MiB, UTF-8 or UTF-16 with BOM. Basic Markdown preview below 1 MiB. |
| PDF | 安全查看, zoom, highlight and save | 160 MiB. Restrictions may apply. Editing may invalidate signatures. |
| JPEG, PNG, HEIC, GIF | 安全查看 | 128 MiB, preview up to 8192 pixels on the long side. First frame only. |
| MP4, MOV, MP3, M4A, FLAC, WAV | 安全播放, seek on demand | Depends on system codecs. |
| Office and CSV | [WPS Office](#wps) or 文本编辑 for CSV | The format determines whether a plaintext copy is needed. |
| Other files, including empty files | Encrypt, recover or export | No built-in viewer required for recovery. |

**⌘L locks the vault.** Screen lock, sleep or about five minutes of inactivity in the main window also trigger locking. New access stops. Open documents can still be edited and saved. Existing windows and temporary plaintext remain available. Close documents and end external sessions before stepping away.

Enable Touch ID in settings after unlocking. It works on that Mac only. If an older setup needs verification, unlock with the master password and re-enable Touch ID.

<a id="wps"></a>
## Edit in WPS Office

![Modern formats use an encrypted working copy with automatic write-back. Legacy formats require a temporary plaintext copy and manual write-back](docs/images/wps-en.svg)

WPS may create caches or recovery files of its own. Only proceed on a trusted Mac. This integration expects `/Applications/wpsoffice.app` and a compatible Python 3.9 at `/usr/bin/python3`.

### DOCX, XLSX, PPTX, XLSM and CSV

1. Select the encrypted file and choose **用 WPS 打开**. Approve the working copy for this document.
2. When WPS prompts for a password, confirm that the only password dialog belongs to this document. Within 60 seconds choose **辅助填密** in MyVault. This requires Accessibility access. Alternatively, choose **查看文件密码**, authenticate in MyVault and enter the document password manually. **Never type your vault password into WPS.**
3. Press ⌘S in WPS. MyVault checks for changes about every two seconds. Wait for successful write-back or choose **同步**.
4. Save and close the document in WPS. Choose **结束编辑** in MyVault for the final check and cleanup.

Compatible modern Office files are limited to 64 MiB and 256 MiB unpacked. Already password-protected or incompatible originals can still be encrypted as generic files. Export the original if working-copy validation fails. WPS can change Office Agile encryption to Standard on save. Password, structure and ZIP checks cannot provide equivalent tamper detection. Keep macros disabled. A detected VBA project change stops XLSM write-back.

**CSV** opens as an encrypted XLSX workbook. Edit text in existing cells. Use the text editor to clear fields or change rows and columns. Formulas, non-text values, extra sheets and structural edits may prevent write-back. Formatting is not saved. Check column boundaries before editing. The importer recognizes commas and can infer tabs or semicolons. It accepts UTF-8, UTF-16 with BOM and round-trippable GB18030, up to 8 MiB, 100,000 fields and 32,767 UTF-16 units per cell.

**If sync fails**, keep the working copy. Close the document, choose **保留副本并停止同步**, reselect the original `.mv` and choose **恢复副本**. Compare the recovered version with the last successful save. For CSV, recovery produces a separate `.xlsx.mv`. Do not clear `~/Library/Application Support/MyVaultLocal/Sessions` by hand.

### DOC, XLS and PPT

Choose **用 WPS 打开（临时明文）** only if you accept that other processes may read the temporary file. Each session requires **临时放行**. Recognized legacy Office files up to 64 MiB are supported.

Save and close the document in WPS, then choose **回写并结束** in MyVault. Saving in WPS alone leaves the encrypted original unchanged. If validation fails, use **定位明文** and preserve your work. **放弃修改** discards pending edits.

<a id="share"></a>
## Share or use another app

- **Send an encrypted file.** For a generic file, choose 导出 → 新密码. The `.myvault` folder contains an independent `.mv` and key backup. A recipient with the current tool needs the exported `.mv` and export password. Send the password separately. Keep your own vault backup and master password private.
- **Send an Office document.** For DOCX or XLSX using the dedicated Office format, 导出 → 独立密码 creates an Office document protected by an opening password.
- **Export plaintext.** 导出 → 导出明文… leaves the original encrypted file intact. Anyone with access to the output can read it.
- **Edit externally.** 临时放行… may offer Typora, TextEdit, Preview, IINA or QuickTime Player. It creates readable plaintext. Save, close and choose 回写并结束. After a crash, inspect `~/Library/Application Support/MyVaultLocal/TemporaryPlaintext` before cleanup.

<a id="recover"></a>
## Recover a file or restore the vault

![MYV3 and the file’s password recover plaintext. A matching key backup and password restore the vault keys](docs/images/restore-en.svg)

| What you still have | Next step |
|---|---|
| MYV3 and its password | Recover files offline without the original Mac, configuration or key backup. |
| MYV1 or MYV2 | Use the original vault or its matching backup and password. A password alone is insufficient. |
| Working vault and password, lost backup | Choose 重新备份. |
| Emergency backup and its code | Restore the vault, change the password, verify a new backup and update the files. |
| Working Touch ID only | Export important files to a trusted location and verify them now. A new backup or password change requires the current password. |
| Only a key backup | Locate the encrypted documents. No document content is stored in the backup. |
| Only ciphertext, no usable credentials | There is no online password reset. |

**Recover documents.** On the first launch or locked screen choose **仅凭密码恢复文件…**. Select one file, several files or a folder. Keep original extensions such as `.xlsx.mv`. Use the password last applied to each file, grouping files by password. Independent exports use their export password. Save the plaintext separately. You can create a fresh vault and encrypt it again. Reusing a password will not recreate the original vault key.

**Restore keys.** Choose **从备份恢复** or **从 .mvkey 恢复仓库** with the backup and its password. This replaces the local vault configuration. Back up and verify any current vault first. To retrieve just one document without changing local settings, use the CLI.

<a id="cli"></a>
### Offline recovery without installing MyVault

Run the bundled Apple silicon Mac tool in Terminal. Use an existing destination folder and an unused filename with the original extension. Enter the password at the hidden prompt. Each command recovers one plaintext file.

```sh
# MYV3
./mv-recover "Journal.md.mv" "Restored.md"

# MYV1, MYV2 or MYV3 with the matching backup
./mv-recover "Vault.mvkey" "Budget.xlsx.mv" "Restored.xlsx"

# The installed app includes the same tool
/Applications/MyVault.app/Contents/MacOS/mv-recover "Photo.jpg.mv" "Restored.jpg"
```

<a id="backup"></a>
## Backups and password changes

In settings, use **验证已有备份** before migrating. It checks the backup without replacing the vault. **创建应急备份** generates a separate backup that requires a random emergency code. Store the two separately. Keep multiple copies of the encrypted documents too.

<a id="upgrade"></a>
### Upgrade old files or apply a new password

Installing a new app or saving a legacy file does not upgrade its recovery format. Files created through 0.5.1 need explicit migration. A password change also leaves offline copies untouched.

1. Keep the old encrypted files, backup and password. Close open documents and connect relevant drives.
2. To change the vault password, choose **修改主密码并重新备份**. Verify the new backup and re-enable Touch ID.
3. Choose **升级密文或更新恢复密码**. Select files or folders. MyVault validates and replaces files in place. Allow space for a temporary copy. Older apps cannot read upgraded files.
4. Check unfinished items and retry any failures. Test independent recovery with the new password before retiring backups. An untouched March copy still needs its March password after an April change.

**The vault root key stays the same.** An old backup and its old password can still unlock files in the same vault, including new files. If both leak, migrate to a fresh vault with new keys. Previously exposed copies remain exposed.

<a id="privacy"></a>
## What can an AI assistant read?

A normal file scan of a directory containing only encrypted copies reveals filenames, extensions, paths and approximate sizes. Unlocking does not expand the entire directory into plaintext. Use neutral filenames and provide redacted copies when an assistant needs readable text.

MyVault cannot prevent access to originals, Trash, exports, temporary plaintext, external caches or sync history. It does not block screen capture, Accessibility control, clipboard access, memory inspection or network traffic.

MYV3 protects a file key in two ways, through the vault key and through the file’s recovery password. This enables offline recovery and also allows offline password guesses. Use a long unique passphrase. Recovery cannot repair corrupted ciphertext. See [format details (中文)](运行原理.md).

<a id="faq"></a>
## Common questions

**How do I identify an old file?** Unlock its vault and select the file to see the recovery status. All generations use `.mv`.

**Why did recovery fail?** Check the complete download, original extension and last recovery password for that copy. Preserve all versions and try the matching backup.

**Where is the Finder action?** Launch the installed app once and check Services. For decryption, open the app directly.

**Can Obsidian read encrypted Markdown?** MyVault protects whole files. For selected passages in a note, see [MyCrypt](https://github.com/zhiyzheng/MyCrypt). The formats are different.

<a id="build"></a>
## Build and keep one installed copy

Use the macOS SDK, Swift and Apple command-line tools from the repository root. Office dependencies and licenses are in [Vendor](https://github.com/zhiyzheng/MyVault/tree/main/Vendor).

```sh
bash build.sh
bash recovery-test.sh
bash office-test.sh
bash test.sh
bash batch-test.sh
bash stream-test.sh
bash external-test.sh
bash install.sh --self-test
bash package.sh
# Optional local update after quitting MyVault
bash install.sh
bash check-apps.sh
```

Build and package scripts assemble temporary bundles under `build/.myvault.noindex/` and clean them up on exit. The release ZIP and checksum go to `Release/candidate/`. Installation archives the previous app under `build/.myvault.noindex/backups/` and swaps in the new bundle at `/Applications/MyVault.app`. The backup excludes user data. Manually extracted copies elsewhere can still appear in search. See [release rules](AGENTS.md).

The 0.7.0 recovery suite restored 17 synthetic samples byte for byte with the vault configuration and backup removed. This tested a separate process on one Mac. Physical Touch ID, real screen locking and a second physical Mac were outside that test.

[Validation report (中文)](验收报告.md) · [Test output](TESTS.txt) · [Recovery test](https://github.com/zhiyzheng/MyVault/blob/main/Tests/Recovery/disaster.py)
