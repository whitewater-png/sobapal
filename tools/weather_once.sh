#!/bin/bash --noprofile
# 手で 1 回だけ本物に「東京」を問い合わせる。ネットへ送るのは地名「東京」だけ
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/assist/weather
cp tools/weather_once.swift build/assist/weather/main.swift
swiftc -O Sources/Lines.swift Sources/Weather.swift build/assist/weather/main.swift -o build/assist/weather/weather_once
build/assist/weather/weather_once
