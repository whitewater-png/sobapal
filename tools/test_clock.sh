#!/bin/bash --noprofile
# クロックアクション（右ボタンを押したまま 8 方向）の純粋部分のテスト：方向・ジェスチャの流れ・キーの書き方と制限・一覧の読み書き
# 「よく使うもの」の検証（Launcher.swift の PURE 部分）を使うので、一緒にビルドする
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/clock
{ echo "import Foundation"; echo "import CryptoKit"; echo "import CoreGraphics"; echo "import Carbon"
  for f in Launcher ClockLogic; do
    awk '/PURE-BEGIN/{p=1;next}/PURE-END/{p=0}p' Sources/$f.swift
  done
  cat tools/test_clock.swift; } > build/clock/main.swift
swiftc -O Sources/Lines.swift build/clock/main.swift -o build/clock/test_clock 2>&1 | head -40
build/clock/test_clock
