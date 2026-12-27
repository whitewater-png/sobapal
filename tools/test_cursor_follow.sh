#!/bin/bash --noprofile
# カーソルについていく（CursorFollow.swift）の純粋部分の試験
set -euo pipefail
cd "$(dirname "$0")/.."
SRC="${1:-Sources}"
mkdir -p build/cursorfollowtest
{ echo "import Foundation; import CoreGraphics"
  awk '/PURE-BEGIN/{p=1;next}/PURE-END/{p=0}p' "$SRC/CursorFollow.swift"
  grep -v '^import ' tools/test_cursor_follow.swift; } > build/cursorfollowtest/main.swift
swiftc -O build/cursorfollowtest/main.swift -o build/cursorfollowtest/test_cursor_follow 2>&1 | head -30
build/cursorfollowtest/test_cursor_follow
