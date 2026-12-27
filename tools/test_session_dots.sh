#!/bin/bash --noprofile
# SessionDotsLogic（Sec E: 頭上マルチドット）の純粋ロジックテスト
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/session_dots
ext() { awk '/PURE-BEGIN/{f=1;next}/PURE-END/{f=0}f' "$1"; }
{ echo "import AppKit"; ext Sources/SessionDots.swift; cat tools/test_session_dots.swift; } > build/session_dots/main.swift
swiftc -O -target arm64-apple-macos13.0 build/session_dots/main.swift -o build/session_dots/test_session_dots
build/session_dots/test_session_dots
