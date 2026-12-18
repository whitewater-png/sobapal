#!/bin/bash --noprofile
# docs/CHANGES_30.md の確認：表の「既定」が設定画面の値（Studio.swift の specs）と同じ・30 案が 1 つずつ・切り替える場所の名前が実在する。
# 文書の表を手で写さずに、StudioPrefs（PURE 部分）を一緒にビルドして突き合わせる
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/changesdoc
{ echo "import Foundation; import CoreGraphics"
  awk '/PURE-BEGIN/{p=1;next}/PURE-END/{p=0}p' Sources/Studio.swift
  cat tools/test_changes_doc.swift; } > build/changesdoc/main.swift
swiftc -O Sources/Lines.swift build/changesdoc/main.swift -o build/changesdoc/test_changes_doc 2>&1 | head -40
build/changesdoc/test_changes_doc docs/CHANGES_30.md Sources docs/CLOCK_ACTION.md
