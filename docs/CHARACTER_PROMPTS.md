# キャラの絵を ChatGPT で作る手順

ChatGPT アプリで絵を作り、`tools/make_sheet.py` でアニメシートにまとめます。
**作る絵は 9 枚**です（元の絵 1 枚 + 動き 8 本。左向きの走りは右向きを反転して作るので不要）。

## 0. 準備

- 保存先は `~/Documents/GitHub/deskpet/work/art/`（git には入りません）
- 1 本ごとに **新しいチャット**で作ると、前の絵に引っぱられにくくなります
- 2 本目以降は、毎回 **元の絵（base.png）を添付**します。添付し忘れると別のキャラになります

## 1. 元の絵（base.png）

次の文の `{CHARACTER}` を、選んだ案の英文に置き換えて送ります。

```
Draw one character, full body, facing the viewer, standing still, in the center of the image.
Background: one perfectly flat solid color {BG}, nothing else.
Style: cute chunky mascot, big head, small body, thick clean outlines, flat colors with light soft shading.
It must stay readable when shown only 150 pixels tall.
Do not use the background color anywhere on the character. No shadow on the ground, no glow, no text, no scenery.
Character: {CHARACTER}
```

できた絵をリョウさんが見て、顔・色・服が気に入ったら `work/art/base.png` に保存します。
気に入らなければ「目をもう少し大きく」などと頼み、OK が出るまで直します。**ここで決めた顔が全部の動きに使われます。**

## 2. 動きの絵（8 本）

`base.png` を添付して、次の文の `{N}` と `{ACTION}` を表の値に置き換えて送ります。

```
The attached image shows the character. Draw exactly {N} full-body poses of this same character,
side by side in one horizontal row, left to right, with even spacing.
Background: one perfectly flat solid color {BG}, nothing else.
Leave clear empty background between the poses. No pose may touch another pose or the edge of the image.
Keep the face, colors, outfit, proportions and size exactly the same as the attached image in every pose.
All feet stand on the same ground line (except when jumping).
Only the pose changes: no shadows, motion lines, effects, text, symbols, new items or frames.
The poses loop, so the last pose must lead smoothly back into the first.
Open eyes look exactly like the attached image. Closed eyes are simple curved lines.
Action: {ACTION}
```

| 保存する名前 | {N} | {ACTION} |
|---|---|---|
| `idle.png` | 6 | standing calmly and breathing gently; blinks once with eyes closed only in pose 4; very small movement |
| `right.png` | 8 | walking to the right in a clean side view facing right, two full steps, legs clearly alternating |
| `waving.png` | 4 | facing the viewer and waving one hand happily, hand moving side to side |
| `jumping.png` | 5 | a happy little jump: crouch, take off, top of the jump, coming down, land |
| `failed.png` | 8 | feeling a bit down: shoulders drop, head lowers, a small sigh, then slowly recovers |
| `waiting.png` | 6 | looking toward the viewer, reaching one hand out a little as if waiting for something, gentle sway |
| `work.png` | 6 | concentrating, typing in the air with both hands as if on a small keyboard, small head nods |
| `review.png` | 6 | thinking carefully, one hand on chin, eyes looking slightly up and to the side, small tilt of the head |

## 3. よくある失敗と直し方

| 起きたこと | 直し方 |
|---|---|
| コマ数が違う | 「exactly {N} poses」を強めて、もう一度頼む。数え直してから保存する |
| ポーズどうしがくっついている | 「more space between the poses」と足す |
| 別のキャラに見えるコマがある | その本だけ、新しいチャットで base.png を添付し直して作り直す |
| 背景が一色でない（グラデーション・床の影） | 「background must be one flat color, no floor, no shadow」と足す |
| 右を向いていない（right.png） | 「facing right, side view, we see only one eye」と足す |

組み立て（`make_sheet.py build`）で `NG` が出たら、書かれた本だけ作り直せば大丈夫です。

## 4. 組み立て（ヘンリエッタ側で実行）

```bash
.venv/bin/python tools/make_sheet.py build work/art --out work/sheet.webp
.venv/bin/python tools/make_sheet.py preview work/sheet.webp work/preview
./build/deskpet work/sheet.webp
```

## 背景の色 {BG}

- キャラにピンクや紫が無いなら `pure magenta #FF00FF`
- キャラにピンクや紫があるなら `pure green #00FF00`（このときキャラに緑を使わない）
