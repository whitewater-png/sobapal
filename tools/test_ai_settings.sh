#!/bin/bash --noprofile
# AISettings.swift のテスト。引数: [出力dir]
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
cp tools/test_ai_settings.swift build/main.swift
swiftc -target arm64-apple-macos13.0 Sources/AIProfiles.swift Sources/Studio.swift Sources/GuardSettings.swift Sources/AssistCards.swift Sources/FxCards.swift Sources/StudioBond.swift Sources/StudioTouch.swift Sources/Bond.swift Sources/AISettings.swift tools/studio_stub.swift tools/ai_hub_stub.swift build/main.swift -o build/test_ai
rm build/main.swift
build/test_ai "${1:-build/ai_out}"
