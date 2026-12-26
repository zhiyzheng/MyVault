#!/bin/bash
set -eu
cd "$(dirname "$0")"
d=MyVault.app/Contents
mkdir -p build "$d"/{MacOS,Resources}
swiftc -O -module-cache-path "$PWD/build/cache" Sources/*.swift -o "$d/MacOS/MyVault"
cp Sources/office.py Sources/csvbook.py "$d/Resources/"
cp -R Vendor "$d/Resources/"
cp Info.plist "$d/"
if test -f MyVault.icns; then cp MyVault.icns "$d/Resources/"; fi
swiftc -O -module-cache-path "$PWD/build/cache" Sources/Core.swift Sources/Envelope.swift Sources/Stream.swift Sources/Recovery.swift Tools/main.swift -o mv-recover
cp mv-recover "$d/MacOS/mv-recover"
codesign --force --sign - --timestamp=none MyVault.app
