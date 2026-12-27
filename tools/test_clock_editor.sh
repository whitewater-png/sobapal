#!/bin/bash --noprofile
# クロックアクションの設定ページ（ClockEditor の動きと、実際の画面の描画）のテスト。App は tools/studio_stub.swift の代役。引数: [出力dir]
# 保存先は一時フォルダ（DESKPET_SUPPORT_DIR）に向けるので、本物の clock.json には触れない
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/clock_editor
cp tools/test_clock_editor.swift build/clock_editor/main.swift
swiftc -target arm64-apple-macos13.0 Sources/Studio.swift Sources/StudioClock.swift Sources/StudioUpdate.swift Sources/StudioMeltype.swift Sources/Updater.swift Sources/ClockLogic.swift Sources/Launcher.swift Sources/Lines.swift Sources/Paths.swift Sources/GuardSettings.swift Sources/AssistCards.swift Sources/FxCards.swift Sources/StudioBond.swift Sources/StudioTouch.swift Sources/Bond.swift Sources/AI*.swift tools/studio_stub.swift build/clock_editor/main.swift -o build/clock_editor/test_clock_editor
build/clock_editor/test_clock_editor "${1:-build/clock_editor/out}" "${2:-work/sheet.webp}"
