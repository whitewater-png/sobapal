#!/bin/bash --noprofile
# ChatInput.swift（チャット入力欄）のテスト。引数: [出力dir]
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
cp tools/test_chat_input.swift build/main.swift
swiftc -target arm64-apple-macos13.0 Sources/Lines.swift Sources/ChatInput.swift build/main.swift -o build/test_chat_input
rm build/main.swift
build/test_chat_input "${1:-build/chat_out}"
