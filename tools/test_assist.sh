#!/bin/bash --noprofile
# assist 担当（案 14 休憩・15 吹き出しボタン・17 よく使うもの・18 呼ぶと来る・20 朝のひとこと）の純粋部分のテスト
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/assist
{ echo "import Foundation"; echo "import CryptoKit"
  for f in BreakCare Summon Launcher BubbleActions Morning Weather; do
    [ -f Sources/$f.swift ] && awk '/PURE-BEGIN/{p=1;next}/PURE-END/{p=0}p' Sources/$f.swift
  done
  awk '/PURE-BEGIN/{p=1;next}/PURE-END/{p=0}p' Sources/Memo.swift
  sed -n '/^struct Memo: Codable/,/^}/p' Sources/Memo.swift
  cat tools/test_assist.swift; } > build/assist/main.swift
swiftc -O Sources/Lines.swift build/assist/main.swift -o build/assist/test_assist 2>&1 | head -40
build/assist/test_assist
