#!/bin/bash --noprofile
# AISettings.swift のテスト。引数: [出力dir]
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
cp tools/test_ai_settings.swift build/main.swift
swiftc -target arm64-apple-macos13.0 Sources/AIProfiles.swift Sources/Studio.swift Sources/StudioClock.swift Sources/StudioUpdate.swift Sources/StudioMeltype.swift Sources/Updater.swift Sources/ClockLogic.swift Sources/Launcher.swift Sources/Lines.swift Sources/Paths.swift Sources/GuardSettings.swift Sources/AssistCards.swift Sources/FxCards.swift Sources/StudioBond.swift Sources/StudioTouch.swift Sources/Bond.swift Sources/AISettings.swift tools/studio_stub.swift tools/ai_hub_stub.swift build/main.swift -o build/test_ai
rm build/main.swift
# 設定のページを描くので、クロックアクションの一覧（clock.json）も読みうる。本物のデータを読まないよう、一時フォルダを指す
DESKPET_SUPPORT_DIR="$(mktemp -d "${TMPDIR:-/tmp}/ai-support.XXXXXX")" build/test_ai "${1:-build/ai_out}"
