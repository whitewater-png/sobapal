#!/bin/bash --noprofile
# build/deskpet.app を作る。  ./build.sh [シート.webp]      （省略時は work/sheet.webp）
#                              ./build.sh install [シート]   ~/Applications/deskpet.app に入れて起動する
set -euo pipefail
cd "$(dirname "$0")"
INSTALL=0; [ "${1:-}" = install ] && { INSTALL=1; shift; }
SHEET="${1:-work/sheet.webp}"
APP=build/deskpet.app

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O Sources/*.swift -o "$APP/Contents/MacOS/deskpet"
cp Resources/Info.plist "$APP/Contents/"
cp assets/lines.json "$APP/Contents/Resources/"
if [ -f "$SHEET" ]; then cp "$SHEET" "$APP/Contents/Resources/sheet.webp"
else echo "注意: キャラの絵 $SHEET がありません（起動すると、絵が無いと表示されます）"; fi
plutil -lint "$APP/Contents/Info.plist" >/dev/null
codesign --force --sign - "$APP"           # 自分の Mac で使うための簡易署名（配布用ではない）
echo "OK $APP"

if [ $INSTALL = 1 ]; then
  pkill -x deskpet 2>/dev/null && sleep 1 || true
  DEST="$HOME/Applications/deskpet.app"
  mkdir -p "$HOME/Applications"
  rm -rf "$DEST.new"; ditto "$APP" "$DEST.new"
  rm -rf "$DEST"; mv "$DEST.new" "$DEST"     # 入れ替えるのは自分の deskpet.app だけ
  open "$DEST"
  echo "OK $DEST を起動しました"
fi
