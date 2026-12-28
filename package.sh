#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
out="$PWD/build/.myvault.noindex"
work=$(mktemp -d "$out/package.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
trap 'exit 1' INT TERM HUP
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
name="MyVault-$version"
dest="$work/$name"
zip="$name-macOS.zip"
mkdir "$dest"
unzip -q "$out/MyVault.zip" -d "$dest"
cmp Info.plist "$dest/MyVault.app/Contents/Info.plist"
codesign --verify --deep --strict "$dest/MyVault.app"
cp "$dest/MyVault.app/Contents/MacOS/mv-recover" "$dest/"
cp -R AGENTS.md README.md README.zh-CN.md docs CHANGELOG.md 运行原理.md 验收报告.md TESTS.txt 试用文件 "$dest/"
(cd "$work" && /usr/bin/zip -Xqr "$zip" "$name" && unzip -q "$zip" -d verify &&
 codesign --verify --deep --strict "verify/$name/MyVault.app" &&
 diff -qr "$name" "verify/$name" && shasum -a 256 "$zip" > SHA256SUMS.txt)
mkdir -p Release/candidate
mv "$work/$zip" "$work/SHA256SUMS.txt" Release/candidate/
(cd Release/candidate && shasum -a 256 -c SHA256SUMS.txt)
