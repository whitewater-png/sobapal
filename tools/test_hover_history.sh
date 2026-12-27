#!/bin/bash --noprofile
# Sec I（ホバー作業進捗・AI 全文履歴・ドロッププリセット）の純粋部分のテスト
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/hoverhistory
{ echo "import Foundation; import CoreGraphics"
  for f in Stats KeyCount Hover AIHistory Drop; do
    awk '/PURE-BEGIN/{p=1;next}/PURE-END/{p=0}p' "Sources/$f.swift"
  done
  grep -v '^import ' tools/test_hover_history.swift; } > build/hoverhistory/main.swift
swiftc -O Sources/Lines.swift build/hoverhistory/main.swift -o build/hoverhistory/test_hover_history 2>&1 | head -40
build/hoverhistory/test_hover_history
