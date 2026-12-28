#!/bin/bash
set -euo pipefail
app=/Applications/MyVault.app
codesign --verify --deep --strict "$app"
plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist"
/usr/bin/python3 - <<'PY'
import re, subprocess
ls = '/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister'
query = 'kMDItemCFBundleIdentifier == "local.zhiyzheng.myvault*"cd || kMDItemFSName == "*MyVault*.app"cd || (kMDItemContentType == "com.apple.application-bundle" && kMDItemDisplayName == "MyVault*"cd)'
def lines(*args):
    return subprocess.check_output(args).decode(errors='replace').splitlines()
indexed = set(lines('/usr/bin/mdfind', query))
registered = {m[1] for line in lines(ls, '-dump')
              if (m := re.match(r'^\s*path:\s+(/.*/[^/]*myvault[^/]*\.app)(?:\s|$)', line, re.I))}
for name, paths in [('Spotlight', indexed), ('Launch Services', registered)]:
    print(name, sorted(paths))
if indexed != registered or indexed != {'/Applications/MyVault.app'}:
    raise SystemExit('Check missing or duplicate search entries.')
PY
