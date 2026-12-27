#!/bin/bash --noprofile
# Updater.swift（自動アップデート確認・SHA-256 検証・バンドル検証・安全な差し替え）のテスト
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/updater_test
cp tools/test_updater.swift build/updater_test/main.swift
swiftc -O -target arm64-apple-macos13.0 Sources/Updater.swift tools/studio_stub.swift build/updater_test/main.swift -o build/updater_test/test_updater
build/updater_test/test_updater
