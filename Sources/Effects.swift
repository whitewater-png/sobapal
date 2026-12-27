// 見た目の飾り（fx レーン）：案 21 なでるとハート・22 頭の上のマーク・26 長い作業の紙吹雪。
// 季節の小物（案 27）・音楽の揺れ（案 25）・照れ／びっくり（案 30）も、ここの「粒を載せる層」と「出してよいか」を使う。
// ・飾りは app.mo.reduced（じっとしている／視差効果を減らす）・app.mo.eco（省エネ）・app.mo.concealed（隠れている）のときは出さない
// ・動く飾りは App の frame hook（onEachFrame "fx"）で進める。hook がある間は「止まっている間は描かない」が止めないので描き続け、
//   出し終わったら hook を外す（外すと idle.wake() が呼ばれ、また止まれる）。止まった絵のままの飾り（マーク）は node を置くだけ
// ・窓はキャラの大きさしかない（なめらか表示以外）。粒は窓の中に収める（FxPure.clamp）
import AppKit
import SpriteKit

// PURE-BEGIN
enum FxPure {
    /// 飾りを出してよいか。じっとしている・省エネ・隠れている・設定オフのときは出さない
    static func mayShow(enabled: Bool, reduced: Bool, eco: Bool, concealed: Bool) -> Bool { enabled && !reduced && !eco && !concealed }
    /// 動かない小物（サンタ帽・しめ飾り）を出してよいか。描き直しを増やさないので、じっとしている・省エネのときも出す。設定オフ・隠れている間は出さない
    static func mayShowStatic(enabled: Bool, concealed: Bool) -> Bool { enabled && !concealed }

    // MARK: なでる反応（案 21）
    enum StrokeFx: Equatable { case hearts, shy, sparkles }
    /// 20 秒のうちの n 回目のなでる。1・2・4 回目＝ハート、3 回目＝照れ（案 30）、5 回目以降＝遊ぶのでキラキラ
    static func strokeFx(strokesIn20s n: Int) -> StrokeFx { n >= 5 ? .sparkles : n == 3 ? .shy : .hearts }

    /// 粒の数（lo〜hi）。u は 0〜1 の乱数（範囲外・NaN でも lo〜hi に収める）
    static func count(unit u: Double, lo: Int = 2, hi: Int = 4) -> Int {
        guard u.isFinite else { return lo }
        return lo + Int(min(max(u, 0), 0.999_999) * Double(hi - lo + 1))
    }

    /// 上がった高さ（出だしは速く、だんだんゆっくり）。p は 0〜1（範囲外は丸める）
    static func rise(p: Double, dist: Double) -> Double {
        let q = min(max(p, 0), 1)
        return dist * (1 - (1 - q) * (1 - q))
    }

    /// 透明度：0〜0.15 で現れ、0.6 までそのまま、そのあと消える
    static func fade(p: Double) -> Double {
        if p <= 0 || p >= 1 { return 0 }
        if p < 0.15 { return p / 0.15 }
        if p < 0.6 { return 1 }
        return (1 - p) / 0.4
    }

    /// 窓の中へ収める（x は中央が 0・左右 halfW、y は足もとが 0・高さ height。端から margin 空ける）
    static func clamp(x: Double, y: Double, halfW: Double, height: Double, margin: Double) -> (x: Double, y: Double) {
        (min(max(x, -halfW + margin), halfW - margin), min(max(y, margin), height - margin))
    }

    /// 窓の上を超えずに上げられる距離（want まで）
    static func riseDistance(startY: Double, height: Double, margin: Double, want: Double) -> Double {
        max(0, min(want, height - margin - startY))
    }

    // MARK: 頭の上のマーク（案 22）
    struct Marks: Equatable { var exclaim = false, sweat = false }
    static let sweatSeconds = 30.0
    /// 「！」＝邪魔しないモードで知らせを 1 件以上預かっている間。汗＝期限まで。出してはいけないときは両方消す
    static func marks(pending: Int, quietHolding: Bool, sweatUntil: Double?, now: Double, may: Bool) -> Marks {
        guard may else { return Marks() }
        return Marks(exclaim: quietHolding && pending > 0, sweat: sweatUntil.map { now < $0 } ?? false)
    }

    /// 非表示中かつマーク・季節小物・音楽揺れがすべて停止済みなら 5 秒おきの見直しを省く
    static func shouldSkipTick5(concealed: Bool, marks: Marks, hasSeasonProp: Bool, musicSwaying: Bool) -> Bool {
        concealed && marks == Marks() && !hasSeasonProp && !musicSwaying
    }
}

/// 長い作業が終わったら紙吹雪（案 26）：60 秒以上・1 日 10 回まで・失敗では出さない
enum ConfettiLogic {
    static let minSeconds = 60.0, dailyLimit = 10
    struct Day: Codable, Equatable { var day: String; var count: Int }
    /// stored は保存してある「その日の回数」。出すなら fire=true で、next が数えたあとの回数（出さなかったときは数えない）
    static func decide(duration: Double?, success: Bool, stored: Day?, today: String) -> (fire: Bool, next: Day) {
        let cur = stored.flatMap { $0.day == today ? $0 : nil } ?? Day(day: today, count: 0)
        guard success, let d = duration, d.isFinite, d >= minSeconds, cur.count < dailyLimit else { return (false, cur) }
        return (true, Day(day: today, count: cur.count + 1))
    }
}

/// 作業が始まった時刻（セッションごと）。最初の work から数える。5 分おきの送り直しでは動かさない
struct WorkClock {
    static let staleAfter = 31.0 * 60, maxEntries = 64
    private struct Entry { var start: Double, last: Double, waited = 0.0, waitingSince: Double? = nil }
    private var entries: [String: Entry] = [:]
    var count: Int { entries.count }

    mutating func work(_ session: String, now: Double) {
        if var e = entries[session], now >= e.start, now - e.last < Self.staleAfter {
            if let w = e.waitingSince { e.waited += max(0, now - w); e.waitingSince = nil }      // 確認待ちが解けた：待っていた時間は作業に入れない
            e.last = max(e.last, now); entries[session] = e
        } else { entries[session] = Entry(start: now, last: now) }       // はじめて・長くあいた・時計が戻った → 数え直す
        while entries.count > Self.maxEntries, let old = entries.min(by: { $0.value.last < $1.value.last })?.key { entries[old] = nil }
    }
    /// 確認待ち（waiting）になった。待っている間は「作業が続いた時間」に入れない（待ち始めは最初の waiting。送り直しでは動かない）。work の無いものは覚えない
    mutating func waiting(_ session: String, now: Double) {
        guard var e = entries[session], e.waitingSince == nil, now >= e.start else { return }
        e.waitingSince = now; e.last = max(e.last, now); entries[session] = e
    }
    /// 完了：作業していた秒数（待っていた時間は除く。始まりが分からない・長く合図が無かった場合は nil）。忘れる
    mutating func finish(_ session: String, now: Double) -> Double? {
        guard let e = entries.removeValue(forKey: session), now - e.last < Self.staleAfter else { return nil }
        return max(0, now - e.start - e.waited - (e.waitingSince.map { max(0, now - $0) } ?? 0))
    }
    mutating func cancel(_ session: String) { entries[session] = nil }
}
// PURE-END

// MARK: - 図形（外部の絵を使わない）
enum FxShapes {
    /// ハート（幅 s、中心が原点）
    static func heart(_ s: CGFloat) -> CGPath {
        let w = s, h = s * 0.92, p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: -h * 0.5))
        p.addCurve(to: CGPoint(x: -w * 0.5, y: h * 0.18), control1: CGPoint(x: -w * 0.18, y: -h * 0.28), control2: CGPoint(x: -w * 0.5, y: -h * 0.1))
        p.addCurve(to: CGPoint(x: 0, y: h * 0.22), control1: CGPoint(x: -w * 0.5, y: h * 0.58), control2: CGPoint(x: -w * 0.1, y: h * 0.58))
        p.addCurve(to: CGPoint(x: w * 0.5, y: h * 0.18), control1: CGPoint(x: w * 0.1, y: h * 0.58), control2: CGPoint(x: w * 0.5, y: h * 0.58))
        p.addCurve(to: CGPoint(x: 0, y: -h * 0.5), control1: CGPoint(x: w * 0.5, y: -h * 0.1), control2: CGPoint(x: w * 0.18, y: -h * 0.28))
        p.closeSubpath()
        return p
    }
    /// 4 つ角の星（キラキラ。外側の半径 r）
    static func sparkle(_ r: CGFloat) -> CGPath {
        let p = CGMutablePath()
        for i in 0..<8 {
            let a = CGFloat(i) * .pi / 4 + .pi / 2, rr = i % 2 == 0 ? r : r * 0.26
            let pt = CGPoint(x: cos(a) * rr, y: sin(a) * rr)
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }
    /// 桜の花びら（長さ s。先に小さな切れ込みがある）
    static func petal(_ s: CGFloat) -> CGPath {
        let w = s * 0.62, p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: -s * 0.5))
        p.addCurve(to: CGPoint(x: -w * 0.5, y: s * 0.32), control1: CGPoint(x: -w * 0.62, y: -s * 0.2), control2: CGPoint(x: -w * 0.62, y: s * 0.15))
        p.addCurve(to: CGPoint(x: 0, y: s * 0.22), control1: CGPoint(x: -w * 0.36, y: s * 0.55), control2: CGPoint(x: -w * 0.1, y: s * 0.5))
        p.addCurve(to: CGPoint(x: w * 0.5, y: s * 0.32), control1: CGPoint(x: w * 0.1, y: s * 0.5), control2: CGPoint(x: w * 0.36, y: s * 0.55))
        p.addCurve(to: CGPoint(x: 0, y: -s * 0.5), control1: CGPoint(x: w * 0.62, y: s * 0.15), control2: CGPoint(x: w * 0.62, y: -s * 0.2))
        p.closeSubpath()
        return p
    }
    /// しずく（汗。高さ s）
    static func drop(_ s: CGFloat) -> CGPath {
        let w = s * 0.62, p = CGMutablePath()
        p.move(to: CGPoint(x: 0, y: s * 0.5))
        p.addCurve(to: CGPoint(x: 0, y: -s * 0.5), control1: CGPoint(x: w * 0.55, y: s * 0.05), control2: CGPoint(x: w * 0.72, y: -s * 0.5))
        p.addCurve(to: CGPoint(x: 0, y: s * 0.5), control1: CGPoint(x: -w * 0.72, y: -s * 0.5), control2: CGPoint(x: -w * 0.55, y: s * 0.05))
        p.closeSubpath()
        return p
    }
}

// MARK: - 飾りの層と、案 21・22・26 の画面側
final class EffectsBox: NSObject {
    weak var app: App?
    init(app: App) { self.app = app; super.init() }

    /// 設定 fxDecor（ハート・マーク・紙吹雪・照れ・びっくりをまとめて切る。既定 true）
    var enabled: Bool { app?.defaults.object(forKey: "fxDecor") as? Bool ?? true }
    /// いま飾りを出してよいか（じっとしている・省エネ・隠れている・設定オフは出さない）
    var may: Bool { mayShow(setting: enabled) }
    /// setting は、その飾りの設定（fxDecor・seasonal・musicSway など）。じっとしている・省エネ・隠れている間は、設定がオンでも出さない
    func mayShow(setting: Bool) -> Bool {
        guard let app, app.scene != nil else { return false }
        return FxPure.mayShow(enabled: setting, reduced: app.mo.reduced, eco: app.mo.eco, concealed: app.mo.concealed)
    }

    /// 動かない小物用（設定がオンで、隠れていなければ、じっとしている・省エネでも出す）
    func mayShowStatic(setting: Bool) -> Bool {
        guard let app, app.scene != nil else { return false }
        return FxPure.mayShowStatic(enabled: setting, concealed: app.mo.concealed)
    }

    // MARK: 粒を載せる層（pet の子。足もと中央が原点）
    let layer = SKNode()
    private struct Item { let node: SKNode; let born: Double; let delay: Double; let life: Double; let step: (Double) -> Void; var started = false }
    private var items: [Item] = []
    private var smoothUntil = 0.0
    /// 確認用：いま動いている粒の数
    var activeCount: Int { items.count }
    /// 確認用：層に載っている節点の数（マークなど止まった飾りも含む）
    var nodeCount: Int { layer.children.count }

    private func attach() -> Bool {
        guard let scene = app?.scene else { return false }
        if layer.parent == nil { layer.zPosition = 6; scene.pet.addChild(layer) }
        return true
    }

    /// 粒を 1 つ足す。life 秒かけて step(0→1) を呼び、終わったら節点を外す。smooth=true の間は 60 回/秒、そうでなければ今の描く回数
    func add(_ node: SKNode, life: Double, delay: Double = 0, smooth: Bool = true, to parent: SKNode? = nil, step: @escaping (Double) -> Void) {
        guard attach() else { return }
        node.alpha = 0
        (parent ?? layer).addChild(node)
        addRaw(node, life: life, delay: delay, smooth: smooth, step: step)
    }

    /// 節点はすでに置いてある（置く先を自分で決める）か、置かない動かし役（空の SKNode）のとき。終わったら node は外す
    func addRaw(_ node: SKNode, life: Double, delay: Double = 0, smooth: Bool = true, step: @escaping (Double) -> Void) {
        guard let app else { return }
        items.append(Item(node: node, born: CACurrentMediaTime(), delay: delay, life: max(0.05, life), step: step))
        if smooth {
            let until = CACurrentMediaTime() + delay + life
            if until > smoothUntil { smoothUntil = until }
            app.animate("fx.rate", duration: smoothUntil - CACurrentMediaTime(), step: { _ in })   // 動いている間は 60 回/秒（updateRate）
        }
        app.onEachFrame("fx") { [weak self] t in self?.tick(t) }
    }

    private func tick(_ t: TimeInterval) {
        var keep: [Item] = []
        for var it in items {
            let p = (t - it.born - it.delay) / it.life
            if p < 0 { keep.append(it); continue }
            if p >= 1 { it.step(1); it.node.removeFromParent(); continue }
            it.started = true
            it.step(p)
            keep.append(it)
        }
        items = keep
        if items.isEmpty { app?.onEachFrame("fx", nil) }
    }

    /// 飾りを全部片づける（確認用。製品からは呼ばない：設定オフ・隠れたときは新しく出さないだけで、出ているものは 4 秒以内に自然に終わる）。
    /// 表情の絵（faces.art）を出している最中に使うなら faces.cancel() も一緒に呼ぶ（元の絵を隠したままにしないため）
    func clear() {
        for it in items { it.node.removeFromParent() }
        items = []
        exclaimNode?.removeFromParent(); sweatNode?.removeFromParent(); sweatUntil = nil
        app?.onEachFrame("fx", nil)
        app?.cancelAnimation("fx.rate"); smoothUntil = 0
    }

    // MARK: 開始（Desktop の LANE-START から）
    private var timer: Timer?
    func start() {
        timer?.invalidate()
        timer = app?.every(5) { [weak self] in self?.tick5() }      // 5 秒おきの見直し（マーク・音楽・季節）。許容のずれつき
        NotificationCenter.default.addObserver(self, selector: #selector(prefsChanged), name: Notification.Name("DeskpetPreferences"), object: nil)
        // 絵（行・列）が替わるたびに、頭に付けた小物（案 27）と頬（案 30）を頭の位置へ置き直す
        app?.scene?.onShown = { [weak self] row, col in self?.app?.season.place(row: row, col: col); self?.app?.faces.place(row: row, col: col) }
        // ドラッグ開始（急に持ち上げた）でびっくり（案 30）。もとの動き（tools の確認用アプリでも同じ）はそのまま呼ぶ
        if let v = app?.view {
            let prev = v.onDragStart
            v.onDragStart = { [weak self] in prev?(); self?.app?.music.sceneChanged(); self?.app?.faces.play(.startled) }     // つかんだ瞬間に音楽の揺れを止める（touch の傾きと交互に書かないため）
        }
    }
    @objc private func prefsChanged() { refreshMarks(); app?.season.refresh(); app?.music.poll() }
    private func tick5() {
        if let app, FxPure.shouldSkipTick5(concealed: app.mo.concealed, marks: showing, hasSeasonProp: app.season.current != .none, musicSwaying: app.music.swaying) {
            return
        }
        refreshMarks()
        app?.season.refresh()
        app?.season.tickPetals()
        app?.music.poll()
    }

    // MARK: 体の傾き（揺れ＝音楽の案 25 と、照れの小さな揺れ＝案 30 が同じ pet.zRotation を使うので、足して当てる）
    private var swayRot: CGFloat = 0, shakeRot: CGFloat = 0
    func setSway(_ a: CGFloat) { swayRot = a; applyRotation() }
    func setShake(_ a: CGFloat) { shakeRot = a; applyRotation() }
    /// touch（案 24：Toss.swift）が pet.zRotation を書いている間（つかんでいる間・放して 0.25 秒で戻している間）は、こちらは書かない。
    /// 両方が毎フレーム書くと、傾きが交互に入れ替わってがたつくため。終わったら次の揺れ・揺すりが書き直す（touch の動きは変えない）
    private var tossOwnsRotation: Bool {
        guard let app else { return false }
        return (app.view?.dragging ?? false) || app.isAnimating("toss-settle")
    }
    private func applyRotation() {
        guard !tossOwnsRotation else { return }
        app?.scene?.pet.zRotation = swayRot + shakeRot
    }
    /// 確認用：いまの傾き（揺れ + 揺すり）
    var rotation: CGFloat { swayRot + shakeRot }

    // MARK: 案 21 なでるとハート
    /// なでたとき（Companion.stroke から。n は 20 秒のうちの何回目か）
    func stroked(count n: Int) {
        guard may else { return }
        switch FxPure.strokeFx(strokesIn20s: n) {
        case .hearts: hearts(sparkle: false)
        case .shy: app?.faces.play(.shy); hearts(sparkle: false)      // 案 30：照れ（絵があれば絵、なければ頬と揺れ）＋ハート
        case .sparkles: hearts(sparkle: true)
        }
    }

    /// 頭の上からハート（かキラキラ）を 2〜4 個。1 秒ほどで消える
    @discardableResult
    func hearts(sparkle: Bool) -> Int {
        guard may, let app, let scene = app.scene else { return 0 }
        let n = FxPure.count(unit: .random(in: 0..<1))
        let head = scene.headPoint(), W = Double(scene.petSize.width), H = Double(scene.petSize.height)
        for i in 0..<n {
            let size = CGFloat.random(in: 11...15)
            let node = SKShapeNode(path: sparkle ? FxShapes.sparkle(size * 0.75) : FxShapes.heart(size))
            node.fillColor = sparkle ? NSColor(calibratedRed: 1.0, green: 0.86, blue: 0.32, alpha: 1) : NSColor(calibratedRed: 1.0, green: 0.46, blue: 0.63, alpha: 1)
            node.strokeColor = sparkle ? NSColor(calibratedRed: 1.0, green: 0.98, blue: 0.85, alpha: 1) : NSColor(calibratedRed: 1.0, green: 0.88, blue: 0.92, alpha: 1)
            node.lineWidth = 0.9
            let x0 = Double(head.x) + (Double(i) - Double(n - 1) / 2) * W * 0.15 + .random(in: -3...3)
            let y0 = min(Double(head.y) - 2 + .random(in: 0...5), H - 6 - 14)
            let dist = FxPure.riseDistance(startY: y0, height: H, margin: 6, want: .random(in: 24...32))
            let phase = Double.random(in: 0..<(2 * .pi)), sway = Double.random(in: 2.5...5)
            add(node, life: .random(in: 0.95...1.2), delay: Double(i) * 0.11) { p in
                let pos = FxPure.clamp(x: x0 + sway * sin(p * 2 * .pi + phase), y: y0 + FxPure.rise(p: p, dist: dist), halfW: W / 2, height: H, margin: 6)
                node.position = CGPoint(x: pos.x, y: pos.y)
                node.alpha = CGFloat(FxPure.fade(p: p))
                node.setScale(CGFloat(0.55 + 0.45 * min(1, p / 0.25)))
                if sparkle { node.zRotation = CGFloat(p * 1.2) }
            }
        }
        return n
    }

    // MARK: 案 22 頭の上のマーク
    private var exclaimNode: SKNode?, sweatNode: SKNode?
    private var sweatUntil: Double?
    /// 確認用：いま出ているマーク
    var showing: FxPure.Marks { FxPure.Marks(exclaim: exclaimNode?.parent != nil, sweat: sweatNode?.parent != nil) }

    /// Mac が重い（MacWatch のメモリ・CPU の知らせ）。30 秒ほど汗を出す
    func sweat(seconds: Double = FxPure.sweatSeconds) {
        sweatUntil = CACurrentMediaTime() + seconds
        refreshMarks()
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds + 0.05) { [weak self] in self?.refreshMarks() }   // 期限ちょうどに消す（5 秒の見直しを待たない）
    }
    /// 邪魔しないモードの預かりが変わった・状態が変わったとき
    func marksChanged() { refreshMarks() }

    func refreshMarks() {
        guard let app, let scene = app.scene else { return }
        let now = CACurrentMediaTime()
        if let u = sweatUntil, now >= u { sweatUntil = nil }
        let want = FxPure.marks(pending: app.quiet.pendingCount, quietHolding: app.quiet.holding, sweatUntil: sweatUntil, now: now, may: may)
        guard want != showing else { return }
        let head = scene.headPoint(row: Motion.idle.row, col: 0)
        let W = scene.petSize.width, H = scene.petSize.height
        func set(_ node: inout SKNode?, _ on: Bool, make: () -> SKNode, at p: CGPoint) {
            if on, node?.parent == nil, attach() {
                let n = node ?? make()
                node = n
                let c = FxPure.clamp(x: Double(p.x), y: Double(p.y), halfW: Double(W) / 2, height: Double(H), margin: 10)
                n.position = CGPoint(x: c.x, y: c.y); n.alpha = 1; n.setScale(0.3)
                layer.addChild(n)
                addRaw(SKNode(), life: 0.25, smooth: false) { [weak n] p in n?.setScale(CGFloat(0.3 + 0.7 * min(1, p * 1.25))) }   // ぽんと出る（そのあとは止まった絵）
            } else if !on, let n = node, n.parent != nil { n.removeFromParent(); app.idle.wake() }
        }
        set(&exclaimNode, want.exclaim, make: Self.makeExclaim, at: CGPoint(x: head.x + W * 0.2, y: head.y + 2))
        set(&sweatNode, want.sweat, make: Self.makeSweat, at: CGPoint(x: head.x - W * 0.2, y: head.y - 4))
        app.idle.wake()
    }

    static func makeExclaim() -> SKNode {
        let badge = SKShapeNode(circleOfRadius: 8.5)
        badge.fillColor = NSColor(calibratedRed: 1.0, green: 0.42, blue: 0.25, alpha: 1)
        badge.strokeColor = .white; badge.lineWidth = 1.2
        let l = SKLabelNode(text: "!")
        l.fontName = "HelveticaNeue-Bold"; l.fontSize = 14; l.fontColor = .white
        l.verticalAlignmentMode = .center; l.horizontalAlignmentMode = .center; l.position = CGPoint(x: 0, y: 0.5)
        badge.addChild(l)
        return badge
    }
    private static func makeSweat() -> SKNode {
        let d = SKShapeNode(path: FxShapes.drop(14))
        d.fillColor = NSColor(calibratedRed: 0.45, green: 0.78, blue: 1.0, alpha: 1)
        d.strokeColor = NSColor(calibratedRed: 0.85, green: 0.95, blue: 1.0, alpha: 1); d.lineWidth = 1
        return d
    }

    // MARK: 案 26 長い作業が終わったら紙吹雪
    private var work = WorkClock()
    /// 確認用：いまの時刻（秒）。試験で進められる
    var now: () -> Double = { Date().timeIntervalSince1970 }
    /// 合図 work を受け取ったとき（SignalCenter から）
    func workSignal(_ session: String) { work.work(session, now: now()) }
    /// 合図 waiting（確認待ち）。待っている間は作業の長さに入れない
    func workWaiting(_ session: String) { work.waiting(session, now: now()) }
    /// 合図 idle（作業をやめた）
    func workCancelled(_ session: String) { work.cancel(session) }
    /// 合図 done / failed。長い作業の完了なら紙吹雪（出したら true）
    @discardableResult
    func finished(session: String, success: Bool) -> Bool {
        let dur = work.finish(session, now: now())
        guard let app, may, !app.quiet.holding else { return false }       // 出せない場面では数えない
        let d = ConfettiLogic.decide(duration: dur, success: success, stored: loadDay(), today: StatsText.dayKey(Date()))
        guard d.fire else { return false }
        saveDay(d.next)
        confetti()
        return true
    }

    private static let dayKey = "fxConfetti"
    private func loadDay() -> ConfettiLogic.Day? {
        guard let d = app?.defaults.data(forKey: Self.dayKey) else { return nil }
        if let v = try? JSONDecoder().decode(ConfettiLogic.Day.self, from: d) { return v }
        app?.defaults.set(d, forKey: Self.dayKey + ".broken")             // 読めなければ生データを退避して、数え直す
        return nil
    }
    private func saveDay(_ v: ConfettiLogic.Day) { if let d = try? JSONEncoder().encode(v) { app?.defaults.set(d, forKey: Self.dayKey) } }
    /// 確認用：今日の回数
    var confettiToday: Int { loadDay().flatMap { $0.day == StatsText.dayKey(Date()) ? $0.count : nil } ?? 0 }

    /// 小さな紙吹雪（1.5 秒）。頭のあたりから散って、窓の中で落ちる
    func confetti() {
        guard let app, let scene = app.scene else { return }
        let head = scene.headPoint(), W = Double(scene.petSize.width), H = Double(scene.petSize.height)
        let palette: [NSColor] = [(1.0, 0.45, 0.62), (1.0, 0.82, 0.25), (0.45, 0.85, 0.70), (0.45, 0.70, 1.0), (1.0, 0.62, 0.30)]
            .map { NSColor(calibratedRed: $0.0, green: $0.1, blue: $0.2, alpha: 1) }
        let life = 1.5
        for i in 0..<26 {
            let w = CGFloat.random(in: 3...5), h = CGFloat.random(in: 5...8)
            let node = SKShapeNode(rect: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
            node.fillColor = palette[i % palette.count]; node.strokeColor = .clear
            let x0 = Double(head.x) + .random(in: -10...10), y0 = Double(head.y) + 3 + .random(in: -2...4)      // 頭のてっぺんから（顔にかぶせない）
            let vx = Double.random(in: -75...75), vy = Double.random(in: 25...80), g = -170.0
            let spin = Double.random(in: -9...9), flutter = Double.random(in: 0..<(2 * .pi))
            add(node, life: life, delay: Double(i % 4) * 0.03) { p in
                let s = p * life
                let pos = FxPure.clamp(x: x0 + vx * s, y: y0 + vy * s + 0.5 * g * s * s, halfW: W / 2, height: H, margin: 4)
                node.position = CGPoint(x: pos.x, y: pos.y)
                node.zRotation = CGFloat(spin * s)
                node.yScale = CGFloat(0.4 + 0.6 * abs(sin(s * 7 + flutter)))      // ひらひら
                node.alpha = p < 0.7 ? 1 : CGFloat((1 - p) / 0.3)
            }
        }
    }
}

extension App {
    /// 起動時（Desktop の LANE-START: fx から。確認用アプリでも呼ばれる）
    func fxStart() {
        fx.start()
        seasonStart()
        faces.start()
    }
}
