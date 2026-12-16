#!/bin/bash --noprofile
# companion 担当（Companion/Characters/Chat/Lines の純粋部分）のテスト
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/comp
ext() { awk '/PURE-BEGIN/{f=1;next}/PURE-END/{f=0}f' "$1"; }
{ echo "import AppKit"; cat Sources/Lines.swift; ext Sources/Characters.swift; ext Sources/Chat.swift; ext Sources/Companion.swift; cat tools/test_companion.swift; } > build/comp/main.swift
swiftc -O build/comp/main.swift -o build/comp/test_companion
build/comp/test_companion
