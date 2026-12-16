// クリック判定用の絵（案 5）。縦横を半分にして、1 画素 1 ビットで持つ（16 コマの絵で約 12MB → 約 0.4MB）。
// 縮めるときは 2×2 のうち 1 画素でも不透明（alpha > 40）なら 1。輪郭が最大 1 画素（縮める前の）だけ広がる側にずれる
// （細い線を取りこぼして、クリックが下のアプリへ抜けてしまうより、少し広い方がよいため）。足もとの高さ（footGap）は縮める前の値で計算する。
import Foundation

// PURE-BEGIN
struct HitMask {
    static let threshold: UInt8 = 40                 // これより大きければ不透明（Sheet の今までの判定と同じ）
    let width: Int, height: Int                      // 縮める前の絵の大きさ（px）
    let halfW: Int, halfH: Int                       // 縮めたあとの大きさ
    private(set) var bits: [UInt64]

    /// alpha: 1 画素 1 バイト、y=0 が上端、width × height
    init(alpha: [UInt8], width: Int, height: Int) {
        precondition(width >= 0 && height >= 0 && alpha.count == width * height)
        self.width = width; self.height = height
        let hw = (width + 1) / 2, hh = (height + 1) / 2
        halfW = hw; halfH = hh
        var b = [UInt64](repeating: 0, count: (hw * hh + 63) / 64)
        alpha.withUnsafeBufferPointer { a in
            let t = Self.threshold
            for hy in 0..<hh {
                let y0 = hy * 2, y1 = min(y0 + 1, height - 1)
                for hx in 0..<hw {
                    let x0 = hx * 2, x1 = min(x0 + 1, width - 1)
                    if a[y0 * width + x0] > t || a[y0 * width + x1] > t || a[y1 * width + x0] > t || a[y1 * width + x1] > t {
                        let i = hy * hw + hx
                        b[i >> 6] |= 1 << UInt64(i & 63)
                    }
                }
            }
        }
        bits = b
    }

    /// 持っているバイト数
    var byteCount: Int { bits.count * 8 }

    /// 縮める前の座標（x, y）の画素が不透明か。範囲の外は false
    func hit(x: Int, y: Int) -> Bool {
        guard x >= 0, y >= 0, x < width, y < height else { return false }
        let i = (y >> 1) * halfW + (x >> 1)
        return bits[i >> 6] & (1 << UInt64(i & 63)) != 0
    }
}
// PURE-END
