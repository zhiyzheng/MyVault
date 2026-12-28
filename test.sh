#!/bin/bash
set -eu
cd "$(dirname "$0")"
umask 077
t=$(mktemp -d /private/tmp/MyVaultTest.XXXXXXXX)
echo "$t"
mkdir -p build
cp Tests/Fixtures/* "$t/"
swiftc -module-cache-path "$PWD/build/cache" Sources/Core.swift Sources/Envelope.swift Sources/Stream.swift Sources/Session.swift Tests/main.swift -o build/tests
build/tests "$t" "$PWD/build/.myvault.noindex/Resources/office.py"
swiftc -module-cache-path "$PWD/build/cache" Sources/Core.swift Sources/Envelope.swift Sources/Stream.swift Sources/Session.swift Tests/Native/main.swift -o build/native
build/native "$t" "$PWD/build/.myvault.noindex/Resources/office.py"
