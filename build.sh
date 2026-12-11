#!/bin/bash --noprofile
# ビルドして ./build/deskpet を作る
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p build
swiftc -O Sources/main.swift -o build/deskpet
echo "OK build/deskpet"
