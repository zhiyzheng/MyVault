#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p build
swiftc -O -module-cache-path "$PWD/build/cache" Sources/{Core,Envelope,Stream,Batch}.swift Tests/Batch/main.swift -o build/batchtest
d=$(mktemp -d /private/tmp/MVBatch.XXXXXXXX)
echo "$d"
/usr/bin/time -l build/batchtest "$d"
