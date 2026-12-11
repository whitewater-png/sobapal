# deskpet

デスクトップにキャラを置く macOS アプリ（Swift + SpriteKit）。macOS 13 以降。

## 使い方
- ビルド: `./build.sh` → `build/deskpet.app`（キャラの絵は `work/sheet.webp` を中に入れる）
- 入れて起動: `./build.sh install` → `~/Applications/deskpet.app`
- 開発中に絵だけ差し替えて試す: `build/deskpet.app/Contents/MacOS/deskpet <sheet.webp>`

## できること
- クリックで手を振る、ドラッグで移動（放すと跳ねる）、ときどき左右に歩く
- 吹き出しで話す（起動時のあいさつ・クリック・移動・8〜15 分おきのひとこと）。台詞は `assets/lines.json`
- メニュー（右クリック／メニューバーの足あと）: 手を振って・何か話して・ときどき話しかける・ログイン時に起動・終了
- 前回の位置を覚えている

## キャラの絵
- シート: 横 8 コマ × 縦 9 行（視線つきは 11 行）、1 コマ 192×208 またはその 2 倍。ChatGPT Pets と同じ並び
- AI で作る手順: `docs/CHARACTER_PROMPTS.md`、組み立て: `tools/make_sheet.py`（テスト `tools/test_make_sheet.py`）
- 絵（`work/`）と `build/` は git に入れない

## 台詞（lines.json）
キー: `hello_morning/day/evening/night`（起動時）、`click`、`drag`、`idle`、`morning/day/evening/night`（ときどき）。
文字列だけを読み、制御文字は除き、80 文字・1 キー 200 件・ファイル 256KB までに制限する。
