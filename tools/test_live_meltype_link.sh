#!/bin/bash --noprofile
# Meltype と一緒に動く（MeltypeLink.swift）の画面での確認。別のアプリ ID の確認用アプリで、アプリの関数を直接動かす（tools/test_live_type_follow.sh と同じ作り）。
# 本物の設定・データ・合図には触れない（DESKPET_SUPPORT_DIR / DESKPET_CACHE_DIR / DESKPET_SIGNAL_NAME を別にする）。
# 本物の「動いているアプリの一覧」は読まない（probeBundleIDs を差し替える。手順 10 だけ本物を 1 回読む）。確かめる中身は tools/live_meltype_link_body.swift
set -euo pipefail
cd "$(dirname "$0")/.."
T=$(mktemp -d "${TMPDIR%/}/deskpet-check.XXXXXXXX")
B="$T/Probe.app/Contents"; mkdir -p "$B/MacOS" "$B/Resources"
cp Resources/Info.plist "$B/Info.plist"
plutil -replace CFBundleIdentifier -string "jp.ryo.deskpet.probe.$(uuidgen)" "$B/Info.plist"
cp work/sheet.webp assets/lines.json "$B/Resources/"
python3 -I tools/live_inject.py Sources/main.swift tools/live_meltype_link_body.swift "$T/main.swift" "OK live meltype link"
files=(); for f in Sources/*.swift; do [[ "$f" == Sources/main.swift ]] || files+=("$f"); done
swiftc -target arm64-apple-macos13.0 "${files[@]}" "$T/main.swift" -o "$B/MacOS/deskpet"
mkdir -p "$T/support" "$T/cache"
export DESKPET_SUPPORT_DIR="$T/support" DESKPET_CACHE_DIR="$T/cache" DESKPET_SIGNAL_NAME="jp.ryo.deskpet.probe.$(uuidgen)"
codesign --force --sign - "$T/Probe.app"
"$B/MacOS/deskpet"
