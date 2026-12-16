// 案 30 照れ・びっくりの表情。
// ・表情の絵を足せる：キャラの絵と同じ名前で <名前>.faces.webp（または .faces.png）を同じフォルダに置くと読む。
//   中身は 8 コマ（または 16 コマ）× 2 行（1 行目＝照れ、2 行目＝びっくり）。1 コマの大きさは本体と同じ（192×208 かその 2 倍）。
//   無い・形が合わない・読めないときは何もしない（今まで通り。代わりの飾りを出す）
// ・絵が無いときの代わり：照れ＝頬に薄い桃色の楕円 2 つ＋小さな揺れ／びっくり＝小さく跳ねて「！」。どちらも 1 秒ほど
// ・出すとき：照れ＝なでる反応が 20 秒に 3 回目・誕生日や記念日／びっくり＝長押し・ドラッグ開始（急に持ち上げた）
// ・じっとしている・省エネ・隠れている・設定 fxDecor オフのときは出さない
import AppKit
import SpriteKit

// PURE-BEGIN
enum FacesPure {
    enum Kind: Int { case shy = 0, startled = 1 }          // 表情の絵の行（0＝照れ、1＝びっくり）
    static let rows = 2, seconds = 1.0, cooldown = 2.5, maxBytes = 64 * 1024 * 1024

    /// 表情の絵の形：8 か 16 コマ × 2 行、1 コマは 192×208 の 1 倍か 2 倍。合わなければ nil
    static func shape(width: Int, height: Int) -> (cols: Int, scale: Int)? {
        for c in [8, 16] { for s in [1, 2] where width == 192 * s * c && height == 208 * s * rows { return (c, s) } }
        return nil
    }
    /// 探すファイル名（キャラの絵のファイル名から）。<名前>.faces.webp と <名前>.faces.png
    static func candidates(sheetFile: String) -> [String] {
        let stem = (sheetFile as NSString).deletingPathExtension
        return [stem + ".faces.webp", stem + ".faces.png"]
    }
    /// 1 秒のうちの p（0〜1）に当たるコマの番号（0〜cols−1）
    static func frame(p: Double, cols: Int) -> Int {
        guard p.isFinite, cols > 0 else { return 0 }
        return min(cols - 1, max(0, Int(p * Double(cols))))
    }
    /// 続けて出さない（cooldown 秒あける。時計が戻ったら出さない）
    static func ready(last: Double?, now: Double, gap: Double = FacesPure.cooldown) -> Bool {
        guard let l = last else { return true }
        return now >= l && now - l >= gap
    }

    // 代わりの飾り
    /// 頬の位置と大きさ（pet 座標。頭の位置 headX・headY（てっぺん）から下へ。顔の幅の目安＝窓の幅の 0.17 倍）
    static func cheeks(headX: Double, headY: Double, width: Double, height: Double) -> (left: (x: Double, y: Double), right: (x: Double, y: Double), w: Double, h: Double) {
        let dx = width * 0.085, y = headY - height * 0.27
        return ((headX - dx, y), (headX + dx, y), width * 0.1, height * 0.055)
    }
    /// 照れの小さな揺れ（rad）。p は 0〜1。2 往復して消える
    static func shakeAngle(p: Double, amp: Double = 0.05) -> Double {
        let q = min(max(p, 0), 1)
        return amp * sin(q * 2 * .pi * 2) * (1 - q)
    }
    /// びっくりの跳ね（pt）。0 → peak → 0
    static func hop(p: Double, peak: Double) -> Double { peak * sin(min(max(p, 0), 1) * .pi) }
}
// PURE-END

/// 読み込んだ表情の絵（表示する大きさに縮めたもの）
struct FaceSheet {
    let cols: Int
    let frames: [[SKTexture]]                      // [行（0 照れ・1 びっくり）][コマ]

    /// url の絵を読む。形が合わない・大きすぎる・読めないなら nil。Sheet と同じく、大きさを先に確かめてから読む
    init?(url: URL, pointHeight: CGFloat, backingScale: CGFloat) {
        guard let v = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), v.isRegularFile == true,
              let size = v.fileSize, size > 0, size <= FacesPure.maxBytes,
              let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let iw = (p[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue, let ih = (p[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              let shape = FacesPure.shape(width: iw, height: ih),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil), img.width == iw, img.height == ih else { return nil }
        let cellH = Int((pointHeight * backingScale).rounded()), cellW = Int((Double(cellH) * 192 / 208).rounded())
        let w = cellW * shape.cols, h = cellH * FacesPure.rows
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let small = ctx.makeImage() else { return nil }
        let tex = SKTexture(cgImage: small)
        let cw = 1.0 / Double(shape.cols), ch = 1.0 / Double(FacesPure.rows)
        cols = shape.cols
        frames = (0..<FacesPure.rows).map { r in
            (0..<shape.cols).map { c in
                let t = SKTexture(rect: CGRect(x: Double(c) * cw, y: 1 - Double(r + 1) * ch, width: cw, height: ch), in: tex)   // 左下原点なので上から r 行目を数え直す
                t.filteringMode = .linear
                return t
            }
        }
    }
}

final class FaceBox: NSObject {
    weak var app: App?
    init(app: App) { self.app = app; super.init() }

    private var sheet: FaceSheet?
    private var loadedKey: String?
    private var last: Double?
    private var blush: SKNode?
    private var overlay: SKSpriteNode?
    /// 確認用：直近に出した方法（"art" 表情の絵／"fallback" 代わりの飾り）と種類
    private(set) var lastMode: String?
    private(set) var lastKind: FacesPure.Kind?
    /// 確認用：直近に絵として出したコマの番号
    private(set) var lastFrame = -1
    var clock: () -> Double = { CACurrentMediaTime() }

    // MARK: 絵の読み込み（いま使っているキャラの絵のとなり。ファイルの更新日時が変われば読み直す）
    private func facesURL() -> URL? {
        guard let u = app?.shelf.currentURL() else { return nil }
        let dir = u.deletingLastPathComponent()
        return FacesPure.candidates(sheetFile: u.lastPathComponent).map { dir.appendingPathComponent($0) }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }
    private func key(_ u: URL?) -> String {
        guard let u else { return "none" }
        let a = try? FileManager.default.attributesOfItem(atPath: u.path)
        return "\(u.path)|\((a?[.size] as? NSNumber)?.intValue ?? 0)|\((a?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
    }
    /// 表情の絵を探して読む（変わっていなければ何もしない）。読めたら true
    @discardableResult
    func reload() -> Bool {
        guard let app else { return false }
        let u = facesURL(), k = key(u)
        if k == loadedKey { return sheet != nil }
        loadedKey = k
        let scale = app.petScreen?.backingScaleFactor ?? NSScreen.screens.first?.backingScaleFactor ?? 2
        sheet = u.flatMap { FaceSheet(url: $0, pointHeight: petHeight, backingScale: scale) }       // 形が合わない・読めない → nil（今まで通り）
        return sheet != nil
    }
    /// 確認用：表情の絵が読めているか
    var hasArt: Bool { sheet != nil }
    /// 確認用：代わりの照れの頬（楕円 2 つの入れ物）。出していなければ nil
    var blushNode: SKNode? { blush }

    func start() { DispatchQueue.main.async { [weak self] in self?.reload() } }

    // MARK: 出す
    /// 表情を出す。出したら true（出してはいけないとき・続けて出すときは false）
    @discardableResult
    func play(_ kind: FacesPure.Kind) -> Bool {
        guard let app, let scene = app.scene, app.fx.may, !scene.sleeping else { return false }
        let now = clock()
        guard FacesPure.ready(last: last, now: now) else { return false }
        last = now; lastKind = kind
        cancel()
        reload()
        if let s = sheet { art(s, kind, scene) } else { lastMode = "fallback"; kind == .shy ? shyFallback(scene) : startledFallback(scene) }
        return true
    }
    /// 出している最中の表情を片づける（確認用・隠れたとき）
    func cancel() {
        blush?.removeFromParent(); blush = nil
        overlay?.removeFromParent(); overlay = nil
        app?.scene?.body.isHidden = false
        app?.season.release()
        app?.scene?.body.position.y = 0
        app?.fx.setShake(0)
    }

    // 表情の絵：8（16）コマを 1 秒で順に重ねる。重ねている間は元の絵を隠す
    private func art(_ s: FaceSheet, _ kind: FacesPure.Kind, _ scene: PetScene) {
        lastMode = "art"
        let node = SKSpriteNode()
        node.anchorPoint = CGPoint(x: 0.5, y: 0); node.size = scene.petSize; node.zPosition = 1.5
        node.texture = s.frames[kind.rawValue][0]
        overlay = node
        scene.body.isHidden = true
        app?.season.adopt(node)                                                  // 帽子などは重ねた絵のほうへ（元の絵を隠すと一緒に隠れるため）
        lastFrame = 0
        app?.fx.add(node, life: FacesPure.seconds, smooth: false, to: scene.pet) { [weak self, weak node] p in
            guard let self, let node, node === self.overlay else { return }
            let i = FacesPure.frame(p: p, cols: s.cols)
            self.lastFrame = i
            node.texture = s.frames[kind.rawValue][i]
            node.alpha = p > 0.88 ? CGFloat((1 - p) / 0.12) : 1
            if p >= 1 { scene.body.isHidden = false; self.app?.season.release(); self.overlay = nil }
        }
    }

    // 代わり：照れ＝頬の桃色の楕円 2 つ（目立ちすぎない）＋小さく 1 回揺れる
    private func shyFallback(_ scene: PetScene) {
        let root = SKNode(); root.zPosition = 2.5; root.alpha = 0
        for _ in 0..<2 {
            let e = SKShapeNode(ellipseOf: CGSize(width: 1, height: 1))
            e.fillColor = NSColor(calibratedRed: 1.0, green: 0.52, blue: 0.60, alpha: 1); e.strokeColor = .clear
            root.addChild(e)
        }
        blush = root
        place()
        scene.body.addChild(root)
        app?.fx.addRaw(root, life: FacesPure.seconds, smooth: false) { p in root.alpha = CGFloat(0.42 * FxPure.fade(p: p)) }
        app?.fx.addRaw(SKNode(), life: 0.6, smooth: true) { [weak self] p in self?.app?.fx.setShake(CGFloat(FacesPure.shakeAngle(p: p))) }
    }
    /// 頬を頭の位置に置く（絵が替わるたびに EffectsBox から）
    func place(row: Int? = nil, col: Int? = nil) {
        guard let root = blush, let scene = app?.scene, root.children.count == 2 else { return }
        let head = scene.headPoint(row: row, col: col)
        let c = FacesPure.cheeks(headX: Double(head.x), headY: Double(head.y), width: Double(scene.petSize.width), height: Double(scene.petSize.height))
        for (n, pt) in zip(root.children, [c.left, c.right]) { n.position = CGPoint(x: pt.x, y: pt.y); n.xScale = CGFloat(c.w); n.yScale = CGFloat(c.h) }
    }

    // 代わり：びっくり＝小さく跳ねて「！」
    private func startledFallback(_ scene: PetScene) {
        let head = scene.headPoint(), W = Double(scene.petSize.width), H = Double(scene.petSize.height)
        let mark = EffectsBox.makeExclaim()
        let c = FxPure.clamp(x: Double(head.x) + W * 0.2, y: Double(head.y) + 2, halfW: W / 2, height: H, margin: 10)
        mark.position = CGPoint(x: c.x, y: c.y)
        app?.fx.add(mark, life: FacesPure.seconds, smooth: true) { p in
            mark.setScale(CGFloat(0.3 + 0.7 * min(1, p * 5)))
            mark.alpha = CGFloat(FxPure.fade(p: p))
        }
        app?.fx.addRaw(SKNode(), life: 0.4, smooth: true) { [weak scene] p in scene?.body.position.y = p >= 1 ? 0 : CGFloat(FacesPure.hop(p: p, peak: 9)) }
    }
}
