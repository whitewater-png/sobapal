#!/bin/bash --noprofile
# bond レーン（案 11 Hermes のフック・案 13 打鍵・案 28 なかよし度）の純粋部分の試験
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/bd
{ echo "import Foundation"
  for f in Stats KeyCount Bond HermesHook; do awk '/PURE-BEGIN/{p=1;next}/PURE-END/{p=0}p' Sources/$f.swift; done
  cat tools/test_bond.swift; } > build/bd/main.swift
swiftc -O build/bd/main.swift -o build/test_bond 2>&1 | head -40
build/test_bond
