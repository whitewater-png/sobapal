#!/bin/bash --noprofile
# Lines.swift のテスト
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
cp tools/test_lines.swift build/main.swift
swiftc -O Sources/Lines.swift build/main.swift -o build/test_lines
rm build/main.swift
build/test_lines assets/lines.json
