#!/bin/bash
set -eu
cd "$(dirname "$0")"
umask 077
d=$(mktemp -d /private/tmp/MVOffice.XXXXXXXX)
mkdir -p build
/usr/bin/python3 -I -B Tests/Office/check.py "$d"
swiftc -module-cache-path "$PWD/build/cache" Sources/{Core,Envelope,Stream,Session,Media,External,Recovery}.swift Tests/Office/main.swift -o build/officetest
build/officetest "$d"
