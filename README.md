# deskpet

**30 の変更点** → [新しいところのまとめ（何が起きるか・設定のどこで切れるか・既定。ネット・コマンド・機器を読むものの一覧つき）](docs/CHANGES_30.md)。

**1.1.0** → [AIの設定・キー登録・利用料金・送信範囲](docs/DESKPET_1_1.md)。AI関連はこの説明が優先です。

**1.0.0** → [新しい設定と使い方・検証方法](docs/DESKPET_1.md)。以下の旧版の説明よりこちらが優先です。

デスクトップにキャラを置く macOS アプリ（Swift + SpriteKit）。macOS 13 以降。

## 使い方
- ビルド: `./build.sh` → `build/deskpet.app`（キャラの絵は `work/sheet.webp` を中に入れる）
- 入れて起動: `./build.sh install` → `~/Applications/deskpet.app`
- 開発中に絵だけ差し替えて試す: `build/deskpet.app/Contents/MacOS/deskpet <sheet.webp>`

## できること
- クリックで手を振る、ドラッグで移動（放すと跳ねる）、ときどき左右に歩く
- 吹き出しで話す（起動時のあいさつ・クリック・移動・8〜15 分おきのひとこと）。台詞は `assets/lines.json`
- メニュー（右クリック／メニューバーの足あと）: 手を振って・何か話して・話しかける…・ポモドーロ・メモ・各機能のオン/オフ・会話の設定・ログイン時に起動・終了
- 前回の位置を覚えている

### 動きをなめらかに（0.4.0）
- 移動（散歩・跳ぶ・落ちる・窓への追従）は描画のたびに進める。動いている間だけ 60fps、止まっているときは 30fps。画面ロック中など描画が止まる間は 0.1 秒の予備タイマーで進める
- 散歩は歩き出しと止まりをゆるやかに（台形の速さ）。歩きのコマ送りも速さに合わせる（足が滑って見えない）
- 足もとの影（跳ぶと小さく薄くなる）、ふだんの呼吸（縦に 0.7%）、コマの長さのゆらぎ、動きの切り替えで前の絵を 0.09 秒重ねる
- 吹き出しはしっぽの所から弾んで出て、文字は 1 文字ずつ（長くても 1.2 秒で出し切る）
- なめらか表示（画面全体で描く・実験）: 窓を画面全体の透明な窓にして、中でキャラだけを動かす。窓を動かさないぶん滑らかだが GPU を少し多く使う。影も切れずに出る（ふだんの表示では、跳ぶと影は窓の外に出て見えない）
- コマ補間: 16 列のシート（元のコマのあいだに 1 枚ずつ）も読める。作り方は下の「キャラの絵」

### 追加機能（0.4.0）
| 機能 | 中身 | 既定 |
|---|---|---|
| 邪魔しないモード | 画面共有（Zoom の共有中に出る CptHost で判定）・キャラのいる画面で全画面のアプリ・集中モード（`~/Library/DoNotDisturb/DB/Assertions.json` が読めるとき）の間は黙る。知らせは預かって、終わってからまとめて出す | オン |
| 離席したら眠る | 5 分さわらないと眠る（作業中は眠らない）。戻ると起き、10 分以上の離席なら「おかえりなさい」。画面ロック・スリープでも眠る | オン |
| ファイルをキャラに落とす | メニューが出る：できあがるまで見張る／設定した動作／Finder で表示／動作を設定…。動作は `~/Library/Application Support/deskpet/actions.json`（`[{"name","ext","command"}]`、ファイルは `$1` で渡す。無ければ見本を作る・既にあれば上書きしない） | ― |
| 重い処理を自動で見張る | ffmpeg・HandBrakeCLI・x264/x265・mlx_whisper・Adobe Media Encoder などが重く動き出したら作業中になり、終わると知らせる（自分のユーザーのプロセスだけ・`--run` の子は除く）。名前は defaults `autoWatchNames` で足せる | オフ |
| 今日の記録 | ポモドーロ・作業時間（Claude Code・見張り）・完了数。メニューに 1 行、18 時過ぎに 1 回まとめて話す | ― |
| 次の予定を知らせる | カレンダーの予定の 5 分前に知らせる（終日・辞退・キャンセルは除く）。オンにしたときだけカレンダーの許可を求める | オフ |
| キャラを選ぶ | `~/Library/Application Support/deskpet/characters/` の webp・png から選ぶ。「いつもの」は .app の中の絵 | ― |

### クロックアクション
| 機能 | 中身 | 既定 |
|---|---|---|
| クロックアクション | キャラの上で右ボタンを押したまま、上・右上・右・右下・下・左下・左・左上のどれかへ動かして離すと、決めた操作（アプリ・フォルダ・ページを開く、コマンド、コピー・貼り付けなどのキー操作）が実行される。ダイヤルの表示と、ダイヤル式の設定画面つき。キー操作だけ、アクセシビリティの許可を求める（macOS 側の許可なので、設定のリセットでは変わらない）。詳しくは `docs/CLOCK_ACTION.md` | オフ<!--spec:clockOn=false--> |

### 入力欄のそばへ行く
| 機能 | 中身 | 既定 |
|---|---|---|
| 入力欄のそばへ行く | 文字を打ち始めると、キャラが入力欄の横へ跳び、30 秒打たなければ元の場所へ戻る。クロックアクションの「キー操作」で許可してあるときだけ、同じ許可で入力欄の位置と種類を読む（欄の中の文字は読まない。この機能では許可を求めない。`docs/TYPE_FOLLOW.md`） | オフ |

### 追加機能（0.3.0）
| 機能 | 中身 | 既定 |
|---|---|---|
| マウスを目で追う | 近くのマウスの方へ体を少しかたむける。11 行シートなら視線の絵（0=真上から時計回りに 16 方向）に差し替える。遠くから近づくと小さく弾む | オン |
| Claude Code・見張りの知らせ | 作業中は work、確認待ちは waiting、終わると跳ねて「終わりました」、失敗で failed。下の「合図の送り方」 | オン |
| ポモドーロ | 作業 25 分・休憩 5 分。作業中は work の動き、メニューバーに残り時間 | 止まっている |
| Mac の調子を見る | メモリの逼迫（kern.memorystatus_vm_pressure_level）・CPU が高い・電池 20%／10% を知らせる（同じ種類は 30 分に 1 回）。メニューに今の値 | オン |
| 窓の上に乗る | 窓の上辺の近くで放すと乗る。ときどき自分で飛び乗る／飛び降りる。窓が動けばついていき、閉じたり隠れたりすると落ちる（権限は不要） | オフ |
| メモを預ける… | 文と時刻を預けると、その時刻に手を振って知らせる。アプリが止まっていた間の分は起動後に「さっきのメモです」 | ― |
| メモをキープする… | 時刻なしのテキストメモを最大 7 個まで置いておく（1 個 500 字・装飾なし・複数行可）。メニューの「キープ中のメモ」から見る・コピー・編集・消す。いっぱいのときは追加できず、古いものを自動では消さない。通知はしない。保存は平文なのでパスワードは入れない | ― |
| 話しかける… | OpenAI 互換の API（LM Studio・Splash など）に話しかけ、返事を吹き出しに出す。「会話の設定…」で場所（既定 `http://127.0.0.1:1234/v1`）とモデル名（空なら最初のモデル） | ― |

優先順: 考え中（会話） ＞ 確認待ち ＞ 作業中（Claude Code・見張り・ポモドーロ） ＞ ふだん。作業中は散歩しない。

### 合図の送り方（アプリは起動しない。この Mac の同じユーザーの中だけに届く）
```
DP=~/Applications/deskpet.app/Contents/MacOS/deskpet
$DP --signal done "書き出しが終わりました"      # work / waiting / done / failed / idle / say
$DP --run -- ffmpeg -i in.mov out.mp4          # 終わったら跳ねて知らせる（終了コードで成功・失敗）
$DP --watch-pid 12345 書き出し                 # そのプロセスが終わったら知らせる
$DP --watch-file ~/Movies/out.mp4              # ファイルができて大きさが落ち着いたら知らせる
$DP --help-signal
```

### Claude Code のフック（~/.claude/settings.json の "hooks" に足す）
`--hook` は stdin の JSON を読んで合図を送るだけ。何も出力せず、必ず 0 で終わる（Claude Code を止めない）。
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
対応: UserPromptSubmit・PreToolUse・PostToolUse → 作業中、Notification → 確認待ち（入力待ちの通知は無視）、Stop → 完了、SessionEnd → 解除、名前に Fail/Error を含むイベント → 失敗。30 分合図が無いセッションは自動で解除。

### 確認用
- `DESKPET_POMO_SEC=10` ポモドーロを作業 10 秒・休憩 2 秒にする
- `DESKPET_TEST_MENU=1` で起動すると、分散通知 `jp.ryo.deskpet.test`（userInfo `item`）でメニュー項目を名前の頭で押せる（`chat:文`・`drop:パス`・`perch-jump`・`perch-dump`・`stroll`・`state` も）。ふだんの起動では何もしない
- `DESKPET_AWAY_SEC=10` 離席の判定を 10 秒にする、`DESKPET_STATS_SUMMARY_SEC=5` 起動 5 秒後に今日のまとめを話す

## キャラの絵
- シート: 横 8 コマ × 縦 9 行（視線つきは 11 行）、1 コマ 192×208 またはその 2 倍。ChatGPT Pets と同じ並び
- コマ補間（16 列）: `python3 tools/interpolate_sheet.py IN.webp OUT.webp --hold right,left [--preview P.png]`（ffmpeg の動き補間。崩れたコマは自動で単純な重ね合わせに落とす。歩きは崩れやすいので `--hold` で補間しない。テスト `tools/test_interpolate_sheet.py`）。できた絵は characters/ に置いて「キャラを選ぶ」から使う
- AI で作る手順: `docs/CHARACTER_PROMPTS.md`、組み立て: `tools/make_sheet.py`（テスト `tools/test_make_sheet.py`）
- 絵（`work/`）と `build/` は git に入れない

## 台詞（lines.json）
キー: `hello_morning/day/evening/night`（起動時）、`click`、`drag`、`idle`、`morning/day/evening/night`（ときどき）、
`cc_waiting/done/failed`（知らせ）、`pomo_start/break/back/stop`、`mac_mem/cpu/batt_low/batt_crit`、`memo_ok`、`chat_error`、
`welcome_back`（離席から戻った）、`stats_summary_tail`（今日のまとめの締め）、`character_changed`（キャラを選んだ）。
文字列だけを読み、制御文字は除き、80 文字・1 キー 200 件・ファイル 256KB までに制限する。
