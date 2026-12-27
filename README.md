# Sobapal（そばパル）for Mac

> **あなたの Mac の、すぐそばに。**
> 入力欄のすぐ横へぴょんと来て、2 本指ひと振りで作業を手伝う、軽くて可愛い macOS デスクトップ相棒アプリ（旧開発名：deskpet）。



https://github.com/user-attachments/assets/01d0f658-438b-4bbb-bd37-fef5017dd9b4


![Swift + SpriteKit](https://img.shields.io/badge/Swift-SpriteKit-1988E0?style=flat-square)
![License: MIT](https://img.shields.io/badge/License-MIT-4A6576?style=flat-square)
![Version 1.3.0](https://img.shields.io/badge/Release-v1.3.0-0E7C68?style=flat-square)

🎬 **45 秒 紹介動画** :VOICEVOX:春日部つむぎ ナレーション・BGM つき）

---

## ✨ Sobapal とは？

**Sobapal（そばパル）** は、Mac のデスクトップに住んで、毎日の作業をすぐそばで見守り・手伝ってくれるちいさなキャラクターアプリです。

ふだんは画面のはしやウィンドウの上でのんびり歩き、なでると照れたり、離席するとうとうと眠ったり。
でも、いざ作業を始めると **驚くほど頼れる相棒** に変わります。

* **⌨️ 入力欄のすぐ横へぴょんと移動（Type Follow）** — 文字を打ち始めると入力欄の横へ跳んで寄り添い、30 秒打たなければ元の場所へ戻ります。
* **🫧 入力モード（あ / A / Meltype）を頭上でそっとお知らせ** — 入力ソースを切り替えた瞬間だけ、キャラの頭上に小さなピル型バッジをふわっと表示（イベント駆動・権限不要）。
* **🕒 2 本指スライドで 8 方向「クロックアクション」** — トラックパッドを 2 本指でスッと動かすだけ（押し込み不要）。前面アプリ別プロファイル（共通 / Safari / Premiere 等）を GUI で編集でき、内蔵操作も 1 振りで実行。
* **✨ 選択文の 1 振り AI 変換 → 1 クリック差し替え** — 選択中の文章を AI で校正・翻訳・丁寧語化し、吹き出し下の **「差し替え」** ボタン 1 クリックでそのまま上書き。直近 30 件の返答全文は履歴ウィンドウから確認・コピー可能。
* **🎒 キャラの「ポケット」＆ 完全オフライン OCR** — ファイルをドロップして最大 10 件を一時預かりし、別アプリへ直接ドラッグアウト可能。画像ドロップやクリップボード画像は Apple Vision でオフライン文字起こし。
* **👀 静かな作業見守り（アンビエント表示）** — Claude Code・Hermes・動画書き出し（ffmpeg / Premiere Pro 等）を複数同時見守り。頭上のマルチドット＆ポモドーロ／5 分前メモの足元リングで、周辺視野だけで進捗を把握。
* **🍃 軽くて、安心** — 止まっている間は描画を自動で休止し、窓乗り中もアダプティブ省電力監視。**画面収録・入力内容の常時監視は一切行わず**、すべて Mac の中で静かに動きます。

---

## 🫧 Meltype for Mac との相性が抜群な理由

![Sobapal × Meltype](assets/promo/meltype_synergy.png)

日本語と英語の壁を溶かす macOS 入力メソッド **[Meltype for Mac](https://github.com/yksr-melt/Meltype)** と組み合わせると、タイピング体験がぐっと楽しく、速くなります。

| 連携ポイント | 何が起きるか | 嬉しいところ |
|---|---|---|
| **Meltype と一緒に動く**（`withMeltype`） | Meltype が動いている間だけ Sobapal が現れ、使っていない間はそっと隠れます（[`docs/WITH_MELTYPE.md`](docs/WITH_MELTYPE.md)） | 入力するときだけ現れ、使わない間の負荷はほぼゼロ |
| **入力欄のそばへ跳ぶ**（`typeFollow`） | 文字を打ち始めると、入力欄のすぐ横へぴょんと移動（[`docs/TYPE_FOLLOW.md`](docs/TYPE_FOLLOW.md)） | 視線を画面の端へ動かさず、いつも手元に相棒がいる一体感 |
| **頭上の「あ / A」バッジ** | 入力切替の瞬間だけ、キャラの頭上に「あ Meltype」「A 英数」をふわっと表示 | メニューバー右上を見ずに今の入力状態を確認できる |
| **2 本指クロック × 1 振り AI 差し替え** | 入力欄の横にいるキャラを 2 本指で動かすだけで、全選択・コピー・貼り付け・AI 校正＆差し替えが完了 | 「打つ（Meltype）→ 整える・貼る（Sobapal）」が指先だけで完結 |

---

## 📦 インストール・使い方

### 要件
* **macOS 13 (Ventura) 以降** / **Apple Silicon（arm64）**
* ソースからビルドする場合は Xcode Command Line Tools（`swiftc`）

### ソースからビルドして起動
```bash
git clone https://github.com/whitewater-png/sobapal.git
cd sobapal
./build.sh install
```
* `./build.sh` で `build/deskpet.app` を生成（`work/sheet.webp` があれば同梱）
* `./build.sh install` で `~/Applications/deskpet.app` に配置して起動
* 開発中に絵だけ差し替えて試す: `build/deskpet.app/Contents/MacOS/deskpet <sheet.webp>`
* GitHub Releases の ZIP を解凍した場合は、`deskpet.app` を `~/Applications/` へ移動して起動してください（初回は右クリック →「開く」が必要な場合があります）。

> **データ引き継ぎについて**: 旧版（deskpet 1.0 / 1.1）からの設定・メモ・キープ・キャラ・AI プロファイルを引き継ぐため、内部識別子（`jp.ryo.deskpet`）および保存先（`~/Library/Application Support/deskpet/`）はそのまま維持しています。

---

## 📚 詳しいドキュメント

| ドキュメント | 内容 |
|---|---|
| [v1.3.0 リリースノート](docs/RELEASE_NOTES_1_3.md) | 自動アップデート・カーソル追従・新アイコン＆デフォルトキャラ刷新 |
| [v1.2.0 リリースノート](docs/RELEASE_NOTES_1_2.md) | v1.2.0 の新機能・最適化・アップグレード時の注意点 |
| [変更履歴（CHANGELOG）](CHANGELOG.md) | バージョンごとの変更まとめ |
| [30 の変更点まとめ](docs/CHANGES_30.md) | 何が起きるか・設定のどこで切れるか・既定値・ネット/コマンド/機器参照の一覧 |
| [AI の設定と利用範囲（1.1.0）](docs/DESKPET_1_1.md) | 対応プロバイダ・キーチェーン保存・料金概算・送信範囲 |
| [クロックアクション](docs/CLOCK_ACTION.md) | 8 方向ジェスチャ・キー操作・安全な確認フローの詳細 |
| [入力欄のそばへ行く](docs/TYPE_FOLLOW.md) | Type Follow の仕組み・プライバシー保護 |
| [Meltype と一緒に動く](docs/WITH_MELTYPE.md) | `withMeltype` 連動の詳細 |
| [自動アップデート](docs/AUTO_UPDATE.md) | GitHub Releases の自動確認・SHA-256 検証・安全差し替えの仕組み |
| [Hermes フック連携](docs/HERMES_HOOK.md) | Hermes エージェントの見守り設定手順 |
| [1.0.0 の設定と使い方](docs/DESKPET_1.md) | 基本操作・ショートカット・検証方法 |
| [セキュリティとプライバシー](SECURITY.md) | 権限ポリシー・データ保存範囲・脆弱性報告 |

---

## 🧩 機能一覧と既定値

### ふれあい・基本操作
* クリックで手を振る、ドラッグで移動（放すと跳ねる・投げられる）、ダブルクリックで AI と会話、長押しや頭なでで反応
* 吹き出しで話す（起動時あいさつ・クリック・移動・8〜15 分おきのひとこと）。台詞は `assets/lines.json`
* メニュー（右クリック／メニューバーの足あと）からすべての機能・設定へアクセス可能

### v1.2.0〜v1.3.0 の主な新機能・最適化
| 機能 | 中身 | 既定 |
|---|---|---|
| 入力モード表示（あ / A） | 入力ソース切替時、キャラの頭頂位置とサイズに合わせて「あ / A / Meltype」ピルを 1.6 秒表示（イベント駆動・権限不要） | オン |
| 2 本指スライド対応＆アプリ別プロファイル | トラックパッドの 2 本指スライド（押し込み不要）でクロックアクションを操作。設定画面から前面アプリ別の 8 方向プロファイルを GUI 編集可能 | クロックアクションに連動 |
| クロック内蔵アクション | `chat` / `keep-clipboard` / `keep-paste` / `pomodoro` / `memo` / `hide` / `ai-clipboard` / `ai-polish` / `ai-translate` / `ocr-clipboard` / `pocket` を直接割り当て可能 | ― |
| AI 吹き出しボタン＆1 クリック差し替え | AI 返答吹き出しに「コピー」「キープ」、選択文変換には「差し替え」ボタンを追加。直近 30 件の全文履歴ウィンドウ付き | オン |
| キャラの「ポケット」 | ドロップしたファイルを最大 10 件まで一時預かりし、フローティング小窓から別アプリへ直接ドラッグアウト（「全部ドラッグ」対応） | ― |
| ローカル OCR（Apple Vision） | ドロップした画像やクリップボード画像から日本語・英語を完全オフラインで文字起こししてコピー | ― |
| 頭上マルチドット＆足元リング | 複数セッション（作業中・確認待ち・完了・失敗）を頭上ドットで並列表示（クリックで該当アプリへ復帰）。ポモドーロ／5 分前メモを足元リングで表示 | オン |
| 省電力最適化 | 窓乗り（Perch）中も静止時は描画休止（IdlePause）が効くアダプティブ監視、非表示中の裏タイマー休止、`Quiet` のイベント駆動間引き | いつも働く |
| 自動アップデート | 起動時・1 日 1 回 GitHub Releases の最新版を自動確認し、SHA-256 検証つきでワンクリック差し替え＆再起動（[`docs/AUTO_UPDATE.md`](docs/AUTO_UPDATE.md)） | オン |
| カーソルについていく | マウスカーソルの右下へ少し遅れてついてきて待機（画面端では自動で回避、タイピング中は入力欄を優先。[`docs/TYPE_FOLLOW.md`](docs/TYPE_FOLLOW.md)） | オフ |

### クロックアクション
| 機能 | 中身 | 既定 |
|---|---|---|
| クロックアクション | キャラの上で右ボタンを押したまま（またはトラックパッドの 2 本指スライドで）、上・右上・右・右下・下・左下・左・左上のどれかへ動かして離すと、決めた操作（アプリ・フォルダ・ページを開く、コマンド、コピー・貼り付けなどのキー操作、内蔵操作）が実行される。ダイヤルの表示と、ダイヤル式の設定画面つき。キー操作だけ、アクセシビリティの許可を求める（macOS 側の許可なので、設定のリセットでは変わらない）。詳しくは `docs/CLOCK_ACTION.md` | オフ<!--spec:clockOn=false--> |

### 入力欄のそばへ行く
| 機能 | 中身 | 既定 |
|---|---|---|
| 入力欄のそばへ行く | 文字を打ち始めると、キャラが入力欄の横へ跳び、30 秒打たなければ元の場所へ戻る。クロックアクションの「キー操作」で許可してあるときだけ、同じ許可で入力欄の位置と種類を読む（欄の中の文字は読まない。この機能では許可を求めない。`docs/TYPE_FOLLOW.md`） | オフ |

### 既存の主な機能（0.3.0〜1.1.0）
| 機能 | 中身 | 既定 |
|---|---|---|
| 邪魔しないモード | 画面共有（Zoom の CptHost で判定）・全画面アプリ・集中モード・通話中（45 秒以上のマイク/カメラ使用）は黙り、終わってからまとめて出す | オン |
| 離席したら眠る | 5 分無操作で眠り、10 分以上の離席から戻ると「おかえりなさい」 | オン |
| ファイルをキャラに落とす | ポケットに預ける／画像 OCR／サイズ安定の見張り／`actions.json` のカスタムコマンド（WAV・MP3 抽出、LUFS 計測等の見本つき） | ― |
| 重い処理を自動で見張る | ffmpeg・HandBrakeCLI・mlx_whisper・Premiere Pro・Media Encoder 等の高負荷を自動見守り（`autoWatchNames` で追加可） | オフ |
| ポモドーロ・メモ・キープ | 作業 25 分／休憩 5 分、時刻指定メモ（5 分後・済んだボタン）、時刻なしキープ最大 7 件（クリップボード追加＆すぐ貼り付け対応） | ― |
| 窓の上に乗る（Perch） | 窓の上辺に飛び乗り・吸着追従（静止中は描画休止で省電力） | オフ |
| Mac の調子・カレンダー・天気 | メモリ逼迫・CPU・電池残量のお知らせ、次の予定 5 分前通知、朝の天気（Open-Meteo、既定オフ） | 項目別 |
| AI との会話 | OpenRouter / OpenAI / Gemini / Anthropic / DeepSeek / Groq / NVIDIA NIM / LM Studio / Ollama / カスタム対応（キーはログインキーチェーン保存） | ― |

---

## 🔔 合図の送り方・Claude Code / Hermes 連携

CLI はアプリを起動せず、同じ Mac の同じユーザー内だけに分散通知を送ります。

```bash
DP=~/Applications/deskpet.app/Contents/MacOS/deskpet
$DP --signal done "書き出しが終わりました"      # work / waiting / done / failed / idle / say
$DP --run -- ffmpeg -i in.mov out.mp4          # 終わったら跳ねて知らせる（終了コードで成功・失敗）
$DP --watch-pid 12345 書き出し                 # そのプロセスが終わったら知らせる
$DP --watch-file ~/Movies/out.mp4              # ファイルができて大きさが落ち着いたら知らせる
$DP --help-signal
```

### Claude Code のフック（`~/.claude/settings.json` の `"hooks"` に追加）
`--hook` は stdin の JSON を読んで合図を送るだけ。何も出力せず必ず 0 で終了します。
```json
{
  "hooks": {
    "UserPromptSubmit": [{ "hooks": [{ "type": "command", "command": "~/Applications/deskpet.app/Contents/MacOS/deskpet --hook" }] }],
    "PostToolUse":      [{ "hooks": [{ "type": "command", "command": "~/Applications/deskpet.app/Contents/MacOS/deskpet --hook" }] }],
    "Notification":     [{ "hooks": [{ "type": "command", "command": "~/Applications/deskpet.app/Contents/MacOS/deskpet --hook" }] }],
    "Stop":             [{ "hooks": [{ "type": "command", "command": "~/Applications/deskpet.app/Contents/MacOS/deskpet --hook" }] }],
    "SessionEnd":       [{ "hooks": [{ "type": "command", "command": "~/Applications/deskpet.app/Contents/MacOS/deskpet --hook" }] }]
  }
}
```

---

## 🎨 キャラの絵と台詞のカスタマイズ

* **キャラシート**: `~/Library/Application Support/deskpet/characters/` に WebP または PNG を置くとメニューから切り替えられます。
  * 構成: 横 8 コマ（または補間 16 コマ）× 縦 9 行（視線つきは 11 行）、1 コマ 192:208 の比率（0.5〜2 倍）
  * 16 列コマ補間: `python3 tools/interpolate_sheet.py IN.webp OUT.webp --hold right,left`
  * AI での作成ガイド: [`docs/CHARACTER_PROMPTS.md`](docs/CHARACTER_PROMPTS.md)、組み立て: `tools/make_sheet.py`
* **台詞（`assets/lines.json`）**: 制御文字を除き、80 文字・1 キー 200 件・ファイル 256 KB までに制限して安全に読み込みます。

---

## 🛠️ 開発・テスト・リリースビルド

詳しくは [`CONTRIBUTING.md`](CONTRIBUTING.md) をご覧ください。

```bash
# アプリビルド
./build.sh

# 配布用 ZIP と SHA256SUMS の作成
./tools/package_release.sh

# 主要テストスイートの一括実行
for t in test_updater test_cursor_follow test_input_mode test_pocket test_local_ocr test_session_dots test_ambient_ring test_quiet_opt test_hover_history test_perf test_motion test_clock test_clock_editor test_assist test_keep test_ai test_guard test_fx test_touch test_work test_type_follow test_meltype_link test_changes_doc; do
  bash "tools/${t}.sh" || exit 1
done
```

## 📄 ライセンス

[MIT License](LICENSE) © 2026 Melody Whitewater
