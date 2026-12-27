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
swiftc -O -target arm64-apple-macos13.0 Sources/*.swift -o "$APP/Contents/MacOS/deskpet"
cp Resources/Info.plist "$APP/Contents/"
if [ -f Resources/AppIcon.icns ]; then cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"; fi
cp assets/lines.json "$APP/Contents/Resources/"
if [ -f "$SHEET" ]; then cp "$SHEET" "$APP/Contents/Resources/sheet.webp"
else echo "注意: キャラの絵 $SHEET がありません（起動すると、絵が無いと表示されます）"; fi
# 表情の絵（案 30）：キャラの絵のとなりに <名前>.faces.webp（または .png）があれば、.app の中の sheet.faces.* として同梱する
for ext in webp png; do
  FACES="${SHEET%.*}.faces.$ext"
  if [ -f "$FACES" ]; then cp "$FACES" "$APP/Contents/Resources/sheet.faces.$ext"; echo "表情の絵を同梱: $FACES"; break; fi
done
plutil -lint "$APP/Contents/Info.plist" >/dev/null
codesign --force --sign - "$APP"           # 自分の Mac で使うための簡易署名（配布用ではない）
echo "OK $APP"

if [ $INSTALL = 1 ]; then
  # 止めるのはアプリ本体だけ（--run・--watch-* の見張りも同じ名前なので巻き込まない）
  BODY='deskpet\.app/Contents/MacOS/deskpet$'
  pkill -f "$BODY" 2>/dev/null || true
  for _ in $(seq 50); do pgrep -f "$BODY" >/dev/null || break; sleep 0.2; done   # 古い方が終わるまで待つ（最大 10 秒）
  if pgrep -f "$BODY" >/dev/null; then echo "NG 古い deskpet が終了しません。メニューから終了してから、もう一度実行してください"; exit 1; fi
  DEST="$HOME/Applications/deskpet.app"
  mkdir -p "$HOME/Applications"
  rm -rf "$DEST.new"; ditto "$APP" "$DEST.new"
  # 入れ替えるのは自分の deskpet.app だけ。途中で失敗しても、古い方を残す順番にする
  rm -rf "$DEST.old"
  [ -e "$DEST" ] && mv "$DEST" "$DEST.old"
  mv "$DEST.new" "$DEST"
  rm -rf "$DEST.old"
  open "$DEST"
  echo "OK $DEST を起動しました"
fi
