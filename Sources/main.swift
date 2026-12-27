// デスクトップキャラ（Swift + SpriteKit）
// 使い方: ./build.sh で build/deskpet.app を作る（README 参照）
// シートは 8 列（またはコマ補間つきの 16 列）× 9 行か 11 行（1 コマ 192×208 またはその 2 倍）。ChatGPT Pets / TONARI と同じ並び
import AppKit
import ServiceManagement
import SpriteKit
import EventKit

let petHeight: CGFloat = 150                       // 画面上の高さ（pt）

// MARK: - アニメシート
struct Sheet {
    static let cellW = 192.0, cellH = 208.0
    let cols: Int                                  // 8、またはコマ補間つきの 16（元のコマ c は 2c 列目、2c+1 列目はその次とのあいだ）
    let rows: Int                                  // 9 行、または視線つきの 11 行（10・11 行目は 16 方向を見る絵）
    let width: Int, height: Int
    let mask: HitMask                              // クリック判定用（縦横半分・1 画素 1 ビット。HitMask.swift）。y=0 が画像の上端
    let frames: [[SKTexture]]                      // [行][コマ]。毎コマ作り直さないよう先に切り出す
    let footGap: [[CGFloat]]                       // [行][コマ] 足もと（絵のいちばん下）から枠の下端まで。枠の高さに対する割合
    let fromCache: Bool                            // 確認用：縮めた絵を、保存してあったものから読んだか
    let headGap: [[CGFloat]]                       // [行][コマ] 頭のてっぺん（いちばん上の不透明な画素）から枠の上端まで。枠の高さに対する割合（案 27）
    let headX: [[CGFloat]]                         // [行][コマ] 頭の左右の中心。枠の幅に対する割合（0.5 が中央）

    /// 表示する大きさまで縮めて持つ（2 倍シートを原寸で持つと数十 MB になる）。
    /// 縮めた絵は cache/sheets に保存しておき、次からはそれを読む（SheetCache.swift。合わなければ元の絵から作り直す）
    init?(url: URL, pointHeight: CGFloat, backingScale: CGFloat) {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        // 大きさを先に確かめる（信頼できないファイルで巨大な確保や行のずれを起こさない。絵はまだ読まない）
        guard let (iw, ih) = Self.pixelSize(src) else { return nil }
        guard let shape = CharacterNames.sheetShape(width: iw, height: ih) else { return nil }   // 1 倍・2 倍でなくても形が合えば読む（Characters.swift）
        cols = shape.cols; rows = shape.rows

        let cellH = Int((pointHeight * backingScale).rounded())
        let cellW = Int((Double(cellH) * Self.cellW / Self.cellH).rounded())
        width = cellW * cols; height = cellH * rows
        // 保存してあれば（検算が合えば）それを使う。元のファイルの情報が取れなければ保存は使わない
        var key: String?, meta: SheetMeta?
        if let o = SheetCache.source(of: url) {
            key = SheetCachePure.key(path: o.path, size: o.size, mtimeMs: o.mtimeMs, cellH: cellH)
            meta = SheetMeta(version: SheetCachePure.version, cols: cols, rows: rows, width: width, height: height,
                             cellW: cellW, cellH: cellH, srcPath: o.path, srcSize: o.size, srcMtimeMs: o.mtimeMs)
        }
        var small: CGImage?
        if let key, let meta { small = SheetCache.load(key: key, expect: meta) }
        fromCache = small != nil
        if small == nil {
            guard let img = CGImageSourceCreateImageAtIndex(src, 0, nil), img.width == iw, img.height == ih,
                  let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.interpolationQuality = .high
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: width, height: height))
            small = ctx.makeImage()
            if let key, let meta, let s = small { SheetCache.store(s, key: key, meta: meta) }
        }
        guard let small else { return nil }
        let a = alphaMap(small)                    // 縮める前の判定（足もとの高さを求めるのに使い、このあと手放す）
        mask = HitMask(alpha: a, width: width, height: height)

        let tex = SKTexture(cgImage: small)
        let w = 1.0 / Double(cols), h = 1.0 / Double(rows)
        let cs = cols, rs = rows, W = width
        // SpriteKit のテクスチャ座標は左下が原点。上から r 行目を下から数え直す
        frames = (0..<rs).map { r in
            (0..<cs).map { c in
                let t = SKTexture(rect: CGRect(x: Double(c) * w, y: 1 - Double(r + 1) * h, width: w, height: h), in: tex)
                t.filteringMode = .linear
                return t
            }
        }
        // 足もとの高さ：コマの下端から上へ、不透明な画素が出てくる行を探す
        footGap = (0..<rs).map { r in
            (0..<cs).map { c in
                for k in 0..<cellH {
                    let y = (r + 1) * cellH - 1 - k
                    let row = y * W + c * cellW
                    if (0..<cellW).contains(where: { a[row + $0] > 40 }) { return CGFloat(k) / CGFloat(cellH) }
                }
                return 0
            }
        }
        // 頭の位置：コマの上端から、不透明な画素が出てくる行を探す（足もとと逆向き。Season.swift の HeadPure）
        let heads = (0..<rs).map { r in
            (0..<cs).map { c in HeadPure.measure(alpha: a, width: W, x0: c * cellW, y0: r * cellH, cellW: cellW, cellH: cellH) }
        }
        headGap = heads.map { $0.map { CGFloat($0.gap) } }
        headX = heads.map { $0.map { CGFloat($0.x) } }
    }

    /// 絵の大きさ（px）。絵そのものは読まない。取れなければ読んで確かめる
    private static func pixelSize(_ src: CGImageSource) -> (Int, Int)? {
        if let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
           let w = (p[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue, let h = (p[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
           w > 0, h > 0 { return (w, h) }
        guard let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        return (img.width, img.height)
    }

    /// そのコマのその位置が不透明か（u, v は 0〜1、左上原点）
    func opaque(row r: Int, col c: Int, u: Double, v: Double) -> Bool {
        guard (0..<1).contains(u), (0..<1).contains(v) else { return false }
        let x = Int((Double(c) + u) * Double(width) / Double(cols))
        let y = Int((Double(r) + v) * Double(height) / Double(rows))
        guard x < width, y < height else { return false }
        return mask.hit(x: x, y: y)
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

// MARK: - 動き（行の順はシートと同じ。各コマの長さは秒）
enum Motion: CaseIterable {
    case idle, right, left, waving, jumping, failed, waiting, work, review
    var row: Int { Motion.allCases.firstIndex(of: self)! }
    var frames: [Double] {
        switch self {
        case .idle: return [0.28, 0.11, 0.11, 0.14, 0.14, 0.32]
        case .right, .left: return Array(repeating: 0.078, count: 8)
        case .waving: return [0.13, 0.13, 0.13, 0.17]
        case .jumping: return [0.11, 0.09, 0.17, 0.09, 0.15]
        case .failed: return Array(repeating: 0.17, count: 7) + [0.3]
        case .waiting, .work, .review: return Array(repeating: 0.15, count: 6)
        }
    }
    var walking: Bool { self == .right || self == .left }
    /// 常態の動き（呼吸のゆらぎ・コマの長さのゆらぎを入れる）
    var calm: Bool { self == .idle || self == .waiting || self == .work || self == .review }
}

// MARK: - キャラ
final class PetScene: SKScene {
    private(set) var sheet: Sheet
    let petSize: CGSize
    let pet = SKNode()                             // キャラ一式。足もと中央が原点（App が置き場所を決める）
    let body = SKSpriteNode()
    private let ghost = SKSpriteNode()             // 動きの切り替えで前の絵を少しだけ重ねる
    var ghostAlpha: CGFloat { ghost.alpha }
    let shadow: SKShapeNode
    let ambientRing = AmbientRingNode()
    private let zzz = SKLabelNode(text: "z")
    private(set) var motion = Motion.idle
    private(set) var col = 0
    /// 何もしていないときに戻る動き（Claude Code が作業中なら work など。App.updateRest が決める）
    private(set) var rest = Motion.idle
    private var oneShot = false                    // 回数つきで再生中（終わると rest に戻る）
    private var shown = (row: 0, col: 0)           // いま貼っている絵（クリック判定はこれで見る）
    /// 視線（0=真上から時計回りに 16 方向）。11 行シートの idle のときだけ 10・11 行目の絵に差し替える
    var gaze: Int? { didSet { if gaze != oldValue { show(motion, col) } } }
    /// 地面からの高さ（跳んでいる・落ちている間）。影を小さく薄くする
    var airHeight: CGFloat = 0 { didSet { if airHeight != oldValue { updateShadow() } } }
    /// 歩きのコマ送りの速さ（移動の速さに合わせて、足が滑って見えないようにする）
    /// 歩き（回数なし）のコマ送りは SKAction でなく update で自前に進める。
    /// 走っているアクションの speed を途中で変えると SpriteKit ではアクションが止まる（2026-12 実測・最小再現あり）
    var walkRate: CGFloat = 1
    private var walkPhase = 0.0, walkLast: TimeInterval?
    private var manualWalk = false
    private let animator = SKNode()                // コマ送りのアクションだけを走らせるノード
    private(set) var sleeping = false
    var shadowOn = true { didSet { updateShadow() } }
    var onFrame: ((TimeInterval) -> Void)?
    var onShown: ((Int, Int) -> Void)?             // 絵（行・列）を貼り替えたとき（頭の小物の位置合わせ。案 27）
    var still = false                              // 動きを減らす（呼吸・つぶす演出を止める）
    // 描かない間も次に描く時刻が分かるようにするための部品（IdlePause.swift。petIdlePause がオン（既定）のときだけ使う）
    var timeDriven = false                         // 待機などのループを SKAction でなく時刻で進める
    var quantizeBreath = false                     // 呼吸を 1 画素ずつの段階に丸める
    var onWake: (() -> Void)?                      // 見た目が変わりうるときに呼ぶ（止まっている描画を起こす）
    var onFrameEnd: (() -> Void)?                  // 1 回描いた最後に呼ぶ（止めてよいか決める）
    var gazeEasing = false                         // 目で追う（9 行の絵のかたむけ）の最中
    private(set) var manualCalm = false
    private var calmSteps: [(col: Int, dur: Double)] = [], calmDurs: [Double] = [], calmIndex = 0, calmNext = 0.0
    var calmDeadline: Double? { manualCalm && !sleeping ? calmNext : nil }
    /// 体をつぶす・前の絵を重ねる・z が浮かぶ・回数つきの動きなど、SKAction が動いている最中か
    var hasActiveActions: Bool { oneShot || (animator.hasActions() && !manualCalm) || body.hasActions() || ghost.hasActions() || zzz.hasActions() }
    /// 省エネ中：16 コマの絵でも、偶数列だけ（元のコマを元の長さで）使う。絵は読み直さず、次の動きの再生から切り替わる
    var thin = false

    init(sheet: Sheet, size: CGSize) {
        self.sheet = sheet
        petSize = size
        shadow = SKShapeNode(ellipseOf: CGSize(width: size.width * 0.5, height: 9))
        super.init(size: size)
        backgroundColor = .clear
        scaleMode = .resizeFill
        anchorPoint = .zero
        pet.position = CGPoint(x: size.width / 2, y: 0)
        addChild(pet)
        addChild(animator)
        shadow.fillColor = .black; shadow.strokeColor = .clear; shadow.zPosition = -1
        pet.addChild(shadow)
        pet.addChild(ambientRing)
        for s in [body, ghost] {
            s.anchorPoint = CGPoint(x: 0.5, y: 0)      // 足もとを支点に（つぶす演出が自然になる）
            s.size = size
            pet.addChild(s)
        }
        ghost.zPosition = 1; ghost.alpha = 0
        body.texture = sheet.frames[0][0]
        zzz.fontName = "HelveticaNeue-Bold"; zzz.fontSize = 18; zzz.fontColor = .systemBlue
        zzz.position = CGPoint(x: size.width * 0.28, y: size.height * 0.78); zzz.alpha = 0; zzz.zPosition = 2
        pet.addChild(zzz)
        play(.idle)
        updateShadow()
    }
    required init?(coder: NSCoder) { fatalError() }

    /// 絵を差し替える（キャラの切り替え）。大きさは同じ
    func replaceSheet(_ s: Sheet) {
        sheet = s
        col = 0; shown = (0, 0)                    // 列の数が違うシートでも、古い列番号を使わない
        gaze = nil
        body.zRotation = 0                         // 9 行シートの「かたむけ」を残さない
        play(oneShot || motion.calm ? rest : motion)
    }

    /// 元のコマ番号と長さ → このシートの列と長さ（16 列なら、あいだのコマを半分ずつ挟む）
    func steps(_ m: Motion) -> [(col: Int, dur: Double)] {
        let f = m.frames
        if sheet.cols == 16 && !thin { return f.enumerated().flatMap { [(2 * $0.offset, $0.element / 2), (2 * $0.offset + 1, $0.element / 2)] } }
        return f.enumerated().map { ($0.offset * (sheet.cols / 8), $0.element) }       // 16 列でも省エネ中は偶数列だけ
    }

    /// コマごとに長さが違うので animate(with:) ではなく「貼る→待つ」を並べる
    func play(_ m: Motion, loops: Int = 0, then: Motion? = nil) {
        let changed = m != motion
        if sleeping { setSleeping(false, replay: false) }
        if changed, let t = body.texture {             // 前の絵を一瞬重ねて、パッと切り替わらないようにする
            ghost.texture = t
            ghost.xScale = body.xScale; ghost.yScale = body.yScale; ghost.zRotation = body.zRotation
            ghost.removeAllActions(); ghost.alpha = 0.9
            ghost.run(.fadeOut(withDuration: 0.09))
        }
        motion = m
        oneShot = loops > 0
        animator.removeAction(forKey: "anim")
        manualWalk = m.walking && loops == 0
        manualCalm = false
        if manualWalk { walkPhase = 0; walkLast = nil; show(m, steps(m)[0].col); if changed { squash() }; onWake?(); return }
        // 常態の動きはコマの長さを少しゆらす（同じループの繰り返しに見えないように）
        let jitter = m.calm && loops == 0
        if jitter && timeDriven {                  // 時刻で進める（次に替わる時刻が分かるので、描かない間も待てる）
            manualCalm = true
            calmSteps = steps(m); calmDurs = calmSteps.map { $0.dur }; calmIndex = 0
            show(m, calmSteps[0].col)
            calmNext = CACurrentMediaTime() + IdlePure.jittered(calmSteps[0].dur, unit: .random(in: 0..<1))
            if changed { squash() }
            onWake?()
            return
        }
        let seq = steps(m).flatMap { (c, d) -> [SKAction] in
            [.run { [weak self] in self?.show(m, c) },
             jitter ? .wait(forDuration: d, withRange: d * 0.35) : .wait(forDuration: d)]
        }
        let once = SKAction.sequence(seq)
        let action: SKAction
        if loops > 0 {
            action = .sequence([.repeat(once, count: loops), .run { [weak self] in
                guard let self else { return }
                self.play(then ?? self.rest)
            }])
        } else {
            action = .repeatForever(once)
        }
        animator.run(action, withKey: "anim")
        if changed { squash() }
        onWake?()
    }

    /// 進め方（SKAction か時刻か）が変わったとき、いまの待機ループを新しい進め方で作り直す
    func adoptDriving() {
        guard !sleeping, !oneShot, !manualWalk, motion.calm, timeDriven != manualCalm else { return }
        play(motion)
    }

    private func show(_ m: Motion, _ c: Int) {
        col = c
        if m == .idle, let g = gaze, sheet.rows >= 11 {
            shown = (9 + g / 8, (g % 8) * (sheet.cols / 8))
        } else { shown = (m.row, c) }
        body.texture = sheet.frames[shown.row][shown.col]
        updateShadow()
        onShown?(shown.row, shown.col)
        onWake?()
    }

    /// 頭の位置（pet の座標。足もと中央が原点）。x は頭の中心、y は頭のてっぺん。row・col を省けば、いま貼っている絵（案 27）
    func headPoint(row: Int? = nil, col: Int? = nil) -> CGPoint {
        let r = min(max(row ?? shown.row, 0), sheet.rows - 1), c = min(max(col ?? shown.col, 0), sheet.cols - 1)
        return CGPoint(x: (sheet.headX[r][c] - 0.5) * petSize.width, y: (1 - sheet.headGap[r][c]) * petSize.height)
    }

    /// 戻り先の動きを変える。いま戻り先を見せているときだけ、すぐ切り替える（手を振っている途中などは邪魔しない）
    func setRest(_ m: Motion) {
        guard m != rest else { return }
        let showingRest = motion == rest && !oneShot
        rest = m
        if showingRest && !sleeping { play(m) }
    }

    /// 眠る（まばたきのコマで止め、ゆっくり呼吸して z を浮かべる）。play を呼ぶと自然に起きる
    func setSleeping(_ on: Bool, replay: Bool = true) {
        guard on != sleeping else { return }
        sleeping = on
        zzz.removeAllActions()
        manualCalm = false
        onWake?()
        if on {
            animator.removeAction(forKey: "anim")
            let blink = min(3, Motion.idle.frames.count - 1) * (sheet.cols / 8)
            motion = .idle; oneShot = false
            shown = (Motion.idle.row, blink); col = blink
            body.texture = sheet.frames[shown.row][blink]
            let base = zzz.position
            zzz.run(.repeatForever(.sequence([
                .group([.fadeAlpha(to: 0.9, duration: 0.4), .moveBy(x: 6, y: 10, duration: 0.4)]),
                .group([.fadeAlpha(to: 0, duration: 1.4), .moveBy(x: 10, y: 18, duration: 1.4)]),
                .run { [weak self] in self?.zzz.position = base },
                .wait(forDuration: 0.6),
            ])))
        } else {
            zzz.alpha = 0
            if replay { play(rest) }
        }
    }

    func squash(_ k: CGFloat = 0.07) {
        guard !still else { return }
        onWake?()
        body.run(.sequence([
            .group([.scaleX(to: 1 + k, duration: 0.08), .scaleY(to: 1 - k * 1.2, duration: 0.08)]),
            .group([.scaleX(to: 1 - k * 0.5, duration: 0.12), .scaleY(to: 1 + k * 0.6, duration: 0.12)]),
            .group([.scaleX(to: 1, duration: 0.15), .scaleY(to: 1, duration: 0.15)]),
        ]), withKey: "squash")
    }

    /// 影：足が地面から離れるほど小さく薄く（跳ねの弧が読み取りやすくなる）
    private func updateShadow() {
        // 地面は idle の最初のコマの足もと。そこから足がどれだけ浮いているか
        let base = sheet.footGap[Motion.idle.row][0] * petSize.height
        let lift = max(0, sheet.footGap[shown.row][shown.col] * petSize.height - base) + max(0, airHeight)
        let k = max(0, 1 - lift / 110)
        shadow.position = CGPoint(x: 0, y: base + 2 - max(0, airHeight))
        shadow.setScale(0.55 + 0.45 * k)
        shadow.alpha = shadowOn ? 0.17 * k : 0
        ambientRing.position = shadow.position
        onWake?()
    }

    /// 足元のアンビエント進捗リングを更新する（ステップが変わったときだけ描き直す）
    func updateAmbientRing(_ snapshot: AmbientRingLogic.Snapshot?) {
        let rx = petSize.width * 0.30
        let ry: CGFloat = 6.5
        if ambientRing.apply(snapshot, radiusX: rx, radiusY: ry, reducedMotion: still) {
            ambientRing.position = shadow.position
            onWake?()
        }
    }

    /// 呼吸の振れ幅・周期・キャラの高さ（画素）。update と、次に段が変わる時刻の計算で同じ値を使う
    private var breathAmp: CGFloat { still ? 0 : sleeping ? 0.018 : (motion.calm ? 0.007 : 0) }
    private var breathPeriod: Double { sleeping ? 4.6 : 3.4 }
    private var breathHeightPx: Double { Double(petSize.height * pet.xScale) * Double(view?.window?.backingScaleFactor ?? 2) }
    /// 呼吸の段が次に変わる時刻（段に丸めていないときは nil）
    func breathNextChange(now: Double) -> Double? {
        quantizeBreath ? IdlePure.breathNextChange(after: now, amp: Double(breathAmp), period: breathPeriod, heightPx: breathHeightPx) : nil
    }

    /// 呼吸（常態のときだけ縦にごくわずか伸び縮み）。毎フレーム SKView から呼ばれる
    override func update(_ t: TimeInterval) {
        onFrame?(t)
        if manualCalm && !sleeping {
            let r = IdlePure.advance(index: calmIndex, next: calmNext, now: CACurrentMediaTime(), durs: calmDurs, rnd: { .random(in: 0..<1) })
            if r.advanced { calmIndex = r.index; calmNext = r.next; show(motion, calmSteps[calmIndex].col) }
        }
        if manualWalk {
            let dt = min(0.1, t - (walkLast ?? t)); walkLast = t
            let st = steps(motion), cycle = st.reduce(0) { $0 + $1.dur }
            walkPhase = (walkPhase + dt * Double(walkRate)).truncatingRemainder(dividingBy: cycle)
            var acc = 0.0, c = st[0].col
            for s in st { acc += s.dur; if walkPhase < acc { c = s.col; break } }
            if c != col { show(motion, c) }
        }
        let amp = breathAmp
        let period = breathPeriod
        let hp = breathHeightPx
        if quantizeBreath, hp > 0 {                // 1 画素ずつの段。段が変わる時刻だけ見た目が変わる
            let lv = IdlePure.breathLevel(t: CACurrentMediaTime(), amp: Double(amp), period: period, heightPx: hp)
            pet.yScale = pet.xScale * (1 + CGFloat(Double(lv) / hp))
        } else {
            pet.yScale = pet.xScale * (1 + amp * CGFloat(sin(t * 2 * .pi / period)))
        }
        onFrameEnd?()
    }

    /// キャラの左下を原点にした点が、いま表示中の絵の上か（つぶす演出の数 % のずれは無視）
    func hits(_ p: CGPoint) -> Bool {
        sheet.opaque(row: shown.row, col: shown.col, u: p.x / petSize.width, v: 1 - p.y / petSize.height)
    }
}

// MARK: - 窓（ふだんはキャラの大きさだけの透明パネル。「なめらか」モードでは画面全体を覆い、中でキャラだけ動かす）
final class PetPanel: NSPanel {
    init(size: CGSize) {
        super.init(contentRect: CGRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false                   // NSPanel の既定は true。メニューを開いた後に消えないように
        acceptsMouseMovedEvents = true              // 体の上のマウスの動きを受ける（止まっている間も。PetView の tracking area と合わせて）
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }
    override var canBecomeKey: Bool { false }       // 前のアプリからフォーカスを奪わない
    override func constrainFrameRect(_ r: NSRect, to s: NSScreen?) -> NSRect { r }   // メニューバーの下へ押し戻さない
}

final class PetView: SKView {
    var onDragStart: (() -> Void)?
    var onDragEnd: (() -> Void)?
    var onClick: (() -> Void)?
    var onDoubleClick: (() -> Void)?
    var onPress: (() -> Void)?                     // 長押し（動かさずに押し続けた）
    private var pressWork: DispatchWorkItem?
    private var longPressed = false
    var onMove: ((CGPoint) -> Void)?               // つかんで動かした先（キャラの左下・画面座標）
    var originNow: (() -> CGPoint)?                // いまのキャラの左下（画面座標）
    var onDrop: (([URL]) -> Void)?
    var onDropText: ((String) -> Void)?             // 文字のドロップ（案 16。ファイルが入っていないときだけ）
    var onDropTextTooLarge: (() -> Void)?           // 文字が大きすぎて読まずに断るとき（案 16）
    var onPointer: (() -> Void)?                    // 体の上でマウスが動いた・入った・出た（止まっている間も届く。perf-1）
    var menuProvider: (() -> NSMenu)?
    // クロックアクション（右ボタンを押したまま 8 方向。Clock.swift）。clockEnabled が false なら、右ボタンは今までどおり（押した瞬間にメニュー）
    var clockEnabled: (() -> Bool)?
    var clockInvertY: (() -> Bool)?                  // 2 本指スライドの上下を逆にする設定（clockInvertY）
    var onClockDown: ((CGPoint) -> Void)?
    var onClockMove: ((CGPoint) -> Void)?
    var onClockUp: ((CGPoint) -> ClockGesture.Out)?
    var onClockAbort: (() -> Void)?
    /// その合図（押す・動く・離す）が起きた位置（画面座標）。呼んだ瞬間のマウスの位置ではなく、イベントが持つ位置を使う
    /// （主スレッドが少し遅れても、離したあとに動いたマウスの位置で、別の方向を実行しない）。確認用に差し替えられる
    var clockPointer: (NSEvent) -> CGPoint = { e in e.window.map { $0.convertPoint(toScreen: e.locationInWindow) } ?? NSEvent.mouseLocation }
    var pressedButtons: () -> Int = { NSEvent.pressedMouseButtons }  // 確認用：押しているボタン（右は 2）
    var clockNow: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }      // 確認用：時計（取りこぼしの猶予を測る）
    private var rightUpSince: TimeInterval?                          // 右ボタンが離れているのを、最初に見た時刻（離す合図が少し遅れて届くことがあるので、すぐには取りこぼしと決めない）
    private(set) var rightPressed = false                            // 右ボタンを押している間（クリック透過を切り替えない）
    private(set) var trackpadClock = false                           // トラックパッドの 2 本指スライド中（クリック透過を切り替えない）
    private var trackpadOrigin = CGPoint.zero
    private var trackpadOffset = CGVector.zero
    private(set) var dragging = false
    private(set) var pressed = false               // このキャラを押している間（クリック透過を切り替えない）
    private var grab = CGPoint.zero, start: CGPoint = .zero

    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }   // 非アクティブでも最初のクリックを受ける
    override func mouseDown(with e: NSEvent) {
        let m = NSEvent.mouseLocation, o = originNow?() ?? .zero
        grab = CGPoint(x: m.x - o.x, y: m.y - o.y); start = m; dragging = false; pressed = true; longPressed = false
        pressWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self, self.pressed, !self.dragging else { return }
            self.longPressed = true; self.onPress?()
        }
        pressWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + MotionPure.longPress, execute: w)
    }
    override func mouseDragged(with e: NSEvent) {
        guard pressed else { return }
        let m = NSEvent.mouseLocation
        if !dragging {
            guard hypot(m.x - start.x, m.y - start.y) > 4 else { return }   // 手ぶれはクリックとして扱う
            pressWork?.cancel()
            guard !longPressed else { return }     // 長押しのあとは動かさない
            dragging = true; onDragStart?()
        }
        onMove?(CGPoint(x: m.x - grab.x, y: m.y - grab.y))
    }
    override func mouseUp(with e: NSEvent) {
        let was = pressed
        pressed = false
pressWork?.cancel()
        let long = longPressed; longPressed = false
        if dragging { dragging = false; onDragEnd?() }
        else if was && !long { if e.clickCount >= 2 { onDoubleClick?() } else { onClick?() } }
    }
    /// mouseUp が届かなかったとき（ほかの窓に取られたなど）に、押している扱いを解く
    func releaseIfUp() {
        if rightPressed {
            if pressedButtons() & 2 == 0 {
                // ボタンは離れている。ただし、離す合図（rightMouseUp）が、まだ順番待ちで、少し遅れて届くことがある。
                // すぐに取りこぼしと決めると、そのあとに届いた合図が捨てられ、メニューも実行も出ない。しばらく待っても来なければ、取りこぼしとする
                let t = clockNow()
                if rightUpSince == nil { rightUpSince = t }
                if t - (rightUpSince ?? t) >= ClockLogic.releaseGrace { rightPressed = false; rightUpSince = nil; onClockAbort?() }   // 離す合図を取りこぼした（実行もメニューもしない）
            } else { rightUpSince = nil }
        }
        guard pressed, pressedButtons() & 1 == 0 else { return }          // 左ボタンも、右ボタンと同じ差し替え口を通す（既定は本物の状態。確認用アプリが左ボタンを押している扱いを保てる）
        pressed = false; pressWork?.cancel(); longPressed = false
        if dragging { dragging = false; onDragEnd?() }        // ドラッグの終わりも取りこぼしていたら、ここで放したことにする
    }
    override func rightMouseDown(with e: NSEvent) {
        // クロックがオフ、Control を押しながらのクリック、または左ボタンでキャラをつかんでいる間（押している・ドラッグ中）は、
        // 今までどおり押した瞬間にメニュー（つかんで動かしている最中に、右ボタンでダイヤルや実行が始まらないように）
        guard clockEnabled?() == true, !e.modifierFlags.contains(.control), !pressed, !dragging, onClockDown != nil else {
            if let m = menuProvider?() { NSMenu.popUpContextMenu(m, with: e, for: self) }
            return
        }
        rightPressed = true; rightUpSince = nil
        onClockDown?(clockPointer(e))
    }
    override func rightMouseDragged(with e: NSEvent) {
        guard rightPressed else { return }
        rightUpSince = nil
        onClockMove?(clockPointer(e))
    }
    override func rightMouseUp(with e: NSEvent) {
        guard rightPressed else { return }
        rightPressed = false; rightUpSince = nil
        // ほとんど動かさずに離した＝ふつうの右クリック。クロックが入っているときは、離したときにメニューを出す
        if onClockUp?(clockPointer(e)) == .menu, let m = menuProvider?() { m.popUp(positioning: nil, at: convert(e.locationInWindow, from: nil), in: self) }
    }
    override func scrollWheel(with e: NSEvent) {
        // トラックパッドの 2 本指スライド（精密スクロール・慣性除く）でもクロックアクションを動かせるようにする
        guard e.hasPreciseScrollingDeltas, e.momentumPhase == [] else { return }
        guard clockEnabled?() == true, !pressed, !dragging, !rightPressed, onClockDown != nil else { return }
        switch e.phase {
        case .began:
            trackpadClock = true
            trackpadOrigin = NSEvent.mouseLocation
            trackpadOffset = .zero
            onClockDown?(trackpadOrigin)
            if e.scrollingDeltaX != 0 || e.scrollingDeltaY != 0 {
                let d = ClockTrackpad.fingerDelta(deltaX: e.scrollingDeltaX, deltaY: e.scrollingDeltaY, inverted: e.isDirectionInvertedFromDevice, invertY: clockInvertY?() ?? false)
                trackpadOffset = ClockTrackpad.accumulate(trackpadOffset, add: d)
                onClockMove?(CGPoint(x: trackpadOrigin.x + trackpadOffset.dx, y: trackpadOrigin.y + trackpadOffset.dy))
            }
        case .changed:
            if !trackpadClock {
                trackpadClock = true
                trackpadOrigin = NSEvent.mouseLocation
                trackpadOffset = .zero
                onClockDown?(trackpadOrigin)
            }
            let d = ClockTrackpad.fingerDelta(deltaX: e.scrollingDeltaX, deltaY: e.scrollingDeltaY, inverted: e.isDirectionInvertedFromDevice, invertY: clockInvertY?() ?? false)
            trackpadOffset = ClockTrackpad.accumulate(trackpadOffset, add: d)
            onClockMove?(CGPoint(x: trackpadOrigin.x + trackpadOffset.dx, y: trackpadOrigin.y + trackpadOffset.dy))
        case .ended:
            guard trackpadClock else { return }
            trackpadClock = false
            let endPt = CGPoint(x: trackpadOrigin.x + trackpadOffset.dx, y: trackpadOrigin.y + trackpadOffset.dy)
            trackpadOffset = .zero
            // 2 本指スライド終了時は、方向を選んでいれば実行・中央円内ならキャンセル（意図しないメニュー表示はしない）
            _ = onClockUp?(endPt)
        case .cancelled:
            guard trackpadClock else { return }
            trackpadClock = false
            trackpadOffset = .zero
            onClockAbort?()
        default:
            break
        }
    }

    // 体の上のマウスの動きを知る。描かないで待っている間は、描画のたびの確認が来ないので、窓が自分で受け取って IdleGovernor へ渡す
    // （他アプリ宛ての global 監視には、体の上＝ignoresMouseEvents が false の間は届かない）
    private var tracking: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let t = tracking { removeTrackingArea(t) }
        let t = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(t); tracking = t
    }
    override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); updateTrackingAreas() }   // AppKit 任せにせず、窓に入ったときに必ず入れる
    override func mouseMoved(with e: NSEvent) { onPointer?() }
    override func mouseEntered(with e: NSEvent) { onPointer?() }
    override func mouseExited(with e: NSEvent) { onPointer?() }

    // ファイルをキャラに落とす。ファイルが入っていないときだけ、文字として受ける（案 16）
    private func urls(_ s: NSDraggingInfo) -> [URL] {
        (s.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                          options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }
    private func hasText(_ s: NSDraggingInfo) -> Bool { onDropText != nil && s.draggingPasteboard.availableType(from: [.string]) != nil }
    override func draggingEntered(_ s: NSDraggingInfo) -> NSDragOperation { urls(s).isEmpty ? (hasText(s) ? .copy : []) : .copy }
    override func draggingUpdated(_ s: NSDraggingInfo) -> NSDragOperation { urls(s).isEmpty ? (hasText(s) ? .copy : []) : .copy }
    override func performDragOperation(_ s: NSDraggingInfo) -> Bool {
        let u = urls(s)
        if u.isEmpty {
            guard hasText(s), let d = s.draggingPasteboard.data(forType: .string) else { return false }
            // 大きさを先に見る：巨大な文字は String にせず（主スレッドで固まらないように）、断るだけにする（案 16）
            if TextDropLogic.dataTooLarge(bytes: d.count) {
                DispatchQueue.main.async { [weak self] in self?.onDropTextTooLarge?() }
                return true
            }
            guard let t = String(data: d, encoding: .utf8) ?? s.draggingPasteboard.string(forType: .string) else { return false }
            DispatchQueue.main.async { [weak self] in self?.onDropText?(t) }
            return true
        }
        DispatchQueue.main.async { [weak self] in self?.onDrop?(u) }   // ドラッグ元を待たせない（メニューは入れ子のループになる）
        return true
    }
}

/// 毎フレームの処理で進める動き（散歩・跳ぶ・落ちる）。p は 0〜1
struct Tween {
    var t0: TimeInterval?
    let dur: Double
    let step: (Double) -> Void
    let done: (() -> Void)?
}

/// 台形の速さ（加速 ta 秒 → 一定 → 減速 ta 秒）で距離 d を進むときの、時刻 t の位置と速さ
func trapezoid(t: Double, d: Double, vmax: Double, ta: Double) -> (s: Double, v: Double) {
    let T = d / vmax + ta, a = vmax / ta
    if t <= 0 { return (0, 0) }
    if t >= T { return (d, 0) }
    if t < ta { return (0.5 * a * t * t, a * t) }
    if t > T - ta { let r = T - t; return (d - 0.5 * a * r * r, a * r) }
    return (0.5 * a * ta * ta + vmax * (t - ta), vmax)
}

// MARK: - アプリ
final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    var panel: PetPanel!
    var view: PetView!
    var scene: PetScene!
    let bubble = BubblePanel()
    var lines = Lines(url: nil)
    var idleTimer: Timer?
    var chatTimer: Timer?
    var nextChat = Date()
    var item: NSStatusItem!
    let defaults = UserDefaults.standard
    var petSize = CGSize(width: (petHeight * 192 / 208).rounded(), height: petHeight)
    private var petOriginStore = CGPoint.zero      // 「なめらか」モードでのキャラの左下（画面座標）
    private var tweens: [String: Tween] = [:]
    private var frameHooks: [String: (TimeInterval) -> Void] = [:]
    private var lastFrameTime: TimeInterval?
    private(set) var frameCount = 0                // 確認用：描いたフレームの数
    // 追加機能（それぞれ別ファイル）。App を弱参照で持ち、App の口（speak・line・every・updateRest など）だけを使う
    lazy var signals = SignalCenter(app: self)     // Signals.swift  Claude Code・見張りコマンドからの合図
    lazy var pomodoro = Pomodoro(app: self)        // Pomodoro.swift
    lazy var macWatch = MacWatch(app: self)        // MacWatch.swift Mac の調子
    lazy var perch = Perch(app: self)              // Perch.swift    窓のふちに乗る
    lazy var memos = MemoBox(app: self)            // Memo.swift     メモを預ける
    lazy var keeps = KeepBox(app: self)            // Keep.swift     メモをキープする（最大7個・時刻なし）
    lazy var chat = Chat(app: self)                // Chat.swift     ローカル LLM と会話
    lazy var quiet = QuietMode(app: self)          // Quiet.swift    画面共有・フルスクリーン・集中モード中は黙る
    lazy var away = AwayWatch(app: self)           // Away.swift     離席したら眠る・戻ったらおかえり
    lazy var drop = DropBox(app: self)             // Drop.swift     ファイルをキャラに落とす
    lazy var autoWatch = AutoWatch(app: self)      // AutoWatch.swift 重い処理を自動で見張る
    lazy var stats = DailyStats(app: self)         // Stats.swift    今日の記録
    lazy var calendar = CalendarWatch(app: self)   // CalendarWatch.swift 次の予定
    lazy var shelf = CharacterShelf(app: self)     // Characters.swift キャラの切り替え
    lazy var mo = MotionKit(app: self)             // Motion.swift   大きさ・透明度・隠す・回避・頭なで など
    // ==== 30 案の追加。各レーンは自分の印の直後にだけ行を足す ====
    // LANE-PROPS: perf
    lazy var idle = IdleGovernor(app: self)        // IdlePause.swift 止まっている間は描かない（petIdlePause）
    //
    // LANE-PROPS: guard
    lazy var awake = AwakeBox(app: self)           // Awake.swift    見張り中は Mac を眠らせない
    lazy var netWatch = NetWatch(app: self)        // Net.swift      ネットの切断と復帰
    lazy var charger = ChargerWatch(app: self)     // Charger.swift  充電器の抜き差し
    lazy var downloads = DownloadWatch(app: self)  // Downloads.swift ダウンロードが終わったら知らせる（既定オフ）
    //
    // LANE-PROPS: assist
    lazy var morning = MorningBox(app: self)   // Morning.swift 案20 朝のひとこと
    lazy var bubbleActions = BubbleActions(app: self)   // BubbleActions.swift 案15 吹き出しの下のボタン
    lazy var launcher = LauncherBox(app: self)   // Launcher.swift 案17 よく使うもの
    //
    // LANE-PROPS: bond
    lazy var bond = BondBox(app: self)             // BondBox.swift  一緒にいた日数となかよし度
    //
    // LANE-PROPS: fx
    lazy var fx = EffectsBox(app: self)            // Effects.swift  案 21・22・26 ハート・マーク・紙吹雪（飾りの層）
    lazy var season = SeasonBox(app: self)         // Season.swift   案 27 季節の小物（サンタ帽・しめ飾り・桜）
    lazy var music = MusicBox(app: self)           // Music.swift    案 25 音楽が鳴ると揺れる
    lazy var faces = FaceBox(app: self)            // Faces.swift    案 30 照れ・びっくり
    //
    // LANE-PROPS: touch
    lazy var textDrop = TextDropBox(app: self)     // TextDrop.swift 案16 文字をキャラに落としてキープ
    lazy var hover = HoverBox(app: self)           // Hover.swift    案19 のせるだけで今日の様子
    lazy var toss = TossBox(app: self)             // Toss.swift     案24 持ち上げるとぶらぶら・投げられる
    lazy var peek = PeekBox(app: self)             // Peek.swift     案23 画面のはしでひょっこり
    //
    // LANE-PROPS: clock
    lazy var meltypeBridge = MeltypeBridgeBox(app: self) // MeltypeBridge.swift Meltype for Mac 双方向連携ブリッジ
    lazy var meltypeLink = MeltypeLinkBox(app: self)   // MeltypeLink.swift Meltype が動いていない間は隠れる（既定オフ）
    lazy var typeFollow = TypeFollowBox(app: self)     // TypeFollow.swift 文字を打つとき、入力欄のそばへ行く（既定オフ）
    lazy var cursorFollow = CursorFollowBox(app: self) // CursorFollow.swift カーソルについていく（右下に待機・既定オフ）
    lazy var clockAction = ClockBox(app: self)     // Clock.swift    右ボタンを押したまま 8 方向（クロックアクション。既定オフ。名前を clock にすると、標準の clock() を隠してしまう）
    lazy var inputMode = InputModeBadgeBox(app: self)  // InputModeBadge.swift 入力モード（あ / A / Meltype）アンビエント表示
    lazy var pocket = PocketBox(app: self)             // Pocket.swift   キャラのポケット（一時ファイル預かり & ドラッグアウト）
    lazy var localOCR = LocalOCRBox(app: self)         // LocalOCR.swift 完全ローカル Apple Vision OCR
    lazy var sessionDots = SessionDotsBox(app: self)   // SessionDots.swift 複数セッションの頭上マルチドット
    lazy var aiHistory = AIHistoryBox(app: self)       // AIHistory.swift AI 返答全文履歴ビュー
    lazy var updater = Updater(app: self)              // Updater.swift   GitHub Releases の自動確認・安全な差し替え
    //
    var onStroke: (() -> Void)?                    // 頭なで・長押し（親が起動後にセット）
    var onPress: (() -> Void)?
    var gazeFar = true, gazeNoticeAt = Date.distantPast

    var gazeOn: Bool {
        get { mo.gazeOn }                          // 値で持っている（描くたびに設定を読まない）
        set { mo.setGaze(newValue) }
    }
    var chatty: Bool {
        get { defaults.object(forKey: "chatty") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "chatty") }
    }
    /// 「なめらか」モード：画面全体の透明な窓の中でキャラだけを動かす（窓を動かさない）。GPU を少し多く使う
    var overlay: Bool {
        get { defaults.object(forKey: "overlay") as? Bool ?? false }
        set { defaults.set(newValue, forKey: "overlay") }
    }
    /// ログイン項目は .app から起動したときだけ扱える（裸の実行ファイルでは登録先がない）
    var inBundle: Bool { Bundle.main.bundleURL.pathExtension == "app" }
    /// 登録するのは「入れた場所」の app だけ。build/ の app を登録すると、作り直したときに壊れる
    var installed: Bool {
        let dir = Bundle.main.bundleURL.deletingLastPathComponent().standardizedFileURL.path
        return inBundle && [NSHomeDirectory() + "/Applications", "/Applications"].contains(dir)
    }

    // MARK: キャラの位置（どの機能もここを通す。窓を直接動かさない）
    var petOrigin: CGPoint { overlay ? petOriginStore : (panel?.frame.origin ?? .zero) }
    var petFrame: CGRect { CGRect(origin: petOrigin, size: petSize) }
    /// キャラの実際の頭頂 Y 座標（画面座標）。シートの透明余白（headGap）と現在の大きさ（petScale）を反映する
    var petHeadTopY: CGFloat {
        guard let scene else { return petFrame.minY + petFrame.height * InputModeLogic.defaultHeadRatio }
        let hp = scene.headPoint()
        let ratio = min(max(hp.y / max(1, scene.petSize.height), 0.55), 0.96)
        return petFrame.minY + petFrame.height * ratio
    }
    /// キャラがいま居る画面（中心が入っている画面。どこにも入っていなければいちばん近い画面）
    var petScreen: NSScreen? {
        let c = CGPoint(x: petFrame.midX, y: petFrame.midY)
        return NSScreen.screens.first { $0.frame.contains(c) }
            ?? NSScreen.screens.min { dist($0.frame, c) < dist($1.frame, c) }
    }
    private func dist(_ r: CGRect, _ p: CGPoint) -> CGFloat {
        hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY))
    }

    func movePet(to o: CGPoint) {
        guard let panel else { return }
        if !overlay {
            if panel.frame.origin != o {
                panel.setFrameOrigin(o)
                idle.wake()
                let f = petFrame
                inputMode.follow(f); pocket.follow(f); sessionDots.follow(f)
            }
            return
        }
        petOriginStore = o
        // 画面をまたいだら、覆う画面を移す
        let c = CGPoint(x: o.x + petSize.width / 2, y: o.y + petSize.height / 2)
        if !panel.frame.contains(c), let s = NSScreen.screens.first(where: { $0.frame.contains(c) }) {
            panel.setFrame(s.frame, display: true)
        }
        placePetNode()
        let f = petFrame
        inputMode.follow(f); pocket.follow(f); sessionDots.follow(f)
    }

    private func placePetNode() {
        guard let scene, let panel else { return }
        scene.pet.position = overlay
            ? CGPoint(x: petOriginStore.x - panel.frame.minX + petSize.width / 2, y: petOriginStore.y - panel.frame.minY)
            : CGPoint(x: petSize.width / 2, y: 0)
    }

    /// 窓の形を今のモードに合わせる（切り替えのときと起動時）
    func applyStage(origin o: CGPoint) {
        petOriginStore = o
        idle.wake()
        if overlay {
            let c = CGPoint(x: o.x + petSize.width / 2, y: o.y + petSize.height / 2)
            let s = NSScreen.screens.first { $0.frame.contains(c) } ?? petScreen ?? NSScreen.screens.first
            panel.setFrame(s?.frame ?? CGRect(origin: o, size: petSize), display: true)
        } else {
            panel.setFrame(CGRect(origin: o, size: petSize), display: true)
        }
        view.frame = CGRect(origin: .zero, size: panel.frame.size)
        placePetNode()
    }

    // MARK: 毎フレームの動き（画面の描き換えに合わせて進める）
    func animate(_ key: String, duration: Double, step: @escaping (Double) -> Void, done: (() -> Void)? = nil) {
        idle.wake()
        tweens[key] = Tween(t0: nil, dur: max(0.001, duration), step: step, done: done)
        updateRate()
        updateBackupClock()
    }
    func cancelAnimation(_ key: String) { tweens[key] = nil; updateRate(); updateBackupClock() }
    func isAnimating(_ key: String) -> Bool { tweens[key] != nil }
    var hasTweens: Bool { !tweens.isEmpty }
    var hasFrameHooks: Bool { !frameHooks.isEmpty }
    /// 毎フレーム呼ぶ処理を登録・解除（nil で解除）
    func onEachFrame(_ key: String, _ f: ((TimeInterval) -> Void)?) { frameHooks[key] = f; idle.wake(); updateBackupClock() }

    /// 動いている間だけ 60fps、止まっているときは 30fps（電池のため）
    func updateRate() {
        guard let view else { return }
        let want = MotionPure.fps(active: !tweens.isEmpty || view.dragging || cursorFollow.moving, eco: mo.eco)
        if view.preferredFramesPerSecond != want { view.preferredFramesPerSecond = want }
    }

    /// 描画が止まっている間（画面ロック・ディスプレイのスリープ・窓が隠れたとき）も、動き・窓の追従・クリック判定を進める予備
    private var backupTimer: Timer?
    private var backupInterval: TimeInterval = 0
    private func startBackupClock() {
        backupTimer?.invalidate(); backupTimer = nil; backupInterval = 0
        scheduleBackupClock(interval: desiredBackupInterval())
    }
    private func desiredBackupInterval() -> TimeInterval {
        IdlePure.backupInterval(paused: idle.paused, concealed: mo.concealed,
                                hasTweens: !tweens.isEmpty, hasHooks: !frameHooks.isEmpty,
                                pressed: view?.pressed == true, kickPending: idle.kickPending)
    }
    func updateBackupClock() {
        guard backupTimer != nil else { return }
        let want = desiredBackupInterval()
        guard abs(want - backupInterval) > 1e-6 else { return }
        scheduleBackupClock(interval: want)
    }
    private func scheduleBackupClock(interval: TimeInterval) {
        backupTimer?.invalidate()
        backupInterval = interval
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.backupTick() }
        t.tolerance = interval >= IdlePure.backupSlowInterval ? 0.1 : 0.02
        RunLoop.main.add(t, forMode: .common)
        backupTimer = t
    }
    private func backupTick() {
        updateBackupClock()
        guard let last = lastFrameTime else { return }
        guard CACurrentMediaTime() - last > 0.25 else { return }
        if idle.paused { idle.watchdog(); return }      // 描かずに待っている最中（起こす時刻を過ぎても止まったままなら起こす）
        let dark = mo.concealed || CGDisplayIsAsleep(CGMainDisplayID()) != 0
        if !dark || idle.kickPending { idle.renderWatchdog() }   // 止めていないのに描かれない（SpriteKit が戻らない）なら立て直す。止めた分は暗くても戻す
        if tweens.isEmpty && frameHooks.isEmpty && view?.pressed != true, dark { return }
        frame(CACurrentMediaTime())
    }

    /// t は使わず、いつも CACurrentMediaTime で進める（描画からでも予備のタイマーからでも同じ時計）
    private func frame(_ ignored: TimeInterval) {
        let t = CACurrentMediaTime()
        let dt = min(0.1, t - (lastFrameTime ?? t)); lastFrameTime = t
        frameCount += 1
        mo.syncIfNeeded()                          // どこかで設定が書かれていたら 1 回だけ読み直す
        for f in Array(frameHooks.values) { f(t) }
        for k in Array(tweens.keys) {
            guard var tw = tweens[k] else { continue }
            if tw.t0 == nil { tw.t0 = t; tweens[k] = tw }
            let p = min(1, (t - tw.t0!) / tw.dur)
            tw.step(p)
            guard tweens[k] != nil, p >= 1 else { continue }   // step の中で止められたら done は呼ばない
            tweens[k] = nil
            tw.done?()
        }
        updateRate()
        bubble.follow(petFrame)
        inputMode.follow(petFrame)
        pocket.follow(petFrame)
        sessionDots.follow(petFrame)
        mo.tick(dt)
        gazeTick(dt)
        hitTest()
        touchTick(dt)                              // 案 19・23：ホバーの吹き出し・画面のはしでひょっこり（Touch.swift）
        cursorFollow.tick()                        // カーソルについていく（右下に待機）
    }

    /// 透明な所はクリックを下のアプリへ通す。強い権限は不要（マウス位置を読むだけ）
    func hitTest(at mouse: CGPoint? = nil) {
        guard let p = panel, let view else { return }
        // このキャラを押している間は切り替えない（途中で通すと mouseUp が届かず、つかんだままになる）
        view.releaseIfUp()
        if view.dragging || view.pressed || view.rightPressed || view.trackpadClock { return }       // 右ボタン・2 本指クロック中も同じ（途中で通すと、離す合図が届かない）
        if mo.pass { if !p.ignoresMouseEvents { p.ignoresMouseEvents = true }; return }   // クリック透過
        let m = mouse ?? NSEvent.mouseLocation, f = petFrame          // mouse は確認用（マウス位置を与えて試す）
        let k = petSize.height / petHeight
        let inside = f.contains(m) && scene.hits(CGPoint(x: (m.x - f.minX) / k, y: (m.y - f.minY) / k))
        if p.ignoresMouseEvents == inside { p.ignoresMouseEvents = !inside }
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        let args = Array(CommandLine.arguments.dropFirst())
        if args.first == "--login-status" {                 // 確認用：ログイン項目の状態を表示して終わる
            print(inBundle ? "\(SMAppService.mainApp.status.rawValue) (0=未登録 1=有効 2=承認待ち 3=見つからない)" : "not-in-bundle")
            exit(0)
        }
        // シートは 引数 → 選んだキャラ → .app の中、の順。台詞は .app の中（開発中は assets/）
        let bundled = Bundle.main.url(forResource: "sheet", withExtension: "webp")
        lines = Lines(url: Bundle.main.url(forResource: "lines", withExtension: "json")
                      ?? URL(fileURLWithPath: "assets/lines.json"))

        // NSScreen.main は「いまキーボードがある画面」。メニューバーのある画面（screens.first）に出す
        let screen = NSScreen.screens.first
        let scale = screen?.backingScaleFactor ?? 2
        let candidates = [args.first.map { URL(fileURLWithPath: $0) }, shelf.startURL(), bundled].compactMap { $0 }
        guard let sheet = candidates.lazy.compactMap({ Sheet(url: $0, pointHeight: petHeight, backingScale: scale) }).first else {
            fatal("キャラの絵（シート）を読めません。8列（または16列）×9行か11行、1536×1872・1536×2288 かその 2 倍の WebP が必要です。\n\(candidates.first?.path ?? "（.app の中に sheet.webp がありません）")")
        }
        panel = PetPanel(size: petSize)
        view = PetView(frame: CGRect(origin: .zero, size: petSize))
        view.autoresizingMask = [.width, .height]
        view.allowsTransparency = true
        view.ignoresSiblingOrder = true
        view.preferredFramesPerSecond = 30               // 動いている間だけ 60（updateRate）
        scene = PetScene(sheet: sheet, size: petSize)
        scene.onFrame = { [weak self] t in self?.frame(t) }
        scene.onFrameEnd = { [weak self] in self?.idle.frameEnd() }
        scene.onWake = { [weak self] in self?.idle.wake() }
        lastFrameTime = CACurrentMediaTime()
        startBackupClock()
        view.presentScene(scene)
        view.originNow = { [weak self] in self?.petOrigin ?? .zero }
        view.onMove = { [weak self] o in self?.movePet(to: o) }
        view.onClick = { [weak self] in self?.away.touched(); self?.scene.play(.waving, loops: 2); self?.say("click") }
        view.onDoubleClick = { [weak self] in self?.away.touched(); self?.openChat() }
        view.onPress = { [weak self] in self?.away.touched(); self?.scene.squash(0.06); self?.onPress?() }
        view.onDragStart = { [weak self] in
            guard let self else { return }
            self.away.touched(); self.perch.cancelFlight(); self.cursorFollow.cancel(); self.stopStroll(); self.scene.play(.jumping); self.updateRate()
            self.touchDragStart()                  // 案 24・23・19：傾き・待ちをやめる・ホバーを消す
        }
        view.onDragEnd = { [weak self] in
            guard let self else { return }
            self.cursorFollow.setAnchor()
            if self.touchDragEnd() { self.say("drag"); self.updateRate(); return }   // 案 24・23：投げた／はしでひょっこり（着地・保存はあちら）
            self.clampToScreen(); self.perch.afterDrop(); self.savePosition()
            self.scene.play(.jumping, loops: 1); self.say("drag"); self.updateRate()
        }
        view.onDrop = { [weak self] urls in self?.away.touched(); self?.drop.handle(urls) }
        view.registerForDraggedTypes([.fileURL, .string])         // 文字も受ける（案 16）
        view.menuProvider = { [weak self] in self?.makeMenu() ?? NSMenu() }
        view.clockEnabled = { [weak self] in self?.clockAction.enabled ?? false }            // クロックアクション（Clock.swift）
        view.clockInvertY = { [weak self] in self?.defaults.bool(forKey: "clockInvertY") ?? false }
        view.onClockDown = { [weak self] p in self?.away.touched(); self?.cursorFollow.cancel(resetAnchor: false); self?.stopStroll(); self?.clockAction.begin(at: p) }
        view.onClockMove = { [weak self] p in self?.clockAction.move(to: p) }
        view.onClockUp = { [weak self] p in self?.clockAction.end(at: p) ?? .none }
        view.onClockAbort = { [weak self] in self?.clockAction.abort() }
        panel.contentView = view
        applyStage(origin: restoredOrigin(default: screen))
        meltypeLink.start()                                        // Meltype と一緒に動く（オフのあいだは一覧を読まない）
        if !meltypeLink.away { panel.orderFrontRegardless() }

        typeFollow.start()                                         // 入力欄のそばへ行く（オフのあいだは何も読まない）
        idleTimer = every(4) { [weak self] in                      // ときどき歩く（頻度・性格は Motion.swift）
            guard let self, Double.random(in: 0..<1) < self.mo.strollChanceEvery4s else { return }
            self.stroll()
        }

        // ときどき話しかける（8〜15 分おき）。確認用に DESKPET_CHAT_SEC で間隔を縮められる
        let test = ProcessInfo.processInfo.environment["DESKPET_CHAT_SEC"].flatMap(Double.init).map { max(1, $0) }
        let gap: () -> TimeInterval = { test ?? self.mo.chatGap(.random(in: 480...900)) }
        nextChat = Date().addingTimeInterval(gap())
        chatTimer = every(min(test ?? 30, 30)) { [weak self] in
            guard let self, self.chatty, !self.view.dragging, Date() >= self.nextChat, !self.stats.typingBusy else { return }   // たくさん打っている間は見送る（案 13）
            self.nextChat = Date().addingTimeInterval(gap())
            if !self.bond.murmur() { self.say(Lines.partOfDay(), "idle") }                                               // なかよしの台詞を混ぜる（案 28）
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            if self?.morning.greet(.launch) == true { return }       // 案 20：その日はじめてなら朝のひとこと（二重には言わない）
            self?.say("hello_" + Lines.partOfDay())
        }

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        inbox.refreshIcon()
        item.menu = makeMenu()

        signals.start(); pomodoro.start(); macWatch.start(); memos.start()
        inputMode.start()
        meltypeBridge.start()
        keeps.onKeepsChanged = { [weak self] items in self?.meltypeBridge.syncKeeps(items) }
        keeps.prepareForPaste = { [weak self] completion in
            guard let self, self.meltypeBridge.isLive else { completion(); return }
            self.meltypeBridge.prepareForPaste(completion: completion)
        }
        meltypeBridge.syncKeeps(keeps.currentKeepsSnapshot())
        startDesktop()
        quiet.start(); away.start(); autoWatch.start(); stats.start(); calendar.start(); updater.start()
        // 画面の構成が変わったら（モニタの抜き差し）、画面の中へ戻す
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.screensChanged()
        }
        refreshAppearance()
        if ProcessInfo.processInfo.environment["DESKPET_TEST_MENU"] == "1" { startTestHook() }
    }

    /// キャラの絵を差し替える。読めなければ false（今の絵のまま）
    @discardableResult
    func reloadSheet(_ url: URL) -> Bool {
        let scale = petScreen?.backingScaleFactor ?? NSScreen.screens.first?.backingScaleFactor ?? 2
        guard let s = Sheet(url: url, pointHeight: petHeight, backingScale: scale) else { return false }
        scene.replaceSheet(s)
        return true
    }

    // MARK: 確認用（DESKPET_TEST_MENU=1 で起動したときだけ）。メニュー項目を名前の頭で押す・会話を送る
    func startTestHook() {
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(testHook(_:)),
            name: Notification.Name("jp.ryo.deskpet.test"), object: nil, suspensionBehavior: .deliverImmediately)
    }
    private func testLog(_ s: String) { FileHandle.standardError.write(Data(("test: " + s + "\n").utf8)) }
    @objc func testHook(_ n: Notification) {
        guard let cmd = n.userInfo?["item"] as? String else { return }
        if cmd.hasPrefix("chat:") { return } // テスト合図でクラウドを呼ばない
        if cmd.hasPrefix("drop:") { drop.handle([URL(fileURLWithPath: String(cmd.dropFirst(5)))]); return }
        if cmd == "perch-dump" {
            var out = "pet \(petFrame) visible \(petScreen?.visibleFrame ?? .zero)\n"
            for w in perch.windows() { out += "  \(w.id) \(w.frame) span \(String(describing: w.span))\n" }
            testLog(out); return
        }
        if cmd == "calendar" {
            testLog("calendar enabled=\(calendar.enabled) status=\(EKEventStore.authorizationStatus(for: .event).rawValue)（0=未決定 1=制限 2=拒否 3=許可 4=書き込みのみ）"); return
        }
        if cmd == "bubble" {
            let b = bubble.bubble
            testLog("bubble visible=\(bubble.isVisible) alpha=\(String(format: "%.2f", bubble.alphaValue)) frame=\(bubble.frame) "
                    + "shown=\(b.shownCount)/\(b.full.count) pop=\(b.layer?.animation(forKey: "pop") != nil) locked=\(bubble.locked) text=\(b.full.replacingOccurrences(of: "\n", with: "⏎"))")
            return
        }
        if cmd.hasPrefix("speak:") { speak(String(cmd.dropFirst(6))); return }
        if cmd.hasPrefix("speaklock:") { speak(String(cmd.dropFirst(10)), hold: 30, lock: true); return }
        if cmd.hasPrefix("play:") {
            if let m = Motion.allCases.first(where: { "\($0)" == String(cmd.dropFirst(5)) }) { scene.play(m, loops: 1) }
            testLog("ghost=\(String(format: "%.2f", scene.ghostAlpha))"); return
        }
        if cmd == "perch-jump" { testLog("perch-jump \(perch.tryJump())"); return }
        if cmd == "stroll" { stroll(force: true); testLog("stroll \(isAnimating("walk"))"); return }
        if cmd == "state" {
            testLog("motion=\(scene.motion) rest=\(scene.rest) sleeping=\(scene.sleeping) fps=\(view.preferredFramesPerSecond) "
                    + "pet=\(petFrame) panel=\(panel.frame) overlay=\(overlay) rot=\(scene.body.zRotation) "
                    + "frames=\(frameCount) quiet=\(quiet.holding)(\(quiet.reason ?? "-")) shadow=\(String(format: "%.3f", scene.shadow.alpha)) ghost=\(String(format: "%.2f", scene.ghostAlpha)) yScale=\(String(format: "%.4f", scene.pet.yScale)) asleep=\(away.asleep) cols=\(scene.sheet.cols)")
            return
        }
        func find(_ m: NSMenu) -> NSMenuItem? {
            for it in m.items {
                if it.title.hasPrefix(cmd), it.action != nil { return it }
                if let sub = it.submenu, let hit = find(sub) { return hit }
            }
            return nil
        }
        let menu = makeMenu()
        guard let it = find(menu), let action = it.action else {
            testLog("見つからない \(cmd) / " + menu.items.map(\.title).joined(separator: " | ")); return
        }
        testLog(it.title)
        NSApp.sendAction(action, to: it.target, from: it)
    }

    func applicationWillTerminate(_ n: Notification) { meltypeBridge.stop(); updater.stop(); if panel != nil { savePosition() } }

    func fatal(_ message: String) -> Never {
        FileHandle.standardError.write((message + "\n").data(using: .utf8)!)
        if inBundle {                                      // .app から起動したときは画面で知らせる
            NSApp.activate(ignoringOtherApps: true)
            let a = NSAlert(); a.messageText = "deskpet を起動できません"; a.informativeText = message; a.runModal()
        }
        exit(1)
    }

    /// 台詞を出す。おしゃべりを切っていても、クリックなど本人が触ったときの返事は出す。
    /// 黙っている間（画面共有など）と眠っている間は、ひとりごとは出さない
    func say(_ keys: String...) {
        let touched = keys.contains("click") || keys.contains("drag")
        guard chatty || touched, !quiet.holding, !mo.concealed, touched || !away.asleep,
              let text = (touched ? companion.greet(keys.first ?? "click") : keys.contains("idle") ? companion.greet("idle") : keys.first?.hasPrefix("hello_") == true ? companion.greet("start") : nil) ?? lines.pick(keys), panel != nil else { return }
        bubble.say(text, near: petFrame)
    }

    /// 機能からの知らせ。おしゃべりの設定に関係なく出す（本人が機能を入れたときだけ呼ばれる）
    /// lock: 出している間はほかの吹き出しで上書きさせない（メモの知らせ用）
    /// 黙っている間は預けておき、黙るのが終わったら QuietMode がまとめて出す
    func speak(_ text: String, hold: TimeInterval? = nil, lock: Bool = false, valid: (() -> Bool)? = nil) {
        guard !text.isEmpty, panel != nil else { return }
        inbox.record(text)
        presentNotice(text, hold:hold, lock:lock, valid: valid)
    }
    /// valid: 預かっている間に事情が変わったら、出す直前に捨てられる知らせ用（nil なら必ず出す。休憩の声かけ）
    func presentNotice(_ text:String, hold:TimeInterval? = nil, lock:Bool = false, valid: (() -> Bool)? = nil) {
        if mo.concealed { mo.keep(text, hold: hold, lock: lock, valid: valid); return }
        if quiet.holding { quiet.keep(text, hold: hold, lock: lock, valid: valid); return }
        if defaults.bool(forKey:"petChime") { NSSound(named:"Pop")?.play() }
        bubble.say(text, near: petFrame, hold: hold, lock: lock)
    }

    /// lines.json の key から 1 つ。無ければ fallback
    func line(_ key: String, _ fallback: String) -> String { lines.pick([key]) ?? fallback }

    /// 戻り先の動きを決め直す。考え中 > 確認待ち > 作業中（Claude Code・見張り・ポモドーロ） > ふだん
    func updateRest() {
        guard scene != nil else { return }
        let r: Motion = chat.busy ? .review
            : signals.hasWaiting ? .waiting
            : (signals.hasWork || pomodoro.isFocus) ? .work : .idle
        scene.setRest(r)
    }

    // MARK: 視線（マウスの方を見る）。11 行シートは視線の絵、9 行シートは体を少しかたむける
    func gazeTick(_ dt: TimeInterval, mouse: CGPoint? = nil) {
        guard let scene else { return }
        let f = petFrame, m = mouse ?? NSEvent.mouseLocation          // mouse は確認用（マウス位置を与えて試す）
        let head = CGPoint(x: f.midX, y: f.minY + f.height * 0.72)
        let dx = m.x - head.x, dy = m.y - head.y, dist = hypot(dx, dy)
        let active = gazeOn && !mo.reduced && scene.motion == .idle && !scene.sleeping && !view.dragging && !perch.inFlight
        let near = active && dist < 520 && dist > 30
        if scene.sheet.rows >= 11 {
            // 真上を 0 として時計回りに 16 方向
            let a = atan2(dx, dy)                               // 真上から時計回りの角度（-π〜π）
            scene.gaze = near ? (Int((a / (2 * .pi) * 16).rounded()) + 16) % 16 : nil
        } else {
            let target: CGFloat = near ? -max(-1, min(1, dx / 300)) * 0.07 : 0   // 最大 4 度ほど
            let cur = scene.body.zRotation
            let k = CGFloat(1 - pow(0.82, dt * 30))             // フレームの速さが変わっても同じ追い方
            if abs(target - cur) > 0.0005 { scene.body.zRotation = cur + (target - cur) * k; scene.gazeEasing = true; scene.onWake?() } else { scene.gazeEasing = false }
        }
        // 遠くから近づいてきたら、気づいて小さく弾む
        if dist > 400 { gazeFar = true }
        if near, dist < 140, gazeFar, Date() >= gazeNoticeAt {
            gazeFar = false; gazeNoticeAt = Date().addingTimeInterval(45); scene.squash(0.05)
        }
    }

    /// メニューを開いている間（.eventTracking）も止まらないよう .common に載せる
    func every(_ sec: TimeInterval, _ f: @escaping () -> Void) -> Timer {
        let t = Timer(timeInterval: sec, repeats: true) { _ in f() }
        t.tolerance = max(0.02, sec * 0.1)         // Mac がほかのタイマーとまとめて起こせるように、少しのずれを許す
        RunLoop.main.add(t, forMode: .common)
        return t
    }

    // MARK: メニュー（開くたびに作り直して、チェックの状態を最新にする）
    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        fill(menu)
        return menu
    }
    func menuNeedsUpdate(_ menu: NSMenu) { menu.removeAllItems(); fill(menu) }

    func fill(_ menu: NSMenu) { desktopMenu(menu) }
    lazy var studio = Studio(app:self)
    lazy var inbox = Inbox(app:self)
    lazy var companion = Companion(app:self)
    let petKeys = PetKeys()
    @objc func pauseTimer() { pomodoro.togglePause() }
    @objc func wave() { scene.play(.waving, loops: 2); say("click") }
    @objc func talk() { guard !mo.concealed, !quiet.holding else { return }; presentNotice(companion.greet("idle") ?? lines.pick([Lines.partOfDay(), "idle"]) ?? "……") }
    @objc func toggleChat() { chatty.toggle(); if !chatty { bubble.hide() } }
    @objc func openChat() { chat.open() }
    @objc func chatSettings() { chat.settings() }
    @objc func togglePomodoro() { if pomodoro.running { pomodoro.stop() } else { pomodoro.begin() } }
    /// ポモドーロ・5 分以内メモ・Meltype Zenzai モデル取得進捗を足元アンビエントリングへ反映する
    func refreshAmbientRing() {
        let f = pomodoro.progressFraction
        let snap = AmbientRingLogic.chooseActive(
            pomoWork: f.work,
            pomoRest: f.rest,
            nextMemoRemaining: memos.nextDueRemaining(),
            meltypeDownload: meltypeBridge.downloadProgress
        )
        scene?.updateAmbientRing(snap)
    }
    @objc func askMemo() { memos.ask() }
    @objc func askKeep() { keeps.ask() }
    @objc func toggleGaze() { gazeOn.toggle(); if !gazeOn { scene.gaze = nil; scene.body.zRotation = 0; scene.onWake?() } }
    @objc func togglePerch() { perch.enabled.toggle() }
    @objc func toggleMacWatch() { macWatch.enabled.toggle() }
    @objc func toggleSignals() { signals.enabled.toggle(); updateRest() }
    @objc func toggleAutoWatch() { autoWatch.enabled.toggle() }
    @objc func toggleQuiet() { quiet.enabled.toggle() }
    @objc func toggleAway() { away.enabled.toggle() }
    @objc func toggleCalendar() { calendar.enabled.toggle() }
    @objc func toggleOverlay() {
        let o = petOrigin
        overlay.toggle()
        applyStage(origin: o)
    }

    @objc func toggleLogin() {
        let svc = SMAppService.mainApp
        do {
            if svc.status == .enabled || svc.status == .requiresApproval {
                try svc.unregister()
            } else {
                try svc.register()
                if svc.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            let a = NSAlert()
            a.messageText = "ログイン時の起動を切り替えられませんでした"
            a.informativeText = error.localizedDescription
            a.runModal()
        }
    }

    // MARK: 位置（前回の場所に戻す。画面構成が変わって外に出るなら右下）
    func savePosition() {
        let o = typeFollow.originToSave(current: petOrigin)      // 入力欄のそばにいる間・跳んでいる最中は、戻る先を保存する
        defaults.set([o.x, o.y], forKey: "position")
    }
    func restoredOrigin(default screen: NSScreen?) -> CGPoint {
        if let p = defaults.array(forKey: "position") as? [Double], p.count == 2 {
            let f = CGRect(x: p[0], y: p[1], width: petSize.width, height: petSize.height)
            if NSScreen.screens.contains(where: { $0.visibleFrame.insetBy(dx: -1, dy: -1).contains(f) }) { return f.origin }
        }
        if let s = screen?.visibleFrame { return CGPoint(x: s.maxX - 260, y: s.minY) }
        return .zero
    }

    func clampToScreen() {
        guard let s = petScreen?.visibleFrame else { return }
        let f = petFrame
        // 画面のはしでひょっこり待っているあいだだけ、その側の外へのはみ出しを許す（案 23。ほかは今まで通り中へ収める）
        let x = PeekPure.clampX(Double(f.minX), minX: Double(s.minX), maxX: Double(s.maxX), width: Double(f.width), edge: peek.validEdge())
        movePet(to: CGPoint(x: CGFloat(x), y: min(max(f.minY, s.minY), s.maxY - f.height)))
    }

    // MARK: 散歩（台形の速さで歩き出し・止まりをゆるやかに。歩きのコマ送りも速さに合わせる）
    var strolling: Bool { isAnimating("walk") }

    func stopStroll() {
        cancelAnimation("walk")
        scene.walkRate = 1
        if scene.motion.walking { scene.play(scene.rest) }
        savePosition()
    }

    func stroll(force: Bool = false) {
        // 作業中（rest が idle 以外）・眠っている間・カーソル追従中は席を離れない
        guard !strolling, !mo.reduced, !mo.concealed, !view.dragging, !perch.inFlight, !typeFollow.holding, !cursorFollow.enabled, scene.motion == .idle, scene.rest == .idle,
              !scene.sleeping, !peek.waiting, let s = petScreen?.visibleFrame else { return }   // ひょっこり待ち中（案 23）は散歩しない
        if !force && perch.strollTurn() { return }        // 窓に飛び乗る・飛び降りる番だった
        let range = perch.strollRange(default: s.minX...(s.maxX - petSize.width))
        let start = petOrigin.x
        var x = min(max(start + .random(in: -220...220), range.lowerBound), range.upperBound)
        if force && abs(x - start) <= 30 { x = start + (start - range.lowerBound > 120 ? -120 : 120) }
        walkTo(x: x)
    }
}

// 合図を送るだけの呼び出し（--signal・--hook・--run など）は、アプリを起動せずにここで終わる
if let code = CLI.run(Array(CommandLine.arguments.dropFirst())) { exit(code) }

let app = NSApplication.shared
app.setActivationPolicy(.accessory)                // Dock に出さない（LSUIElement と同じ）
UserDefaults.standard.register(defaults:App.initialPreferences)
let delegate = App()
app.delegate = delegate
app.run()