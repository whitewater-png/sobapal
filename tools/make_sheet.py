#!/usr/bin/env python3
"""AI で作った「動きごとの横 1 列の絵」から、deskpet のアニメシートを組み立てる。

  .venv/bin/python tools/make_sheet.py build   work/art  --out work/sheet.webp
  .venv/bin/python tools/make_sheet.py preview work/sheet.webp work/preview

絵のフォルダに置くもの（背景は #FF00FF か #00FF00 の一色、または透明。png / webp / jpg）
  idle 6 コマ / right 8 / waving 4 / jumping 5 / failed 8 / waiting 6 / work 6 / review 6
  left 8 は省略可（right を左右反転して作る）
出力は 1 コマ 384×416（192×208 の 2 倍）、横 8 × 縦 9 行の透過 WebP。
"""
import argparse
import os
import sys

import numpy as np
from PIL import Image
from scipy import ndimage

# Sources/main.swift の Motion と同じ順
ROWS = [("idle", 6), ("right", 8), ("left", 8), ("waving", 4), ("jumping", 5),
        ("failed", 8), ("waiting", 6), ("work", 6), ("review", 6)]
CELL_W, CELL_H, SCALE = 192, 208, 2
FEET_MARGIN = 6          # コマの下端から足もとまで（1 倍のときの px）
BODY_HEIGHT = 0.80       # ふだんの立ち姿が、コマの高さのどれだけを占めるか


def fail(msg):
    sys.exit(f"NG {msg}")


def load_rgba(path):
    """背景の一色を抜いて 0〜1 の RGBA を返す。もともと透明ならそのまま"""
    im = np.asarray(Image.open(path).convert("RGBA"), dtype=np.float32) / 255
    if (im[..., 3] < 0.5).mean() > 0.2:
        return im
    border = np.concatenate([im[0, :, :3], im[-1, :, :3], im[:, 0, :3], im[:, -1, :3]])
    key = np.median(border, axis=0)
    rgb = im[..., :3]
    if np.abs(key - [1, 0, 1]).max() < 0.3:        # マゼンタ：緑が少なく赤と青が多いほど背景
        spill = np.minimum(rgb[..., 0], rgb[..., 2]) - rgb[..., 1]
    elif np.abs(key - [0, 1, 0]).max() < 0.4:      # グリーン
        spill = rgb[..., 1] - np.maximum(rgb[..., 0], rgb[..., 2])
    else:
        fail(f"{os.path.basename(path)}: 背景がマゼンタ（#FF00FF）かグリーン（#00FF00）の一色になっていません")
    key_spill = max(0.3, float(np.median(spill[0])))
    alpha = 1 - np.clip((spill / key_spill - 0.2) / 0.6, 0, 1)
    # 縁に残った背景色を取る（半透明の所だけ、背景色の成分を差し引く）
    a3 = alpha[..., None]
    rgb = np.clip((rgb - (1 - a3) * key) / np.maximum(a3, 0.1), 0, 1)
    edge = ndimage.binary_dilation(alpha < 0.5, iterations=3)
    leftover = np.clip(np.minimum(rgb[..., 0], rgb[..., 2]) - rgb[..., 1] if key[0] > 0.5
                       else rgb[..., 1] - np.maximum(rgb[..., 0], rgb[..., 2]), 0, 1) * edge
    if key[0] > 0.5:
        rgb[..., 0] -= leftover
        rgb[..., 2] -= leftover
    else:
        rgb[..., 1] -= leftover
    alpha[alpha < 0.05] = 0
    return np.dstack([np.clip(rgb, 0, 1), alpha])


def split_poses(path, n):
    """横に並んだポーズを、離れた塊ごとに n 個切り出す（左から順）"""
    im = load_rgba(path)
    solid = im[..., 3] > 0.4
    labels, count = ndimage.label(solid)
    if count == 0:
        fail(f"{os.path.basename(path)}: 絵が見つかりません")
    sizes = ndimage.sum(solid, labels, range(1, count + 1))
    order = np.argsort(sizes)[::-1]
    big = [int(i) + 1 for i in order[:n]]
    name = os.path.basename(path)
    if len(big) < n or sizes[big[-1] - 1] < sizes[big[0] - 1] * 0.3:
        fail(f"{name}: {n} コマ必要です。ポーズどうしがくっついていないか、数が合っているか見てください")
    if count > n and sizes[order[n]] > sizes[big[0] - 1] * 0.3:
        fail(f"{name}: {n} コマより多く見つかりました")
    # 小さなかけら（髪の毛先など）は、いちばん近い大きな塊に入れる
    dist, (iy, ix) = ndimage.distance_transform_edt(~np.isin(labels, big), return_indices=True)
    owner = labels[iy, ix]
    owner[dist > 8] = 0
    poses = []
    for b in big:
        mask = (owner == b) & (im[..., 3] > 0)
        ys, xs = np.where(mask)
        y0, y1, x0, x1 = ys.min(), ys.max() + 1, xs.min(), xs.max() + 1
        if x0 == 0 or y0 == 0 or x1 == im.shape[1] or y1 == im.shape[0]:
            fail(f"{name}: 画像の端で切れているポーズがあります")
        crop = im[y0:y1, x0:x1].copy()
        crop[..., 3] *= mask[y0:y1, x0:x1]
        poses.append({"im": crop, "x": xs.mean(), "bottom": y1, "area": float((crop[..., 3] > 0.5).sum())})
    return sorted(poses, key=lambda p: p["x"])


def resize(rgba, k):
    """透明度を掛けてから縮める（縁が黒ずまないように）"""
    h, w = rgba.shape[:2]
    size = (max(1, round(w * k)), max(1, round(h * k)))
    pre = rgba.copy()
    pre[..., :3] *= pre[..., 3:]
    ch = [np.asarray(Image.fromarray(pre[..., i]).resize(size, Image.Resampling.LANCZOS)) for i in range(4)]
    out = np.dstack(ch)
    a = np.clip(out[..., 3], 0, 1)
    rgb = np.where(a[..., None] > 0.01, out[..., :3] / np.maximum(a[..., None], 0.01), 0)
    return Image.fromarray((np.clip(np.dstack([rgb, a]), 0, 1) * 255 + 0.5).astype(np.uint8))


def build(args):
    def find(name):
        for ext in ("png", "webp", "jpg", "jpeg"):
            p = os.path.join(args.dir, f"{name}.{ext}")
            if os.path.exists(p):
                return p
        return None

    rows = {}
    for name, n in ROWS:
        p = find(name)
        if p:
            rows[name] = split_poses(p, n)
        elif name == "left" and "right" in rows:
            rows[name] = [dict(f, im=f["im"][:, ::-1]) for f in rows["right"]]
        else:
            fail(f"{name} の絵がありません（{args.dir}/{name}.png）")

    cw, ch = CELL_W * SCALE, CELL_H * SCALE
    feet = FEET_MARGIN * SCALE
    idle_h = np.median([f["im"].shape[0] for f in rows["idle"]])
    idle_area = np.median([f["area"] for f in rows["idle"]])
    base_k = ch * BODY_HEIGHT / idle_h
    sheet = Image.new("RGBA", (cw * 8, ch * len(ROWS)))
    notes = []
    for r, (name, _) in enumerate(ROWS):
        poses = rows[name]
        # AI は行ごとにキャラの大きさが少しずれるので、体の面積で ふだんの姿にそろえる（±25% まで）
        ratio = np.sqrt(idle_area / np.median([f["area"] for f in poses]))
        if name in ("right", "left", "failed"):
            ratio = 1.0 if abs(ratio - 1) < 0.25 else ratio   # 走る・落ち込むは姿勢で面積が変わるので弱めに
        ratio = float(np.clip(ratio, 0.75, 1.25))
        if abs(ratio - 1) > 0.15:
            notes.append(f"{name}: 大きさを {ratio:.2f} 倍に直しました（ずれが大きいときは描き直しを）")
        ground = max(f["bottom"] for f in poses)
        for c, f in enumerate(poses):
            k = base_k * ratio
            tile = resize(f["im"], k)
            if tile.width > cw or tile.height > ch - feet:       # はみ出すなら収める
                shrink = min(cw / tile.width, (ch - feet) / tile.height)
                tile = resize(f["im"], k * shrink)
            lift = round((ground - f["bottom"]) * k) if name == "jumping" else 0
            x = c * cw + (cw - tile.width) // 2
            y = r * ch + max(0, ch - feet - tile.height - lift)
            sheet.paste(tile, (x, y))
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    sheet.save(args.out, "WEBP", quality=92, alpha_quality=100, method=6)
    for n in notes:
        print("注意", n)
    check(args.out)


def check(path):
    im = Image.open(path).convert("RGBA")
    k = im.width / (CELL_W * 8)
    if k not in (1, 2) or im.height != CELL_H * k * len(ROWS):
        fail(f"シートの大きさが {im.width}×{im.height} です")
    a = np.asarray(im)[..., 3]
    w, h = int(CELL_W * k), int(CELL_H * k)
    bad = []
    for r, (name, n) in enumerate(ROWS):
        for c in range(8):
            fill = (a[r * h:(r + 1) * h, c * w:(c + 1) * w] > 128).mean()
            if c < n and fill < 0.03:
                bad.append(f"{name} の {c + 1} コマ目が空です")
            if c < n and fill > 0.9:
                bad.append(f"{name} の {c + 1} コマ目の背景が抜けていません")
            if c >= n and fill > 0.002:
                bad.append(f"{name} は {n} コマまでです")
    if bad:
        fail("\n   ".join(bad))
    print(f"OK {path} {im.width}×{im.height}")


def preview(path, out):
    im = Image.open(path).convert("RGBA")
    os.makedirs(out, exist_ok=True)
    for bg, label in (((40, 40, 40), "dark"), ((235, 235, 235), "light")):
        s = Image.new("RGBA", im.size, bg + (255,))
        s.alpha_composite(im)
        s.convert("RGB").resize((im.width // 3, im.height // 3), Image.Resampling.LANCZOS).save(f"{out}/sheet_{label}.png")
    w, h = im.width // 8, im.height // len(ROWS)
    for r, (name, n) in enumerate(ROWS):
        frames = []
        for c in range(n):
            f = Image.new("RGBA", (w, h), (40, 40, 40, 255))
            f.alpha_composite(im.crop((c * w, r * h, (c + 1) * w, (r + 1) * h)))
            frames.append(f.convert("RGB").resize((w // 2, h // 2), Image.Resampling.LANCZOS))
        frames[0].save(f"{out}/{name}.gif", save_all=True, append_images=frames[1:], duration=140, loop=0)
    print("書き出しました:", out)


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    b = sub.add_parser("build"); b.add_argument("dir"); b.add_argument("--out", required=True)
    c = sub.add_parser("check"); c.add_argument("file")
    v = sub.add_parser("preview"); v.add_argument("file"); v.add_argument("out")
    a = ap.parse_args()
    {"build": lambda: build(a), "check": lambda: check(a.file), "preview": lambda: preview(a.file, a.out)}[a.cmd]()
