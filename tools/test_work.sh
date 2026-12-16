#!/bin/bash --noprofile
# Memo / Pomodoro / Inbox の純粋部分のテスト
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/wk
{ echo "import Foundation"
  for f in Memo Pomodoro Inbox; do awk '/PURE-BEGIN/{p=1;next}/PURE-END/{p=0}p' Sources/$f.swift; done
  sed -n '/^struct Memo: Codable/,/^}/p' Sources/Memo.swift
  sed -n '/^struct InboxItem/,/^}/p' Sources/Inbox.swift
  cat tools/test_work.swift; } > build/wk/main.swift
# 純粋部分は Lines.clean に依存。main.swift 形式にするためトップレベルは末尾に集約
swiftc -O Sources/Lines.swift build/wk/main.swift -o build/test_work 2>&1 | head -30
build/test_work
