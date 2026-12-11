#!/usr/bin/env python3
"""make_sheet.py の確認（合成した絵で動かす）。 .venv/bin/python tools/test_make_sheet.py"""
import os
import shutil
import subprocess
import sys
import tempfile

import numpy as np
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import make_sheet as ms  # noqa: E402

MAG = (255, 0, 255)
COUNTS = dict(ms.ROWS)


def draw_row(path, n, scale=1.0, body=(250, 250, 245), ear_gap=0, hole=False, jump=False, bg=MAG):
    W, H = 300 * n, 520
    im = Image.new("RGB", (W * 2, H * 2), bg)
    d = ImageDraw.Draw(im)
    for i in range(n):
        cx, base = (i * 300 + 150) * 2, 470 * 2 - (int(np.sin(i / (n - 1) * np.pi) * 120) * 2 if jump else 0)
        bw, bh = int(90 * scale * 2), int(220 * scale * 2)
        d.ellipse([cx - bw, base - bh, cx + bw, base], fill=body, outline=(60, 40, 30), width=8)
        if hole:     # 腕と体のすき間のような、本当の背景の穴
            d.ellipse([cx - 30, base - bh // 2 - 30, cx + 30, base - bh // 2 + 30], fill=bg, outline=(60, 40, 30), width=6)
        if ear_gap:  # 体から離れた耳
            top = base - bh - ear_gap * 2
            d.polygon([(cx - 60, top), (cx - 20, top), (cx - 40, top - 80)], fill=body, outline=(60, 40, 30))
    im.resize((W, H), Image.Resampling.LANCZOS).save(path)


def full_set(folder, **over):
    for name, n in ms.ROWS:
        if name == "left":
            continue
        kw = over.get(name, {})
        draw_row(os.path.join(folder, f"{name}.png"), n, **kw)


def build(folder):
    out = os.path.join(folder, "sheet.webp")
    r = subprocess.run([sys.executable, os.path.join(HERE, "make_sheet.py"), "build", folder, "--out", out],
                       capture_output=True, text=True)
    return r, out


def row_alpha(sheet, name):
    r = [n for n, _ in ms.ROWS].index(name)
    a = np.asarray(Image.open(sheet).convert("RGBA"))[..., 3]
    h = a.shape[0] // len(ms.ROWS)
    return a[r * h:(r + 1) * h]


def cell_box(sheet, name, c):
    a = row_alpha(sheet, name)
    w = a.shape[1] // 8
    ys, xs = np.where(a[:, c * w:(c + 1) * w] > 128)
    return ys.min(), ys.max(), xs.min(), xs.max()


results = []


def case(title, ok, detail=""):
    results.append(ok)
    print(("OK " if ok else "NG ") + title + (f"  ({detail})" if detail else ""))


tmp = tempfile.mkdtemp(prefix="sheettest_", dir=os.environ.get("TMPDIR"))
try:
    # 1. ふつうの一式
    d = os.path.join(tmp, "basic"); os.makedirs(d); full_set(d)
    r, out = build(d)
    case("ふつうの一式が通る", r.returncode == 0, r.stdout.strip() or r.stderr.strip())

    # 2. waving が 1.4 倍の大きさで描かれても、ふだんの姿に近い大きさになる
    d = os.path.join(tmp, "big"); os.makedirs(d); full_set(d, waving={"scale": 1.4})
    r, out = build(d)
    hi = cell_box(out, "idle", 0); hw = cell_box(out, "waving", 0)
    ratio = (hw[1] - hw[0]) / (hi[1] - hi[0])
    case("大きく描かれた waving が そろう", r.returncode == 0 and 0.93 < ratio < 1.07, f"高さの比 {ratio:.2f}")

    # 3. 体から 20px 離れた耳が欠けない（切り出したポーズが、耳の分だけ縦に長い）
    d = os.path.join(tmp, "ear"); os.makedirs(d)
    draw_row(os.path.join(d, "ear.png"), 6, ear_gap=20); draw_row(os.path.join(d, "noear.png"), 6)
    h_ear = ms.split_poses(os.path.join(d, "ear.png"), 6)[0]["im"].shape[0]
    h_no = ms.split_poses(os.path.join(d, "noear.png"), 6)[0]["im"].shape[0]
    case("離れた耳が残る", h_ear > h_no + 40, f"耳あり {h_ear}px / 耳なし {h_no}px")

    # 4. マゼンタ背景に紫の体でも、体の内側が半透明にならない
    d = os.path.join(tmp, "purple"); os.makedirs(d); full_set(d, idle={"body": (150, 60, 200)})
    rgba = ms.load_rgba(os.path.join(d, "idle.png"))
    h, w = rgba.shape[:2]
    inner = rgba[int(h * 0.6), int(w / 12)]  # 1 体目の体のまん中あたり
    case("紫の体が不透明のまま", inner[3] > 0.95, f"alpha {inner[3]:.2f}")
    draw_row(os.path.join(d, "pink.png"), 6, body=(255, 100, 200))
    rgba = ms.load_rgba(os.path.join(d, "pink.png"))
    case("濃いピンクの体も不透明のまま", rgba[int(h * 0.6), int(w / 12), 3] > 0.95)

    # 4b. 少しくすんだマゼンタ（#EE00EE）の JPEG でも、背景が抜けて 6 コマ取れる
    draw_row(os.path.join(d, "dull.png"), 6, bg=(238, 0, 238))
    Image.open(os.path.join(d, "dull.png")).save(os.path.join(d, "dull.jpg"), quality=60)
    poses = ms.split_poses(os.path.join(d, "dull.jpg"), 6)
    edge = ms.load_rgba(os.path.join(d, "dull.jpg"))[2, 2, 3]
    case("くすんだ背景の JPEG も抜ける", len(poses) == 6 and edge < 0.05, f"背景の alpha {edge:.2f}")

    # 5. 体にある本当の背景の穴は、抜けたまま
    d = os.path.join(tmp, "hole"); os.makedirs(d); full_set(d, idle={"hole": True})
    rgba = ms.load_rgba(os.path.join(d, "idle.png"))
    cy = int((470 - 110) / 520 * rgba.shape[0]); cx = int(150 / (300 * 6) * rgba.shape[1])
    case("背景の穴は透明", rgba[cy, cx, 3] < 0.1, f"alpha {rgba[cy, cx, 3]:.2f}")

    # 6. 8 コマを 4 コマ × 2 枚に分けても組み立てられる
    d = os.path.join(tmp, "split"); os.makedirs(d); full_set(d)
    os.remove(os.path.join(d, "right.png"))
    draw_row(os.path.join(d, "right_1.png"), 4); draw_row(os.path.join(d, "right_2.png"), 4)
    r, out = build(d)
    case("right_1 と right_2 に分けても通る", r.returncode == 0, r.stdout.strip() or r.stderr.strip())

    # 6b. right_2 だけ 1.3 倍で描かれても、前半と後半の大きさがそろう
    d = os.path.join(tmp, "split13"); os.makedirs(d); full_set(d)
    os.remove(os.path.join(d, "right.png"))
    draw_row(os.path.join(d, "right_1.png"), 4); draw_row(os.path.join(d, "right_2.png"), 4, scale=1.3)
    r, out = build(d)
    a1 = cell_box(out, "right", 0); a2 = cell_box(out, "right", 5)
    q = (a2[1] - a2[0]) / (a1[1] - a1[0])
    case("分けた 2 枚の大きさがそろう", r.returncode == 0 and 0.95 < q < 1.05, f"後半/前半 {q:.2f}")

    # 7. ジャンプの最高点は、着地より高い所に置かれる
    d = os.path.join(tmp, "jump"); os.makedirs(d); full_set(d, jumping={"jump": True})
    r, out = build(d)
    top = cell_box(out, "jumping", 2); land = cell_box(out, "jumping", 0)
    case("ジャンプが持ち上がる", r.returncode == 0 and land[1] - top[1] > 30, f"足もとの差 {land[1] - top[1]}px")

    # 8b. 背景に薄いむら・ノイズがあっても、切り出しが画像の端まで広がらない（ChatGPT の実画像で起きた）
    d = os.path.join(tmp, "noise"); os.makedirs(d)
    draw_row(os.path.join(d, "n.png"), 4)
    arr = np.asarray(Image.open(os.path.join(d, "n.png"))).astype(np.int16)
    rng = np.random.default_rng(0)
    arr[..., 1] += rng.integers(0, 70, arr.shape[:2]).astype(np.int16)   # 緑を足して「やや背景らしくない」もやを作る
    Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8)).save(os.path.join(d, "n.png"))
    try:
        got = ms.split_poses(os.path.join(d, "n.png"), 4)
        case("背景ノイズがあっても切り出せる", len(got) == 4)
    except SystemExit as e:
        case("背景ノイズがあっても切り出せる", False, str(e))

    # 8. 端で切れた絵は NG になる
    d = os.path.join(tmp, "cut"); os.makedirs(d); full_set(d)
    p = os.path.join(d, "waving.png"); im = Image.open(p); im.crop((0, 0, im.width - 100, im.height)).save(p)
    r, _ = build(d)
    case("端で切れた絵は NG", r.returncode != 0, r.stdout.strip() or r.stderr.strip())
finally:
    shutil.rmtree(tmp)

print(f"{sum(results)}/{len(results)} 件 OK")
sys.exit(0 if all(results) else 1)
