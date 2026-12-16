#!/usr/bin/env python3
"""表情の絵（照れ 8 コマ・びっくり 8 コマ）から <名前>.faces.webp を組み立てる（案 30。Sources/Faces.swift が読む）。

  .venv/bin/python tools/make_faces.py build work/art_faces --out work/sheet.faces.webp --like work/sheet.webp
  .venv/bin/python tools/make_faces.py check work/sheet.faces.webp

フォルダに置くもの（背景は #FF00FF か #00FF00 の一色、または透明。png / webp / jpg）
  shy.png（照れ 8 コマ）・startled.png（びっくり 8 コマ）。4 コマずつ 2 枚に分けてもよい（shy_1.png・shy_2.png のように、左から順につなぐ）
--like に今のキャラのシートを渡すと、待機の姿（1 行目の最初のコマ）と同じ大きさ・同じ足もとの高さにそろえる。
渡さないときは make_sheet.py と同じ決まり（コマの高さの 80%、足もとは下から 6px）にそろえる。
出力は 8 列 × 2 行、1 コマ 384×416（192×208 の 2 倍）の透過 WebP（劣化なし）。1 行目＝照れ、2 行目＝びっくり。
置き場所はキャラの絵と同じフォルダ、名前は <キャラの絵の名前>.faces.webp（例: sheet.webp → sheet.faces.webp）。
make_sheet.py の読み込み・縮小の関数をそのまま使う（背景抜き・ポーズの切り出しは同じ）。
"""
import argparse
import os
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_sheet as ms  # noqa: E402

ROWS = [("shy", 8), ("startled", 8)]


def reference(like):
    """--like のシートの待機の先頭コマ：2 倍のコマに直した「不透明な部分の高さ」と「足もとからコマの下端まで」（px）"""
    im = Image.open(like).convert("RGBA")
    k = im.width / (ms.CELL_W * 8)
    if k not in (1, 2):
        ms.fail(f"{like}: シートの大きさが {im.width}×{im.height} です")
    cell = np.asarray(im.crop((0, 0, int(ms.CELL_W * k), int(ms.CELL_H * k))))[..., 3] > 40
    ys = np.where(cell.any(axis=1))[0]
    if len(ys) == 0:
        ms.fail(f"{like}: 待機の先頭コマが空です")
    s = ms.SCALE / k
    return (ys.max() + 1 - ys.min()) * s, (cell.shape[0] - 1 - ys.max()) * s


def build(args):
    rows = {}
    for name, n in ROWS:
        got = ms.load_row(args.dir, name, n)
        if not got:
            ms.fail(f"{name} の絵がありません（{args.dir}/{name}.png か {name}_1.png・{name}_2.png）")
        rows[name] = got
    cw, ch = ms.CELL_W * ms.SCALE, ms.CELL_H * ms.SCALE
    if args.like:
        target_h, feet = reference(args.like)
    else:
        feet = ms.FEET_MARGIN * ms.SCALE
        target_h = (ch - feet) * ms.BODY_HEIGHT
    # 大きさは 1 行目（照れ＝ふだんに近い立ち姿）の背の高さで決め、2 行目は体の面積で 1 行目にそろえる（行ごとにばらつかないように）
    shy_h = float(np.median([f["im"].shape[0] * f.get("scale", 1.0) for f in rows["shy"]]))
    shy_area = float(np.median([f["area"] for f in rows["shy"]]))
    base_k = target_h / shy_h
    sheet = Image.new("RGBA", (cw * 8, ch * len(ROWS)))
    for r, (name, _) in enumerate(ROWS):
        poses = rows[name]
        raw = 1.0 if name == "shy" else float(np.sqrt(shy_area / np.median([f["area"] for f in poses])))
        ratio = float(np.clip(raw, 0.5, 2.0))
        if not 0.75 <= raw <= 1.33:
            print(f"注意 {name}: 1 行目と大きさが {1 / raw:.2f} 倍ずれていたので {ratio:.2f} 倍にしました。見た目がおかしければ、この行を描き直してください")
        ks = [base_k * ratio * f.get("scale", 1.0) for f in poses]
        fit = min([1.0] + [min(cw / (f["im"].shape[1] * k), (ch - feet) / (f["im"].shape[0] * k)) for f, k in zip(poses, ks)])
        if fit < 0.9:
            print(f"注意 {name}: コマに収めるため {fit:.2f} 倍に縮めました")
        ground = max(f["bottom"] for f in poses)
        for c, f in enumerate(poses):
            k = ks[c] * fit
            tile = ms.resize(f["im"], k)
            x = c * cw + round(cw / 2 - f["cx"] * k)
            x = min(max(x, c * cw), c * cw + cw - tile.width)
            lift = (ground - f["bottom"]) * k          # 浮いているコマ（びっくりで跳ねたなど）は、足もとの差だけ上へ
            y = r * ch + max(0, round(ch - feet - tile.height - lift))
            sheet.paste(tile, (x, y))
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    sheet.save(args.out, "WEBP", lossless=True, method=6)
    check(args.out)


def check(path):
    im = Image.open(path).convert("RGBA")
    k = im.width / (ms.CELL_W * 8)
    if k not in (1, 2) or im.height != ms.CELL_H * k * len(ROWS):
        ms.fail(f"表情の絵の大きさが {im.width}×{im.height} です（8 列 × 2 行、1 コマ 192×208 かその 2 倍）")
    a = np.asarray(im)[..., 3]
    w, h = int(ms.CELL_W * k), int(ms.CELL_H * k)
    bad = []
    for r, (name, n) in enumerate(ROWS):
        for c in range(8):
            fill = (a[r * h:(r + 1) * h, c * w:(c + 1) * w] > 128).mean()
            if fill < 0.03:
                bad.append(f"{name} の {c + 1} コマ目が空です")
            if fill > 0.9:
                bad.append(f"{name} の {c + 1} コマ目の背景が抜けていません")
    if bad:
        ms.fail("\n   ".join(bad))
    print(f"OK {path} {im.width}×{im.height} {os.path.getsize(path) // 1024}KB")


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    b = sub.add_parser("build")
    b.add_argument("dir")
    b.add_argument("--out", required=True)
    b.add_argument("--like")
    c = sub.add_parser("check")
    c.add_argument("file")
    a = ap.parse_args()
    {"build": lambda: build(a), "check": lambda: check(a.file)}[a.cmd]()
