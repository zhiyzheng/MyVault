#!/bin/bash
set -eu
cd "$(dirname "$0")"
umask 077
mkdir -p build
swiftc -module-cache-path "$PWD/build/cache" Sources/{Core,Envelope,Stream,Recovery,Session}.swift Tests/Recovery/main.swift -o build/recoverytest
/usr/bin/python3 -I -B Tests/Recovery/disaster.py
