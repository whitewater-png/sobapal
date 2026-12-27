#!/bin/bash --noprofile
# Studio.swift のテスト（App は tools/studio_stub.swift の代役）。引数: [出力dir] [シート]
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/studio_out
cp tools/test_studio.swift build/main.swift
swiftc -target arm64-apple-macos13.0 Sources/Studio.swift Sources/StudioClock.swift Sources/StudioUpdate.swift Sources/StudioMeltype.swift Sources/Updater.swift Sources/ClockLogic.swift Sources/Launcher.swift Sources/Lines.swift Sources/Paths.swift Sources/GuardSettings.swift Sources/AssistCards.swift Sources/FxCards.swift Sources/StudioBond.swift Sources/StudioTouch.swift Sources/Bond.swift Sources/AI*.swift tools/studio_stub.swift build/main.swift -o build/test_studio
rm build/main.swift
# 設定のページを全部描くので、クロックアクションの一覧（clock.json）も読む。実行する人の本物のデータを読まないよう、一時フォルダを指す
DESKPET_SUPPORT_DIR="$(mktemp -d "${TMPDIR:-/tmp}/studio-support.XXXXXX")" build/test_studio "${1:-build/studio_out}" "${2:-work/sheet.webp}"
