#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p build
swiftc -suppress-warnings -module-cache-path "$PWD/build/cache" Sources/{Core,Envelope,Stream,Media}.swift Tests/Stream/main.swift -o build/streamtest
d=$(mktemp -d /private/tmp/MVFormats.XXXXXXXX)
echo "$d"
cp build/fixtures/* "$d/"
build/streamtest "$d"
