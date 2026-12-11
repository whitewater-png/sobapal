# ちびキャラ（ミントのブラウスの子）の指示文

そのまま ChatGPT に貼れる形です。手順・失敗時の直し方は `CHARACTER_PROMPTS.md`。

- 背景はマゼンタ（ミント色のブラウスと茶色の髪がはっきり分かれるため）
- 1 枚ごとに新しいチャット。保存先は `work/art/`

## 1. base.png（元の写真を添付して送る）

```
The attached photo is a reference for the character's look only (hair, face, outfit). Ignore the room, the pose and the camera angle.
Draw one character, full body, facing the viewer, standing still, in the center of the image.
Background: one perfectly flat solid color pure magenta #FF00FF, nothing else.
Style: cute chunky mascot, big head, small body, thick clean outlines, flat colors with light soft shading.
It must stay readable when shown only 150 pixels tall.
Do not use the background color anywhere on the character. No shadow on the ground, no glow, no text, no scenery.
Character: a chibi version of the girl in the attached photo, about 2.5 heads tall. Long, soft, wavy chestnut-brown hair reaching the waist, with light wispy bangs. Warm brown eyes, gentle friendly smile, light pink blush. Same outfit as the photo: a short-sleeved pale mint-green collared blouse with a small chest pocket and rolled cuffs (opaque fabric, neatly buttoned up), a tiny gold flower necklace and small gold flower earrings, a dark charcoal pleated skirt, and white slouchy crew socks with no shoes. Wholesome, cozy, friendly desktop mascot.
```

ちびキャラができたら顔と服を確かめ、OK なら `work/art/base.png` に保存。

## 2. 動きの絵（毎回 base.png を添付して送る）

### 1. `idle.png`（6 コマ）

```
The attached image shows the character. Make one wide landscape image (3:2).
Divide the width into 6 equal invisible slots and draw the character once in each slot, left to right,
as 6 full-body poses. The character is small enough that every pose has clear empty background around it.
Background: one perfectly flat solid color pure magenta #FF00FF, nothing else.
No pose may touch another pose or the edge of the image.
Keep the face, colors, outfit, proportions and size exactly the same as the attached image in every pose.
All feet stand on the same ground line (except when jumping).
Only the pose changes: no shadows, motion lines, effects, text, symbols, new items or frames.
Open eyes look exactly like the attached image. Closed eyes are simple curved lines.
Action: standing calmly and breathing gently; blinks once with eyes closed only in pose 4; very small movement. The last pose leads smoothly back into the first
```

### 2. `right_1.png`（4 コマ）

```
The attached image shows the character. Make one wide landscape image (3:2).
Divide the width into 4 equal invisible slots and draw the character once in each slot, left to right,
as 4 full-body poses. The character is small enough that every pose has clear empty background around it.
Background: one perfectly flat solid color pure magenta #FF00FF, nothing else.
No pose may touch another pose or the edge of the image.
Keep the face, colors, outfit, proportions and size exactly the same as the attached image in every pose.
All feet stand on the same ground line (except when jumping).
Only the pose changes: no shadows, motion lines, effects, text, symbols, new items or frames.
Open eyes look exactly like the attached image. Closed eyes are simple curved lines.
Action: walking to the right in a clean side view facing right, we see only one eye; the first half of a walk cycle: right foot forward, passing, left foot forward, passing
```

### 3. `right_2.png`（4 コマ）

```
The attached image shows the character. Make one wide landscape image (3:2).
Divide the width into 4 equal invisible slots and draw the character once in each slot, left to right,
as 4 full-body poses. The character is small enough that every pose has clear empty background around it.
Background: one perfectly flat solid color pure magenta #FF00FF, nothing else.
No pose may touch another pose or the edge of the image.
Keep the face, colors, outfit, proportions and size exactly the same as the attached image in every pose.
All feet stand on the same ground line (except when jumping).
Only the pose changes: no shadows, motion lines, effects, text, symbols, new items or frames.
Open eyes look exactly like the attached image. Closed eyes are simple curved lines.
Action: walking to the right in a clean side view facing right, we see only one eye; the second half of the same walk cycle, leading back to the first pose: right foot forward, passing, left foot forward, passing
```

### 4. `waving.png`（4 コマ）

```
The attached image shows the character. Make one wide landscape image (3:2).
Divide the width into 4 equal invisible slots and draw the character once in each slot, left to right,
as 4 full-body poses. The character is small enough that every pose has clear empty background around it.
Background: one perfectly flat solid color pure magenta #FF00FF, nothing else.
No pose may touch another pose or the edge of the image.
Keep the face, colors, outfit, proportions and size exactly the same as the attached image in every pose.
All feet stand on the same ground line (except when jumping).
Only the pose changes: no shadows, motion lines, effects, text, symbols, new items or frames.
Open eyes look exactly like the attached image. Closed eyes are simple curved lines.
Action: facing the viewer and waving one hand happily, hand moving side to side
```

### 5. `jumping.png`（5 コマ）

```
The attached image shows the character. Make one wide landscape image (3:2).
Divide the width into 5 equal invisible slots and draw the character once in each slot, left to right,
as 5 full-body poses. The character is small enough that every pose has clear empty background around it.
Background: one perfectly flat solid color pure magenta #FF00FF, nothing else.
No pose may touch another pose or the edge of the image.
Keep the face, colors, outfit, proportions and size exactly the same as the attached image in every pose.
All feet stand on the same ground line (except when jumping).
Only the pose changes: no shadows, motion lines, effects, text, symbols, new items or frames.
Open eyes look exactly like the attached image. Closed eyes are simple curved lines.
Action: a happy little jump: crouch, take off, top of the jump, coming down, land. The skirt stays modest
```

### 6. `failed_1.png`（4 コマ）

```
The attached image shows the character. Make one wide landscape image (3:2).
Divide the width into 4 equal invisible slots and draw the character once in each slot, left to right,
as 4 full-body poses. The character is small enough that every pose has clear empty background around it.
Background: one perfectly flat solid color pure magenta #FF00FF, nothing else.
No pose may touch another pose or the edge of the image.
Keep the face, colors, outfit, proportions and size exactly the same as the attached image in every pose.
All feet stand on the same ground line (except when jumping).
Only the pose changes: no shadows, motion lines, effects, text, symbols, new items or frames.
Open eyes look exactly like the attached image. Closed eyes are simple curved lines.
Action: feeling a bit down, part 1: shoulders drop, head lowers, eyes look down, a small sigh
```

### 7. `failed_2.png`（4 コマ）

```
The attached image shows the character. Make one wide landscape image (3:2).
Divide the width into 4 equal invisible slots and draw the character once in each slot, left to right,
as 4 full-body poses. The character is small enough that every pose has clear empty background around it.
Background: one perfectly flat solid color pure magenta #FF00FF, nothing else.
No pose may touch another pose or the edge of the image.
Keep the face, colors, outfit, proportions and size exactly the same as the attached image in every pose.
All feet stand on the same ground line (except when jumping).
Only the pose changes: no shadows, motion lines, effects, text, symbols, new items or frames.
Open eyes look exactly like the attached image. Closed eyes are simple curved lines.
Action: feeling a bit down, part 2: still down, then slowly lifts the head and recovers to a calm standing pose
```

### 8. `waiting.png`（6 コマ）

```
The attached image shows the character. Make one wide landscape image (3:2).
Divide the width into 6 equal invisible slots and draw the character once in each slot, left to right,
as 6 full-body poses. The character is small enough that every pose has clear empty background around it.
Background: one perfectly flat solid color pure magenta #FF00FF, nothing else.
No pose may touch another pose or the edge of the image.
Keep the face, colors, outfit, proportions and size exactly the same as the attached image in every pose.
All feet stand on the same ground line (except when jumping).
Only the pose changes: no shadows, motion lines, effects, text, symbols, new items or frames.
Open eyes look exactly like the attached image. Closed eyes are simple curved lines.
Action: looking toward the viewer, reaching one hand out a little as if waiting for something, gentle sway
```

### 9. `work.png`（6 コマ）

```
The attached image shows the character. Make one wide landscape image (3:2).
Divide the width into 6 equal invisible slots and draw the character once in each slot, left to right,
as 6 full-body poses. The character is small enough that every pose has clear empty background around it.
Background: one perfectly flat solid color pure magenta #FF00FF, nothing else.
No pose may touch another pose or the edge of the image.
Keep the face, colors, outfit, proportions and size exactly the same as the attached image in every pose.
All feet stand on the same ground line (except when jumping).
Only the pose changes: no shadows, motion lines, effects, text, symbols, new items or frames.
Open eyes look exactly like the attached image. Closed eyes are simple curved lines.
Action: concentrating, typing in the air with both hands as if on a small keyboard, small head nods
```

### 10. `review.png`（6 コマ）

```
The attached image shows the character. Make one wide landscape image (3:2).
Divide the width into 6 equal invisible slots and draw the character once in each slot, left to right,
as 6 full-body poses. The character is small enough that every pose has clear empty background around it.
Background: one perfectly flat solid color pure magenta #FF00FF, nothing else.
No pose may touch another pose or the edge of the image.
Keep the face, colors, outfit, proportions and size exactly the same as the attached image in every pose.
All feet stand on the same ground line (except when jumping).
Only the pose changes: no shadows, motion lines, effects, text, symbols, new items or frames.
Open eyes look exactly like the attached image. Closed eyes are simple curved lines.
Action: thinking carefully, one hand on chin, eyes looking slightly up and to the side, small tilt of the head
```
