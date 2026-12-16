#!/bin/bash --noprofile
# Studio.swift のテスト（App は tools/studio_stub.swift の代役）。引数: [出力dir] [シート]
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/studio_out
cp tools/test_studio.swift build/main.swift
swiftc -target arm64-apple-macos13.0 Sources/Studio.swift Sources/GuardSettings.swift Sources/AssistCards.swift Sources/FxCards.swift Sources/StudioBond.swift Sources/StudioTouch.swift Sources/Bond.swift Sources/AI*.swift tools/studio_stub.swift build/main.swift -o build/test_studio
rm build/main.swift
build/test_studio "${1:-build/studio_out}" "${2:-work/sheet.webp}"
