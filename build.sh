#!/bin/bash
# Build outside indexed source and release directories. Leave no runnable app bundle.
set -euo pipefail
cd "$(dirname "$0")"
out="$PWD/build/.myvault.noindex"
mkdir -p "$out"
work=$(mktemp -d "$out/build.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
trap 'exit 1' INT TERM HUP
app="$work/MyVault.app"
d="$app/Contents"
mkdir -p "$d"/{MacOS,Resources}
swiftc -O -module-cache-path "$PWD/build/cache" Sources/*.swift -o "$d/MacOS/MyVault"
cp Sources/office.py Sources/csvbook.py "$d/Resources/"
cp -R Vendor "$d/Resources/"
cp Info.plist "$d/"
if test -f MyVault.icns; then cp MyVault.icns "$d/Resources/"; fi
swiftc -O -module-cache-path "$PWD/build/cache" Sources/{Core,Envelope,Stream,Recovery}.swift Tools/main.swift -o "$d/MacOS/mv-recover"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --deep --strict "$app"
(cd "$work" && /usr/bin/zip -Xqr MyVault.zip MyVault.app)
# Tests need the Python bridge and its dependencies, not a registered macOS app.
ditto "$d/Resources" "$out/Resources"
cp "$d/MacOS/mv-recover" "$work/mv-recover"
mv "$work/mv-recover" ./mv-recover
mv "$work/MyVault.zip" "$out/MyVault.zip"
echo "Built build/.myvault.noindex/MyVault.zip and mv-recover"
