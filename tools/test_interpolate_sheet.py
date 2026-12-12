#!/usr/bin/env python3
"""interpolate_sheet.py の確認（合成した小さなシートで動かす）。 python3 -m unittest tools/test_interpolate_sheet.py"""
import os
import subprocess
import sys
import tempfile
import unittest

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import interpolate_sheet as it  # noqa: E402

TOOL = os.path.join(HERE, "interpolate_sheet.py")
CW, CH = it.CELL_W, it.CELL_H


def make_sheet(path, rows=9):
    """各コマに、位置が少しずつ動く赤い四角（コマごとに色が違う）を描く。使わない列は透明"""
    img = np.zeros((CH * rows, CW * 8, 4), np.uint8)
    for r in range(rows):
        n = it.ROWS[r][1] if r < len(it.ROWS) else 8
        for c in range(n):
            x, y = CW // 2 - 20 + c * 4, CH // 2 - 30 + r
            img[r * CH + y:r * CH + y + 60, c * CW + x:c * CW + x + 40] = (200, 20 + c * 20, 30 + r * 10, 255)
    tmp = path + ".png"
    it.write_png(tmp, img)
    subprocess.run([it.BIN["cwebp"], "-quiet", "-lossless", "-exact", tmp, "-o", path], check=True)
    os.remove(tmp)
    return img


class Test(unittest.TestCase):
    def run_tool(self, *args):
        return subprocess.run([sys.executable, TOOL, *args], capture_output=True, text=True)

    def check(self, rows, method):
        with tempfile.TemporaryDirectory() as td:
            src, dst = os.path.join(td, "in.webp"), os.path.join(td, "out.webp")
            img = make_sheet(src, rows)
            r = self.run_tool(src, dst, "--method", method, "--preview", os.path.join(td, "p.png"))
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
            out = it.read_rgba(dst)
            self.assertEqual(out.shape, (CH * rows, CW * 16, 4))                 # 列数・行数・コマの大きさ
            self.assertTrue(os.path.getsize(os.path.join(td, "p.png")) > 0)
            for r_ in range(rows):
                n = it.ROWS[r_][1] if r_ < len(it.ROWS) else 8
                row = out[r_ * CH:(r_ + 1) * CH]
                for c in range(n):           # 偶数列は元のコマそのもの
                    self.assertTrue(np.array_equal(row[:, 2 * c * CW:(2 * c + 1) * CW], img[r_ * CH:(r_ + 1) * CH, c * CW:(c + 1) * CW][:, :, :]) or
                                    np.array_equal(row[..., 3][:, 2 * c * CW:(2 * c + 1) * CW], img[r_ * CH:(r_ + 1) * CH, c * CW:(c + 1) * CW, 3]))
                if r_ < len(it.ROWS):        # 使っていない列は透明
                    unused = [2 * c + k for c in range(n, 8) for k in (0, 1)]
                    for col in unused:
                        self.assertEqual(int(row[:, col * CW:(col + 1) * CW, 3].max()), 0, f"row {r_} col {col}")
                    name = it.ROWS[r_][0]
                    mid_last = row[:, (2 * n - 1) * CW:2 * n * CW, 3]
                    if name in it.LOOPING:   # 継ぎ目の中間コマも作る
                        self.assertGreater(int(mid_last.max()), 0)
                    else:                    # 1 回きり：最後のコマの複製
                        self.assertTrue(np.array_equal(row[:, (2 * n - 2) * CW:(2 * n - 1) * CW], row[:, (2 * n - 1) * CW:2 * n * CW]))
                    # 中間コマは前後のあいだの位置（四角の左端）にある
                    if n > 1:
                        xs = np.where(row[:, 1 * CW:2 * CW, 3].max(axis=0) > 128)[0]
                        self.assertTrue(CW // 2 - 20 + 0 <= xs.min() <= CW // 2 - 20 + 4 + 2, xs.min())
                else:                        # 視線：奇数列は偶数列の複製
                    for c in range(8):
                        self.assertTrue(np.array_equal(row[:, 2 * c * CW:(2 * c + 1) * CW], row[:, (2 * c + 1) * CW:(2 * c + 2) * CW]))

    def test_blend_9rows(self):
        self.check(9, "blend")

    def test_mci_11rows(self):
        self.check(11, "mci")

    def test_same_path_refused(self):
        with tempfile.TemporaryDirectory() as td:
            src = os.path.join(td, "in.webp")
            make_sheet(src)
            before = open(src, "rb").read()
            r = self.run_tool(src, src)
            self.assertNotEqual(r.returncode, 0)
            self.assertIn("NG", r.stderr)
            self.assertEqual(open(src, "rb").read(), before)

    def test_bad_size(self):
        with tempfile.TemporaryDirectory() as td:
            src = os.path.join(td, "in.webp")
            it.write_png(os.path.join(td, "a.png"), np.zeros((100, 80, 4), np.uint8))
            subprocess.run([it.BIN["cwebp"], "-quiet", "-lossless", os.path.join(td, "a.png"), "-o", src], check=True)
            r = self.run_tool(src, os.path.join(td, "o.webp"))
            self.assertNotEqual(r.returncode, 0)

    def test_hold(self):
        with tempfile.TemporaryDirectory() as td:
            src, dst = os.path.join(td, "in.webp"), os.path.join(td, "o.webp")
            make_sheet(src)
            self.assertEqual(self.run_tool(src, dst, "--method", "blend", "--hold", "right").returncode, 0)
            out = it.read_rgba(dst)
            row = out[1 * CH:2 * CH]
            self.assertTrue(np.array_equal(row[:, :CW], row[:, CW:2 * CW]))


if __name__ == "__main__":
    unittest.main()
