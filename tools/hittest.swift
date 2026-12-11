// デスクトップキャラの試作（Swift + SpriteKit・1ファイル）
// 使い方: swiftc -O main.swift -o deskpet && ./deskpet <spritesheet.webp>
// シートは 8 列 × 9 行か 11 行（1 コマ 192×208 またはその 2 倍）。ChatGPT Pets / TONARI と同じ並び
import AppKit
import SpriteKit

let petHeight: CGFloat = 150                       // 画面上の高さ（pt）

// MARK: - アニメシート
struct Sheet {
    static let cols = 8, cellW = 192.0, cellH = 208.0
    let rows: Int                                  // 9 行、または視線つきの 11 行（10・11 行目は 16 方向を見る絵）
    let width: Int, height: Int
    let alpha: [UInt8]                             // クリック判定用。y=0 が画像の上端
    let frames: [[SKTexture]]                      // [行][コマ]。毎コマ作り直さないよう先に切り出す

    /// 表示する大きさまで縮めて持つ（2 倍シートを原寸で持つと数十 MB になる）
    init?(url: URL, pointHeight: CGFloat, backingScale: CGFloat) {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        // 大きさを先に確かめる（信頼できないファイルで巨大な確保や行のずれを起こさない）
        let s = Double(img.width) / (Self.cellW * Double(Self.cols))
        let n = Double(img.height) / (Self.cellH * s)
        guard s == 1 || s == 2, n == 9 || n == 11 else { return nil }
        rows = Int(n)

        let cellH = Int((pointHeight * backingScale).rounded())
        let cellW = Int((Double(cellH) * Self.cellW / Self.cellH).rounded())
        width = cellW * Self.cols; height = cellH * rows
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let small = ctx.makeImage() else { return nil }
        alpha = alphaMap(small)

        let tex = SKTexture(cgImage: small)
        let w = 1.0 / Double(Self.cols), h = 1.0 / Double(rows)
        // SpriteKit のテクスチャ座標は左下が原点。上から r 行目を下から数え直す
        frames = (0..<rows).map { r in
            (0..<Self.cols).map { c in
                let t = SKTexture(rect: CGRect(x: Double(c) * w, y: 1 - Double(r + 1) * h, width: w, height: h), in: tex)
                t.filteringMode = .linear
                return t
            }
        }
    }

    /// そのコマのその位置が不透明か（u, v は 0〜1、左上原点）
    func opaque(row r: Int, col c: Int, u: Double, v: Double) -> Bool {
        guard (0..<1).contains(u), (0..<1).contains(v) else { return false }
        let x = Int((Double(c) + u) * Double(width) / Double(Self.cols))
        let y = Int((Double(r) + v) * Double(height) / Double(rows))
        guard x < width, y < height else { return false }
        return alpha[y * width + x] > 40
    }
}

/// 形式の違い（RGBA/BGRA など）を気にしなくてよいよう、アルファだけの画像に描き直す
private func alphaMap(_ img: CGImage) -> [UInt8] {
    var a = [UInt8](repeating: 0, count: img.width * img.height)
    a.withUnsafeMutableBytes { buf in
        let ctx = CGContext(data: buf.baseAddress, width: img.width, height: img.height, bitsPerComponent: 8,
                            bytesPerRow: img.width, space: CGColorSpaceCreateDeviceGray(),
                            bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
    }
    return a   // CGContext のメモリは上の行から並ぶので、そのまま y=0 が画像の上端
}


let u = URL(fileURLWithPath: CommandLine.arguments[1])
let sh = Sheet(url: u, pointHeight: 150, backingScale: 2)!
print("rows", sh.rows, "size", sh.width, sh.height)
// idle 1 コマ目：中央やや下は不透明、四隅は透明のはず
print("center", sh.opaque(row: 0, col: 0, u: 0.5, v: 0.6))
print("corners", [(0.02,0.02),(0.98,0.02),(0.02,0.98),(0.98,0.98)].map { sh.opaque(row: 0, col: 0, u: $0.0, v: $0.1) })
// idle は 6 コマなので 8 コマ目は空のはず
print("empty col7", (0..<20).allSatisfy { i in !sh.opaque(row: 0, col: 7, u: Double(i)/20, v: 0.6) })
