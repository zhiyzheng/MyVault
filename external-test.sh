#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p build
swiftc -module-cache-path "$PWD/build/cache" Sources/{Core,Envelope,Stream,Media,External}.swift Tests/External/main.swift -o build/externaltest
build/externaltest "$(mktemp -d /private/tmp/MyVaultExt.XXXXXXXX)"
