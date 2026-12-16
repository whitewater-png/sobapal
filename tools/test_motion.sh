#!/bin/bash --noprofile
# Motion.swift の PURE 部分のテスト
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/motiontest
{ echo "import Foundation; import CoreGraphics"; sed -n '/PURE-BEGIN/,/PURE-END/p' Sources/Motion.swift; cat tools/test_motion.swift | grep -v '^import Foundation'; } > build/motiontest/main.swift
swiftc -O build/motiontest/main.swift -o build/motiontest/test_motion
build/motiontest/test_motion
