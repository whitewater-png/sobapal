#!/usr/bin/env python3
"""deskpet のアニメシート（8 列）の各コマのあいだに中間のコマを 1 枚ずつ作って、16 列のシートにする。

  python3 tools/interpolate_sheet.py work/sheet.webp work/sheet16.webp [--method mci|blend] [--preview preview.png]

入力：8 列 × 9 行（または視線つきの 11 行）の透過 WebP。1 コマは 192×208 かその 2 倍。
出力：16 列・同じ行数・同じコマの大きさの可逆 WebP。元のコマ c は 2c 列目、2c+1 列目は c と c+1 のあいだ。
  繰り返す行（idle right left waiting work review waving）は、最後→最初のあいだも作る。
  1 回きりの行（jumping failed）は、最後のあいだの列に最後のコマの複製。
  視線の行（10・11 行目）は補間せず、奇数列に同じコマを複製（アプリは偶数列だけ使う）。
方式
  mci   ffmpeg の minterpolate（動き補償）。RGB と α を別々に補間する。崩れた（面積がずれた・ゴーストが出た）コマだけ blend に落とす
  --hold right,left のように行名を渡すと、その行は補間せず前のコマを複製する
  blend 2 コマの単純な平均（numpy だけ）
  既定は mci。--preview に、16 列を灰色の背景に重ねた確認用 PNG（フォールバックしたコマは赤い枠）を出す。
外部の道具：ffmpeg / ffprobe / cwebp（/opt/homebrew/bin など PATH にあるもの）。
"""
import argparse
import concurrent.futures
import os
import shutil
import subprocess
import sys
import tempfile

import numpy as np

# Sources/main.swift の Motion と同じ順
ROWS = [("idle", 6), ("right", 8), ("left", 8), ("waving", 4), ("jumping", 5),
        ("failed", 8), ("waiting", 6), ("work", 6), ("review", 6)]
LOOPING = {"idle", "right", "left", "waiting", "work", "review", "waving"}   # 最後→最初も作る
GAZE_ROWS = 2            # 11 行シートの 10・11 行目
IN_COLS = 8
CELL_W, CELL_H = 192, 208
# mci の出来を見る目安（これを超えたら blend に落とす）
AREA_TOL = 0.12          # 中間コマの α 面積が前後の平均から外れてよい割合
MID_TOL = 1.6            # 中間コマと blend の差が「前後のコマどうしの差」の何倍まで許すか
GHOST_TOL = 1.7          # 半透明のフチの面積が前後の大きいほうの何倍まで許すか（ゴースト検出）
BIN = {n: shutil.which(n) or f"/opt/homebrew/bin/{n}" for n in ("ffmpeg", "ffprobe", "cwebp")}


def fail(msg):
    sys.exit(f"NG {msg}")


def run(cmd, data=None):
    try:
        p = subprocess.run(cmd, input=data, capture_output=True)
    except FileNotFoundError:
        fail(f"{cmd[0]} が見つかりません")
    if p.returncode != 0:
        fail(f"{os.path.basename(cmd[0])} が失敗しました: {p.stderr.decode(errors='replace')[-300:]}")
    return p.stdout


# ---------- 入出力 ----------
def read_rgba(path):
    out = run([BIN["ffprobe"], "-v", "error", "-select_streams", "v:0", "-show_entries",
               "stream=width,height", "-of", "csv=p=0", path]).decode().strip().split(",")
    try:
        w, h = int(out[0]), int(out[1])
    except (ValueError, IndexError):
        fail(f"{path} の大きさが読めません")
    raw = run([BIN["ffmpeg"], "-v", "error", "-i", path, "-frames:v", "1", "-f", "rawvideo", "-pix_fmt", "rgba", "-"])
    if len(raw) != w * h * 4:
        fail(f"{path} を読み込めませんでした")
    return np.frombuffer(raw, np.uint8).reshape(h, w, 4).copy()


def write_png(path, img):
    h, w, c = img.shape
    run([BIN["ffmpeg"], "-v", "error", "-y", "-f", "rawvideo", "-pix_fmt", "rgba" if c == 4 else "rgb24",
         "-s", f"{w}x{h}", "-i", "-", "-frames:v", "1", path], np.ascontiguousarray(img).tobytes())


def split_shape(img):
    h, w, _ = img.shape
    if w % IN_COLS:
        fail(f"シートの幅 {w} が {IN_COLS} で割り切れません")
    cw = w // IN_COLS
    if cw % CELL_W:
        fail(f"コマの幅 {cw} が {CELL_W} の整数倍ではありません（{w}×{h}）")
    ch = cw * CELL_H // CELL_W
    for rows in (9, 11):
        if h == ch * rows:
            return cw, ch, rows
    fail(f"シートの大きさが {w}×{h} です（コマ {cw}×{ch} の 9 行か 11 行が必要）")


# ---------- 補間 ----------
def to_f(c):
    return c.astype(np.float32) / 255


def blend(a, b):
    """2 コマ（0〜1 の RGBA）の平均。色は α で重みをつけて混ぜる（透明な所の色に引きずられない）"""
    al = (a[..., 3] + b[..., 3]) / 2
    wsum = np.maximum(a[..., 3] + b[..., 3], 1e-6)[..., None]
    rgb = (a[..., :3] * a[..., 3:] + b[..., :3] * b[..., 3:]) / wsum
    return np.dstack([rgb, al])


def fill_color(rgb, alpha, iters=48):
    """透明な所と縁の半透明な所の色を、近くの不透明な所の色で埋める（minterpolate が色を引きずらないように）"""
    known = alpha >= 0.95
    col = np.where(known[..., None], rgb, 0).astype(np.float32)
    k = known.astype(np.float32)
    if not known.any():
        return np.full_like(rgb, 0.5)
    for _ in range(iters):
        if known.all():
            break
        p = np.pad(col, ((1, 1), (1, 1), (0, 0)))
        pk = np.pad(k, 1)
        s = sum(p[1 + dy:p.shape[0] - 1 + dy, 1 + dx:p.shape[1] - 1 + dx] for dy in (-1, 0, 1) for dx in (-1, 0, 1))
        n = sum(pk[1 + dy:pk.shape[0] - 1 + dy, 1 + dx:pk.shape[1] - 1 + dx] for dy in (-1, 0, 1) for dx in (-1, 0, 1))
        new = (~known) & (n > 0)
        col[new] = s[new] / n[new][:, None]
        k[new] = 1
        known = known | new
    col[~known] = 0.5
    return col


def minterp_mid(a, b):
    """ffmpeg の minterpolate で a と b の中間を作る。上半分に RGB、下半分に α（灰色）を縦に積んで 1 回で補間する"""
    h, w, _ = a.shape

    def pack(f):
        rgb = fill_color(f[..., :3], f[..., 3])
        al = np.repeat(f[..., 3:], 3, axis=2)
        return (np.concatenate([rgb, al], axis=0) * 255 + 0.5).astype(np.uint8)

    pb = pack(b).tobytes()
    data = pack(a).tobytes() + pb + pb      # 2 枚だけだと minterpolate は何も出さない。b を足して 3 枚にする
    out = run([BIN["ffmpeg"], "-v", "error", "-f", "rawvideo", "-pix_fmt", "rgb24", "-s", f"{w}x{2 * h}", "-r", "2",
               "-i", "-", "-vf", "minterpolate=fps=4:mi_mode=mci:mc_mode=aobmc:me_mode=bidir:vsbmc=1",
               "-f", "rawvideo", "-pix_fmt", "rgb24", "-"], data)
    size = w * 2 * h * 3
    if len(out) < size * 2:
        return None
    m = np.frombuffer(out[size:size * 2], np.uint8).reshape(2 * h, w, 3).astype(np.float32) / 255
    alpha = m[h:, :, :].mean(axis=2)
    alpha = np.where(alpha < 0.04, 0, alpha)
    return np.dstack([m[:h], alpha])


def mid_ok(m, a, b):
    """mci の中間コマが崩れていないか。(通ったか, 理由)"""
    area = lambda f: float(f[..., 3].sum())
    ref = (area(a) + area(b)) / 2
    if ref > 1 and abs(area(m) - ref) / ref > AREA_TOL:
        return False, f"面積 {area(m) / ref:.2f}"
    fuzz = lambda f: float(((f[..., 3] > 0.08) & (f[..., 3] < 0.92)).sum())
    base = max(fuzz(a), fuzz(b), 1.0)
    if fuzz(m) > GHOST_TOL * base:
        return False, f"ゴースト（半透明 {fuzz(m) / base:.1f} 倍）"
    bl = blend(a, b)

    def prem(f):
        return f[..., :3] * f[..., 3:]

    ab = float(np.abs(prem(a) - prem(b)).mean() + np.abs(a[..., 3] - b[..., 3]).mean())
    mb = float(np.abs(prem(m) - prem(bl)).mean() + np.abs(m[..., 3] - bl[..., 3]).mean())
    if ab > 1e-5 and mb > MID_TOL * ab:
        return False, f"平均から {mb / ab:.1f} 倍ずれ"
    return True, ""


def make_mid(a, b, method):
    """(中間コマ, フォールバックしたか, 理由)"""
    if np.array_equal(a, b):
        return a.copy(), False, ""
    if method == "blend":
        return blend(a, b), False, ""
    m = minterp_mid(a, b)
    if m is None:
        return blend(a, b), True, "ffmpeg が出力せず"
    ok, why = mid_ok(m, a, b)
    return (m, False, "") if ok else (blend(a, b), True, why)


# ---------- シート ----------
def process(img, method, hold=()):
    cw, ch, rows = split_shape(img)
    oc = IN_COLS * 2
    out = np.zeros((img.shape[0], cw * oc, 4), np.uint8)
    jobs, log = [], []      # jobs: (row, 出力列, a, b)
    for r in range(rows):
        row = img[r * ch:(r + 1) * ch]
        if r < len(ROWS):
            name, n = ROWS[r]
            cells = [row[:, c * cw:(c + 1) * cw] for c in range(n)]
            for c in range(n):
                out[r * ch:(r + 1) * ch, 2 * c * cw:(2 * c + 1) * cw] = cells[c]
            for c in range(n):
                nxt = c + 1
                if name in hold:        # 指定の行は補間せず、前のコマを続ける
                    out[r * ch:(r + 1) * ch, (2 * c + 1) * cw:(2 * c + 2) * cw] = cells[c]
                    continue
                if nxt >= n:
                    if name in LOOPING:
                        nxt = 0
                    else:       # 1 回きり：最後のコマの複製
                        out[r * ch:(r + 1) * ch, (2 * c + 1) * cw:(2 * c + 2) * cw] = cells[c]
                        continue
                jobs.append((r, 2 * c + 1, cells[c], cells[nxt], name))
        else:               # 視線：補間せず複製
            for c in range(IN_COLS):
                cell = row[:, c * cw:(c + 1) * cw]
                out[r * ch:(r + 1) * ch, 2 * c * cw:(2 * c + 1) * cw] = cell
                out[r * ch:(r + 1) * ch, (2 * c + 1) * cw:(2 * c + 2) * cw] = cell
    fallback = set()

    def work(j):
        r, col, a, b, name = j
        m, fb, why = make_mid(to_f(a), to_f(b), method)
        return j, (np.clip(m * 255 + 0.5, 0, 255)).astype(np.uint8), fb, why

    with concurrent.futures.ThreadPoolExecutor(max_workers=min(8, os.cpu_count() or 2)) as ex:
        for j, m, fb, why in ex.map(work, jobs):
            r, col = j[0], j[1]
            out[r * ch:(r + 1) * ch, col * cw:(col + 1) * cw] = m
            if fb:
                fallback.add((r, col))
                log.append(f"  blend に落とした: {j[4]} {col // 2} と次のあいだ（{why}）")
    return out, fallback, log, (cw, ch, rows)


def make_preview(path, out, fallback, shape):
    cw, ch, rows = shape
    f = max(1, cw // CELL_W)            # 1 コマを約 192×208 に
    h, w, _ = out.shape
    a = out.astype(np.float32) / 255
    a = a[:h // f * f, :w // f * f].reshape(h // f, f, w // f, f, 4).mean(axis=(1, 3))
    bg = np.full(a.shape[:2] + (3,), 0.78, np.float32)
    comp = a[..., :3] * a[..., 3:] + bg * (1 - a[..., 3:])
    cw2, ch2 = cw // f, ch // f
    img = (comp * 255 + 0.5).astype(np.uint8)
    for r in range(rows):
        for c in range(16):
            x0, y0 = c * cw2, r * ch2
            if c % 2:                    # 中間コマの上に細い青線、フォールバックは赤
                img[y0:y0 + 3, x0:x0 + cw2] = (220, 30, 30) if (r, c) in fallback else (60, 110, 220)
            if c % 2 == 0:
                img[y0:y0 + ch2, x0:x0 + 1] = (150, 150, 150)
    write_png(path, img)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("input")
    ap.add_argument("output")
    ap.add_argument("--method", choices=["mci", "blend"], default="mci")
    ap.add_argument("--hold", default="", metavar="ROWS",
                    help="補間せず前のコマを複製する行（例: right,left。歩きは足が崩れやすい）")
    ap.add_argument("--preview", help="確認用の PNG の出力先")
    args = ap.parse_args()
    if not os.path.isfile(args.input):
        fail(f"{args.input} がありません")
    if os.path.realpath(args.input) == os.path.realpath(args.output):
        fail("入力と同じパスには書けません（元のシートを上書きしないため）")
    if args.preview and os.path.realpath(args.preview) in (os.path.realpath(args.input), os.path.realpath(args.output)):
        fail("--preview の出力先が入力か出力と同じです")
    hold = {x.strip() for x in args.hold.split(",") if x.strip()}
    bad = hold - {n for n, _ in ROWS}
    if bad:
        fail(f"--hold の行名が違います: {', '.join(sorted(bad))}（{', '.join(n for n, _ in ROWS)}）")
    img = read_rgba(args.input)
    out, fallback, log, shape = process(img, args.method, hold)
    with tempfile.TemporaryDirectory() as td:
        png = os.path.join(td, "out.png")
        write_png(png, out)
        tmp = os.path.join(td, "out.webp")
        run([BIN["cwebp"], "-quiet", "-lossless", "-z", "4", "-exact", png, "-o", tmp])
        shutil.copyfile(tmp, args.output)
    if args.preview:
        make_preview(args.preview, out, fallback, shape)
    print(f"OK {args.output}（{out.shape[1]}×{out.shape[0]}、方式 {args.method}、blend に落ちたコマ {len(fallback)}）")
    for line in log:
        print(line)


if __name__ == "__main__":
    main()
