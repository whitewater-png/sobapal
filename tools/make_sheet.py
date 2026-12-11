#!/usr/bin/env python3
"""AI で作った「動きごとの横 1 列の絵」から、deskpet のアニメシートを組み立てる。

  .venv/bin/python tools/make_sheet.py build   work/art  --out work/sheet.webp
  .venv/bin/python tools/make_sheet.py preview work/sheet.webp work/preview

絵のフォルダに置くもの（背景は #FF00FF か #00FF00 の一色、または透明。png / webp / jpg）
  idle 6 コマ / right 8 / waving 4 / jumping 5 / failed 8 / waiting 6 / work 6 / review 6
  8 コマの本は 2 枚に分けてよい：right_1.png と right_2.png に 4 コマずつ（左から順につなぐ）
  left 8 は省略可（right を左右反転して作る）。base.png（元の絵）は置いてあっても使わない
出力は 1 コマ 384×416（192×208 の 2 倍）、横 8 × 縦 9 行の透過 WebP（劣化なし）。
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
LANCZOS = Image.Resampling.LANCZOS


def fail(msg):
    sys.exit(f"NG {msg}")


def load_rgba(path):
    """背景の一色を抜いて 0〜1 の RGBA を返す。もともと透明ならそのまま"""
    im = np.asarray(Image.open(path).convert("RGBA"), dtype=np.float32) / 255
    if (im[..., 3] < 0.5).mean() > 0.2:
        return im
    orig = im[..., :3].copy()
    border = np.concatenate([orig[0], orig[-1], orig[:, 0], orig[:, -1]])
    key = np.median(border, axis=0)
    magenta = np.abs(key - [1, 0, 1]).max() < 0.3
    if not magenta and np.abs(key - [0, 1, 0]).max() >= 0.4:
        fail(f"{os.path.basename(path)}: 背景がマゼンタ（#FF00FF）かグリーン（#00FF00）の一色になっていません")

    def spill_of(c):    # 背景色らしさ（マゼンタなら「赤と青が多く緑が少ない」ほど大きい）
        return (np.minimum(c[..., 0], c[..., 2]) - c[..., 1]) if magenta \
            else (c[..., 1] - np.maximum(c[..., 0], c[..., 2]))

    spill = spill_of(orig)
    key_spill = max(0.3, float(spill_of(key[None])[0]))
    alpha = 1 - np.clip((spill / key_spill - 0.2) / 0.6, 0, 1)

    # 背景は「外の縁からつながっている所」と「背景そのものの色の穴（腕と体のすき間など）」だけ。
    # それ以外（ピンクや紫の服など、背景に似ているが体の内側にある色）は不透明に戻す
    holes, n = ndimage.label(alpha < 0.5)
    outside = np.unique(np.concatenate([holes[0], holes[-1], holes[:, 0], holes[:, -1]]))
    ids = np.arange(1, n + 1)
    mean = np.stack([ndimage.mean(orig[..., ch], holes, ids) for ch in range(3)], axis=1) if n else np.zeros((0, 3))
    is_bg = np.zeros(n + 1, bool)
    is_bg[ids] = np.abs(mean - key).max(axis=1) <= 0.2
    is_bg[outside] = True
    is_bg[0] = False
    background = is_bg[holes]
    near_bg = ndimage.binary_dilation(background, iterations=3)
    alpha[~near_bg] = 1                       # 背景から 3px より内側は、すべて体

    a3 = alpha[..., None]
    rgb = np.clip((orig - (1 - a3) * key) / np.maximum(a3, 0.1), 0, 1)
    # 縁に残った背景色を取る（外の背景に近い所だけ）
    edge = ndimage.binary_dilation(alpha < 0.5, iterations=3) & (alpha < 1)
    leftover = np.clip(spill_of(rgb), 0, 1) * edge
    if magenta:
        rgb[..., 0] -= leftover
        rgb[..., 2] -= leftover
    else:
        rgb[..., 1] -= leftover
    alpha[alpha < 0.05] = 0
    return np.dstack([np.clip(rgb, 0, 1), alpha])


def split_poses(path, n):
    """横に並んだポーズを n 個切り出す（左から順）。離れた耳・しっぽは横位置で近いポーズに入れる"""
    im = load_rgba(path)
    name = os.path.basename(path)
    solid = im[..., 3] > 0.4
    labels, count = ndimage.label(solid)
    if count == 0:
        fail(f"{name}: 絵が見つかりません")
    sizes = ndimage.sum(solid, labels, range(1, count + 1))
    order = np.argsort(sizes)[::-1]
    big = [int(i) + 1 for i in order[:n]]
    if len(big) < n or sizes[big[-1] - 1] < sizes[big[0] - 1] * 0.3:
        fail(f"{name}: {n} コマ必要です。ポーズどうしがくっついていないか、数が合っているか見てください")
    if count > n and sizes[order[n]] > sizes[big[0] - 1] * 0.3:
        fail(f"{name}: {n} コマより多く見つかりました")

    # 各ポーズの横位置で列を区切り、ほかの塊（小さすぎるゴミは除く）を、重心の入る列のポーズに入れる
    centers = sorted((ndimage.center_of_mass(labels == b)[1], b) for b in big)
    cuts = [(centers[i][0] + centers[i + 1][0]) / 2 for i in range(n - 1)]
    lookup = np.zeros(count + 1, dtype=np.int32)          # 塊の番号 → 持ち主のポーズ（0 は捨てる）
    tiny = sizes[big[0] - 1] * 0.002                       # これより小さい点はゴミとして捨てる
    all_cx = ndimage.center_of_mass(solid, labels, range(1, count + 1))
    dropped = 0
    for i in range(1, count + 1):
        if i in big:
            lookup[i] = i
        elif sizes[i - 1] >= tiny:
            lookup[i] = centers[int(np.searchsorted(cuts, all_cx[i - 1][1]))][1]
        else:
            dropped += sizes[i - 1] >= 30          # 数 px のノイズは数えない（AI の背景にはよくある）
    if dropped:
        print(f"注意 {name}: ごく小さな点を {dropped} 個捨てました（汗の粒などが消えていないか見てください）")
    # 半透明の縁は、いちばん近い塊の持ち主に付ける
    # ただし塊から 6px より遠い薄いもや（背景のむら・ノイズ）は捨てる。拾うと切り出しが画像の端まで広がる
    dist, (iy, ix) = ndimage.distance_transform_edt(labels == 0, return_indices=True)
    owner = lookup[labels[iy, ix]]
    owner[dist > 6] = 0

    poses = []
    for _, b in centers:
        mask = (owner == b) & (im[..., 3] > 0)
        ys, xs = np.where(mask)
        y0, y1, x0, x1 = ys.min(), ys.max() + 1, xs.min(), xs.max() + 1
        if x0 == 0 or y0 == 0 or x1 == im.shape[1] or y1 == im.shape[0]:
            fail(f"{name}: 画像の端で切れているポーズがあります")
        crop = im[y0:y1, x0:x1].copy()
        crop[..., 3] *= mask[y0:y1, x0:x1]
        a = crop[..., 3]
        cx = float((np.arange(a.shape[1]) * a.sum(axis=0)).sum() / a.sum())   # 透明度で重みをつけた横の重心
        poses.append({"im": crop, "bottom": y1, "cx": cx, "area": float((a > 0.5).sum())})
    return poses


def load_row(folder, name, n):
    """name.png か、name_1.png・name_2.png… に分けた絵を読む"""
    def find(stem):
        for ext in ("png", "webp", "jpg", "jpeg"):
            p = os.path.join(folder, f"{stem}.{ext}")
            if os.path.exists(p):
                return p
        return None

    whole = find(name)
    if whole:
        return split_poses(whole, n)
    parts = []
    while (p := find(f"{name}_{len(parts) + 1}")):
        parts.append(p)
    if not parts:
        return None
    if n % len(parts):
        fail(f"{name}: {n} コマを {len(parts)} 枚に等分できません")
    poses, first_area = [], None
    for p in parts:
        got = split_poses(p, n // len(parts))
        # 別の画像は AI が描く大きさも違うので、1 枚目の大きさに合わせる係数をポーズごとに持つ
        area = float(np.median([g["area"] for g in got]))
        first_area = first_area or area
        for g in got:
            g["scale"] = float(np.sqrt(first_area / area))
        poses += got
    return poses


def resize(rgba, k):
    """透明度を掛けてから縮める（縁が黒ずまないように）"""
    h, w = rgba.shape[:2]
    size = (max(1, round(w * k)), max(1, round(h * k)))
    pre = rgba.copy()
    pre[..., :3] *= pre[..., 3:]
    out = np.dstack([np.asarray(Image.fromarray(pre[..., i]).resize(size, LANCZOS)) for i in range(4)])
    a = np.clip(out[..., 3], 0, 1)
    rgb = np.where(a[..., None] > 0.01, out[..., :3] / np.maximum(a[..., None], 0.01), 0)
    return Image.fromarray((np.clip(np.dstack([rgb, a]), 0, 1) * 255 + 0.5).astype(np.uint8))


def build(args):
    rows = {}
    for name, n in ROWS:
        got = load_row(args.dir, name, n)
        if got:
            rows[name] = got
        elif name == "left" and "right" in rows:
            rows[name] = [dict(f, im=f["im"][:, ::-1], cx=f["im"].shape[1] - f["cx"]) for f in rows["right"]]
        else:
            fail(f"{name} の絵がありません（{args.dir}/{name}.png）")

    cw, ch = CELL_W * SCALE, CELL_H * SCALE
    feet = FEET_MARGIN * SCALE
    idle_h = np.median([f["im"].shape[0] for f in rows["idle"]])
    idle_area = np.median([f["area"] for f in rows["idle"]])
    base_k = (ch - feet) * BODY_HEIGHT / idle_h
    sheet = Image.new("RGBA", (cw * 8, ch * len(ROWS)))
    for r, (name, _) in enumerate(ROWS):
        poses = rows[name]
        # AI はコマ数が少ない本ほどキャラを大きく描くので、体の面積で ふだんの姿にそろえる
        raw = float(np.sqrt(idle_area / np.median([f["area"] for f in poses])))
        if name in ("right", "left", "failed"):
            # 横向き・うつむきは姿勢で面積が大きく変わるので、面積ではなく背の高さでそろえる
            raw = float(idle_h / np.median([f["im"].shape[0] * f.get("scale", 1.0) for f in poses]))
        ratio = raw
        ratio = float(np.clip(ratio, 0.5, 2.0))
        if not 0.75 <= raw <= 1.33:
            print(f"注意 {name}: ふだんの姿と大きさが {1 / raw:.2f} 倍ずれていたので {ratio:.2f} 倍にしました。"
                  "見た目がおかしければ、この本を描き直してください")
        ks = [base_k * ratio * f.get("scale", 1.0) for f in poses]
        ground = max(f["bottom"] for f in poses)
        lift = [(ground - f["bottom"]) * k if name == "jumping" else 0 for f, k in zip(poses, ks)]
        # はみ出すなら、行全体を同じ率で縮める（コマごとに縮めると大きさがばらつく）
        fit = min([1.0] + [min(cw / (f["im"].shape[1] * k), (ch - feet) / (f["im"].shape[0] * k + l))
                           for f, k, l in zip(poses, ks, lift)])
        if fit < 0.9:
            print(f"注意 {name}: コマに収めるため {fit:.2f} 倍に縮めました（ふだんの姿より小さく見えるかもしれません）")
        for c, f in enumerate(poses):
            k = ks[c] * fit
            tile = resize(f["im"], k)
            x = c * cw + round(cw / 2 - f["cx"] * k)
            x = min(max(x, c * cw), c * cw + cw - tile.width)
            y = r * ch + max(0, round(ch - feet - tile.height - lift[c] * fit))
            sheet.paste(tile, (x, y))
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    sheet.save(args.out, "WEBP", lossless=True, method=6)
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
    print(f"OK {path} {im.width}×{im.height} {os.path.getsize(path) // 1024}KB")


def preview(path, out):
    im = Image.open(path).convert("RGBA")
    os.makedirs(out, exist_ok=True)
    for bg, label in (((40, 40, 40), "dark"), ((235, 235, 235), "light")):
        s = Image.new("RGBA", im.size, bg + (255,))
        s.alpha_composite(im)
        s.convert("RGB").resize((im.width // 3, im.height // 3), LANCZOS).save(f"{out}/sheet_{label}.png")
    w, h = im.width // 8, im.height // len(ROWS)
    for r, (name, n) in enumerate(ROWS):
        frames = []
        for c in range(n):
            f = Image.new("RGBA", (w, h), (40, 40, 40, 255))
            f.alpha_composite(im.crop((c * w, r * h, (c + 1) * w, (r + 1) * h)))
            frames.append(f.convert("RGB").resize((w // 2, h // 2), LANCZOS))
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
