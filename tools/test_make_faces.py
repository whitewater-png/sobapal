#!/usr/bin/env python3
"""tools/make_faces.py の試験（合成の絵で組み立てて、出力の大きさ・行・足もとをたしかめる）。
利用者の .venv の Python（Pillow・numpy・scipy 入り）で走らせる:  <deskpet>/.venv/bin/python tools/test_make_faces.py [一時フォルダ]
"""
import os
import subprocess
import sys
import tempfile

import numpy as np
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import make_sheet as ms  # noqa: E402

ok = ng = 0


def check(name, cond):
    global ok, ng
    if cond:
        ok += 1
        print("OK", name)
    else:
        ng += 1
        print("NG", name)


def poses_png(path, n, color, wobble=0):
    """マゼンタ背景に n 体の人形（楕円の頭＋四角い体）。wobble>0 なら背の高さが少しずつ違う"""
    W, H = 1600, 420
    im = Image.new("RGB", (W, H), (255, 0, 255))
    d = ImageDraw.Draw(im)
    for i in range(n):
        cx = int((i + 0.5) * W / n)
        top = 90 - wobble * (i % 3)
        d.ellipse([cx - 45, top, cx + 45, top + 90], fill=color)
        d.rectangle([cx - 35, top + 90, cx + 35, 360], fill=color)
    im.save(path)


with tempfile.TemporaryDirectory(dir=sys.argv[1] if len(sys.argv) > 1 else None) as t:
    art = os.path.join(t, "art"); os.makedirs(art)
    poses_png(os.path.join(art, "shy.png"), 8, (240, 160, 40))
    poses_png(os.path.join(art, "startled.png"), 4, (240, 160, 40), wobble=10)           # 4 コマずつ 2 枚に分ける形
    poses_png(os.path.join(art, "startled_2.png"), 4, (240, 160, 40), wobble=10)
    os.rename(os.path.join(art, "startled.png"), os.path.join(art, "startled_1.png"))
    out = os.path.join(t, "sheet.faces.webp")
    r = subprocess.run([sys.executable, os.path.join(HERE, "make_faces.py"), "build", art, "--out", out], capture_output=True, text=True)
    print(r.stdout.strip()); print(r.stderr.strip())
    check("build が成功する（照れ 1 枚・びっくり 4+4 の 2 枚）", r.returncode == 0 and os.path.exists(out))
    im = Image.open(out)
    check("出力は 3072×832（8 列 × 2 行・2 倍）", im.size == (3072, 832))
    a = np.asarray(im.convert("RGBA"))[..., 3]
    cw, ch = 384, 416
    fills = [[(a[r * ch:(r + 1) * ch, c * cw:(c + 1) * cw] > 128).mean() for c in range(8)] for r in range(2)]
    check("16 コマすべてに絵がある", all(0.03 < f < 0.9 for row in fills for f in row))
    bottoms = [[int(np.where((a[r * ch:(r + 1) * ch, c * cw:(c + 1) * cw] > 128).any(axis=1))[0].max()) for c in range(8)] for r in range(2)]
    check("足もとは下から 12px（make_sheet と同じ）にそろう", all(abs(ch - 1 - b - ms.FEET_MARGIN * ms.SCALE) <= 2 for row in bottoms for b in row))
    check("check が通る", subprocess.run([sys.executable, os.path.join(HERE, "make_faces.py"), "check", out], capture_output=True).returncode == 0)
    # 壊れた入力：1 行しかない・コマ数が合わない
    art2 = os.path.join(t, "art2"); os.makedirs(art2)
    poses_png(os.path.join(art2, "shy.png"), 8, (240, 160, 40))
    r2 = subprocess.run([sys.executable, os.path.join(HERE, "make_faces.py"), "build", art2, "--out", os.path.join(t, "x.webp")], capture_output=True, text=True)
    check("びっくりが無ければ NG で止まる（出力は作らない）", r2.returncode != 0 and "startled" in (r2.stdout + r2.stderr) and not os.path.exists(os.path.join(t, "x.webp")))
    poses_png(os.path.join(art2, "startled.png"), 5, (240, 160, 40))
    r3 = subprocess.run([sys.executable, os.path.join(HERE, "make_faces.py"), "build", art2, "--out", os.path.join(t, "y.webp")], capture_output=True, text=True)
    check("コマ数が合わなければ NG で止まる", r3.returncode != 0 and not os.path.exists(os.path.join(t, "y.webp")))

print(f"ok={ok} ng={ng}")
sys.exit(0 if ng == 0 else 1)
