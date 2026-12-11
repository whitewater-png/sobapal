# キャラの絵を ChatGPT で作る手順

ChatGPT アプリで絵を作り、`tools/make_sheet.py` でアニメシートにまとめます。
**作る絵は 11 枚**です（元の絵 1 枚 + 動き 10 枚）。左向きの歩きは右向きを反転して作るので要りません。

## 0. 準備

- 保存先は `~/Documents/GitHub/deskpet/work/art/`（git には入りません）
- 1 枚ごとに **新しいチャット**で作ると、前の絵に引っぱられにくくなります
- 2 枚目以降は、毎回 **元の絵（base.png）を添付**します。添付し忘れると別のキャラになります
- 画像は **横長（3:2）** で頼みます（文の中に書いてあります）

### 背景の色 {BG} を先に決める

- キャラにピンク・赤紫・紫が **無い** → `pure magenta #FF00FF`
- キャラにピンク・赤紫・紫が **ある** → `pure green #00FF00`（このときキャラに緑や黄緑を使わない）

以下の文の `{BG}` を、決めた方に置き換えます。

## 1. 元の絵（base.png）

`{CHARACTER}` を、選んだ案の英文に置き換えて送ります。

```
Draw one character, full body, facing the viewer, standing still, in the center of the image.
Background: one perfectly flat solid color {BG}, nothing else.
Style: cute chunky mascot, big head, small body, thick clean outlines, flat colors with light soft shading.
It must stay readable when shown only 150 pixels tall.
Do not use the background color anywhere on the character. No shadow on the ground, no glow, no text, no scenery.
Character: {CHARACTER}
```

できた絵を見て、顔・色・服が気に入ったら `work/art/base.png` に保存します。
気に入らなければ「目をもう少し大きく」などと頼み、OK が出るまで直します。**ここで決めた顔が全部の動きに使われます。**
（base.png は手順のための元絵で、組み立てでは使いません）

## 2. 動きの絵（10 枚）

`base.png` を添付して、次の文の `{N}` と `{ACTION}` を表の値に置き換えて送ります。

```
The attached image shows the character. Make one wide landscape image (3:2).
Divide the width into {N} equal invisible slots and draw the character once in each slot, left to right,
as {N} full-body poses. The character is small enough that every pose has clear empty background around it.
Background: one perfectly flat solid color {BG}, nothing else.
No pose may touch another pose or the edge of the image.
Keep the face, colors, outfit, proportions and size exactly the same as the attached image in every pose.
All feet stand on the same ground line (except when jumping).
Only the pose changes: no shadows, motion lines, effects, text, symbols, new items or frames.
Open eyes look exactly like the attached image. Closed eyes are simple curved lines.
Action: {ACTION}
```

| 保存する名前 | {N} | {ACTION} |
|---|---|---|
| `idle.png` | 6 | standing calmly and breathing gently; blinks once with eyes closed only in pose 4; very small movement. The last pose leads smoothly back into the first |
| `right_1.png` | 4 | walking to the right in a clean side view facing right, we see only one eye; the first half of a walk cycle: right foot forward, passing, left foot forward, passing |
| `right_2.png` | 4 | walking to the right in a clean side view facing right, we see only one eye; the second half of the same walk cycle, leading back to the first pose: right foot forward, passing, left foot forward, passing |
| `waving.png` | 4 | facing the viewer and waving one hand happily, hand moving side to side |
| `jumping.png` | 5 | a happy little jump: crouch, take off, top of the jump, coming down, land |
| `failed_1.png` | 4 | feeling a bit down, part 1: shoulders drop, head lowers, eyes look down, a small sigh |
| `failed_2.png` | 4 | feeling a bit down, part 2: still down, then slowly lifts the head and recovers to a calm standing pose |
| `waiting.png` | 6 | looking toward the viewer, reaching one hand out a little as if waiting for something, gentle sway |
| `work.png` | 6 | concentrating, typing in the air with both hands as if on a small keyboard, small head nods |
| `review.png` | 6 | thinking carefully, one hand on chin, eyes looking slightly up and to the side, small tilt of the head |

8 コマの動き（歩く・落ち込む）は、1 枚に 8 体だと小さくくっつきやすいので、4 コマずつ 2 枚に分けています。

## 3. よくある失敗と直し方

| 起きたこと | 直し方 |
|---|---|
| 数が違う（例：waving が 5 体ある） | 「exactly 4 poses, count them」と足して作り直す。保存前に数える |
| ポーズどうしがくっついている | 「make the character smaller, more empty space between the poses」と足す |
| 別のキャラに見えるコマがある | その 1 枚だけ、新しいチャットで base.png を添付し直して作り直す |
| 背景が一色でない（グラデーション・床・影） | 「background must be one flat color, no floor, no shadow」と足す |
| 右を向いていない（right_1 / right_2） | 「facing right, side view, we see only one eye」と足す |

組み立てで `NG` が出たら、書かれた 1 枚だけ作り直せば大丈夫です。`注意` が出たときは、プレビューを見ておかしければ作り直します。

## 4. 組み立て（ヘンリエッタ側で実行）

```bash
.venv/bin/python tools/make_sheet.py build work/art --out work/sheet.webp
.venv/bin/python tools/make_sheet.py preview work/sheet.webp work/preview
./build/deskpet work/sheet.webp
```

プレビューで見ること：顔がそろっているか、歩きが右を向いているか（左向きはこれを反転して作る）、縁に背景の色が残っていないか。
