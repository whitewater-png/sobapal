#!/bin/bash --noprofile
# 案 11：ビルドした実行ファイル（build/deskpet.app の中身を引数つきで呼ぶだけ。アプリとしては起動しない）に JSON を流し込む。
# 先に ./build.sh が要る。合図の通り道は試験用に分け、保存先も一時フォルダにする
set -euo pipefail
cd "$(dirname "$0")/.."
test -x build/deskpet.app/Contents/MacOS/deskpet || { echo "先に bash --noprofile ./build.sh"; exit 2; }
T="${TMPDIR%/}/deskpet-hermes-hook.$$"; mkdir -p "$T"
trap 'rm -rf "$T"' EXIT
python3 -I tools/hermes_hook_check.py "$PWD" "$T"
