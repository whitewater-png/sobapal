// 案 27 季節の小物：12/1〜12/25 サンタ帽、12/26〜1/7 しめ飾り、3/20〜4/15 桜の花びら。外部の絵を使わず、図形で描く。
// 頭の位置は絵から自動で求める（Sheet が各コマの「いちばん上の不透明な画素」を数えて持つ。ここの HeadPure）
import AppKit
import SpriteKit

// PURE-BEGIN
enum HeadPure {
    /// gap：コマの上端から頭のてっぺんまで（コマの高さに対する割合）／ x：頭の左右の中心（コマの幅に対する割合。0.5 が中央）／ found：見つかったか
    struct Head: Equatable { var gap: Double; var x: Double; var found: Bool }
    static let threshold: UInt8 = 40                 // 足もとの footGap と同じしきい値（これより大きければ不透明）
    static let defaultHead = Head(gap: 0.2, x: 0.5, found: false)

    /// alpha はシート全体のアルファ（1 行 width 画素、上が y=0）。(x0, y0) から cellW×cellH のコマの中で、いちばん上の不透明な画素を探す。
    /// 左右の中心は、てっぺんから数行（髪の広がりやリボンで中心がずれないよう、てっぺんの近くだけ）の不透明な画素から出す
    static func measure(alpha: [UInt8], width: Int, x0: Int, y0: Int, cellW: Int, cellH: Int) -> Head {
        guard cellW > 0, cellH > 0, x0 >= 0, y0 >= 0, width >= x0 + cellW, alpha.count >= width * (y0 + cellH) else { return defaultHead }
        for k in 0..<cellH {
            let row = (y0 + k) * width + x0
            guard (0..<cellW).contains(where: { alpha[row + $0] > threshold }) else { continue }
            let band = max(2, cellH / 40)
            var sum = 0, n = 0
            for j in k..<min(cellH, k + band) {
                let r = (y0 + j) * width + x0
                for i in 0..<cellW where alpha[r + i] > threshold { sum += i; n += 1 }
            }
            let cx = n > 0 ? Double(sum) / Double(n) + 0.5 : Double(cellW) / 2
            return Head(gap: Double(k) / Double(cellH), x: cx / Double(cellW), found: true)
        }
        return defaultHead
    }
}
// PURE-END
