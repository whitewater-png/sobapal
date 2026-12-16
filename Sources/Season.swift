// 案 27 季節の小物：12/1〜12/25 サンタ帽、12/26〜1/7 しめ飾り、3/20〜4/15 桜の花びらが時々 1〜2 枚。外部の絵を使わず、図形で描く。
// 頭の位置は絵から自動で求める（Sheet が各コマの「いちばん上の不透明な画素」を数えて持つ。ここの HeadPure）。
// 小物は body の子にする（つぶす演出・目で追うかたむき・左右の反転に、絵と一緒に付いてくる）。コマが替わるたびに頭の位置へ置き直す。
// 設定 seasonal（既定 true）。じっとしている・省エネ・隠れている間は出さない（Effects.swift の mayShow）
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

enum SeasonLogic {
    enum Prop: Equatable { case none, santaHat, shimenawa }

    /// 月日 → 小物。12/1〜12/25 サンタ帽、12/26〜1/7 しめ飾り。ありえない日付（13 月・0 日・2/30）は何も出さない
    static func prop(month m: Int, day d: Int) -> Prop {
        guard (1...12).contains(m), d >= 1, d <= daysIn(month: m) else { return .none }
        if m == 12 { return d <= 25 ? .santaHat : .shimenawa }
        if m == 1 && d <= 7 { return .shimenawa }
        return .none
    }
    /// 桜の花びらの季節（3/20〜4/15）
    static func petals(month m: Int, day d: Int) -> Bool {
        guard d >= 1, d <= daysIn(month: m) else { return false }
        return (m == 3 && d >= 20) || (m == 4 && d <= 15)
    }
    private static func daysIn(month m: Int) -> Int {
        switch m { case 2: return 29; case 4, 6, 9, 11: return 30; default: return 31 }
    }
    static func prop(on date: Date, calendar: Calendar) -> Prop {
        let c = calendar.dateComponents([.month, .day], from: date)
        return prop(month: c.month ?? 0, day: c.day ?? 0)
    }
    /// 設定オフ・出してはいけないときは何も出さない
    static func shown(prop: Prop, enabled: Bool, may: Bool) -> Prop { enabled && may ? prop : .none }

    /// 花びらは 1 枚か 2 枚（u は 0〜1 の乱数）
    static func petalCount(unit u: Double) -> Int { u.isFinite && u >= 0.5 ? 2 : 1 }
    /// 次の花びらまでの秒数（45〜75 秒。1 分に 1 回ほど）
    static func petalGap(unit u: Double) -> Double { 45 + 30 * (u.isFinite ? min(max(u, 0), 1) : 0) }
    /// 出す時刻か。まだ出していなければ出す。時計が戻ったときは出さない
    static func petalDue(last: Double?, now: Double, gap: Double) -> Bool {
        guard let l = last else { return true }
        return now >= l && now - l >= gap
    }
    /// 帽子の底（つばの下端）の高さ。頭のてっぺんから sink だけ下げてかぶせ、帽子の上が窓の上（height − margin）を超えるなら下げる。
    /// ただし下げるのは maxLower まで（頭が窓のてっぺんに近い絵＝跳んでいるコマでは、帽子が顔にかぶさるより、上が少し切れるほうを選ぶ）。0 未満にはしない
    static func hatBase(headY: Double, hatH: Double, height: Double, margin: Double, sink: Double, maxLower: Double) -> Double {
        let ideal = headY - sink
        return max(0, max(min(ideal, height - margin - hatH), ideal - maxLower))
    }
}
// PURE-END

// MARK: - 画面側
final class SeasonBox: NSObject {
    weak var app: App?
    init(app: App) { self.app = app; super.init() }

    /// 確認用：今日の日付の代わり
    var dateOverride: Date?
    private let cal = Calendar.current
    private var today: Date { dateOverride ?? Date() }
    var enabled: Bool { app?.defaults.object(forKey: "seasonal") as? Bool ?? true }
    /// いま頭に載せている小物
    private(set) var current = SeasonLogic.Prop.none
    private(set) var node: SKNode?
    static let hatH: CGFloat = 40, hatSink: CGFloat = 14       // 帽子の高さ（かたむき・縁取りを含めた余裕つき）・頭のてっぺんから下げてかぶせる量（petSize.width 138 のとき）
    static let shimenawaDrop: CGFloat = 17                              // しめ飾りを頭のてっぺんから下げる量（髪の上のほうの横に付ける）

    func start() {
        refresh()                                   // 絵が替わるたびの置き直しは EffectsBox.start の onShown から呼ぶ
    }

    /// 日付・設定・出してよいかを見て、小物を付け外しする。変わったら新しい小物を返す
    @discardableResult
    func refresh() -> SeasonLogic.Prop {
        guard let app, let scene = app.scene else { return .none }
        let want = SeasonLogic.shown(prop: SeasonLogic.prop(on: today, calendar: cal), enabled: enabled, may: app.fx.mayShow(setting: true))
        guard want != current else { return current }
        node?.removeFromParent(); node = nil
        current = want
        switch want {
        case .santaHat: node = Self.makeHat()
        case .shimenawa: node = Self.makeShimenawa()
        case .none: break
        }
        if let n = node {
            n.zPosition = 3
            n.setScale(scene.petSize.width / 138)
            scene.body.addChild(n)
            place()
        }
        app.idle.wake()
        return current
    }

    /// 表情の絵（案 30）を重ねている間、小物を重ねた絵のほうへ移す（元の絵を隠すと、body の子の小物も隠れてしまうため）
    func adopt(_ parent: SKNode) { guard let n = node else { return }; n.removeFromParent(); parent.addChild(n) }
    /// 小物を body へ戻す
    func release() { guard let n = node, let b = app?.scene?.body, n.parent !== b else { return }; n.removeFromParent(); b.addChild(n) }

    /// 頭の位置（いま貼っている絵、または row・col の絵）へ置く
    func place(row: Int? = nil, col: Int? = nil) {
        guard let n = node, let scene = app?.scene else { return }
        let head = scene.headPoint(row: row, col: col)
        let k = scene.petSize.width / 138
        switch current {
        case .santaHat:
            let base = SeasonLogic.hatBase(headY: Double(head.y), hatH: Double(Self.hatH * k), height: Double(scene.petSize.height), margin: 1, sink: Double(Self.hatSink * k), maxLower: Double(8 * k))
            n.position = CGPoint(x: head.x, y: CGFloat(base)); n.zRotation = -0.1
        case .shimenawa:
            n.position = CGPoint(x: head.x + scene.petSize.width * 0.17, y: head.y - Self.shimenawaDrop * k); n.zRotation = -0.35
        case .none: break
        }
    }

    // MARK: 桜の花びら（3/20〜4/15。1 分に 1 回ほど、数秒、1〜2 枚）
    private var lastPetal: Double?, petalGap = SeasonLogic.petalGap(unit: 0.5)
    /// 5 秒おきの見直しから。時期で、間隔が来ていれば花びらを出す
    func tickPetals() {
        guard let app, let scene = app.scene, enabled, app.fx.mayShow(setting: true), !app.quiet.holding, !scene.sleeping else { return }
        let c = cal.dateComponents([.month, .day], from: today)
        guard SeasonLogic.petals(month: c.month ?? 0, day: c.day ?? 0) else { return }
        let now = CACurrentMediaTime()
        guard SeasonLogic.petalDue(last: lastPetal, now: now, gap: petalGap) else { return }
        lastPetal = now; petalGap = SeasonLogic.petalGap(unit: .random(in: 0..<1))
        spawnPetals(count: SeasonLogic.petalCount(unit: .random(in: 0..<1)))
    }

    @discardableResult
    func spawnPetals(count n: Int) -> Int {
        guard let app, let scene = app.scene else { return 0 }
        let W = Double(scene.petSize.width), H = Double(scene.petSize.height)
        for i in 0..<n {
            let node = SKShapeNode(path: FxShapes.petal(8))
            node.fillColor = NSColor(calibratedRed: 1.0, green: 0.80, blue: 0.87, alpha: 1)
            node.strokeColor = NSColor(calibratedRed: 1.0, green: 0.93, blue: 0.95, alpha: 1); node.lineWidth = 0.8
            let x0 = Double.random(in: (-W / 2 + 16)...(W / 2 - 16)), y0 = H - 6, fall = Double.random(in: 90...120)
            let phase = Double.random(in: 0..<(2 * .pi)), drift = Double.random(in: 14...24), spin = Double.random(in: 1.5...3.5)
            app.fx.add(node, life: Double.random(in: 3.2...4.0), delay: Double(i) * 0.7, smooth: false) { p in
                let pos = FxPure.clamp(x: x0 + drift * sin(p * 2 * .pi * 1.4 + phase), y: y0 - fall * p, halfW: W / 2, height: H, margin: 4)
                node.position = CGPoint(x: pos.x, y: pos.y)
                node.zRotation = CGFloat(spin * p + 0.5 * sin(p * 9 + phase))
                node.xScale = CGFloat(0.5 + 0.5 * abs(cos(p * 5 + phase)))       // ひらひら
                node.alpha = CGFloat(FxPure.fade(p: p)) * 0.95
            }
        }
        return n
    }

    // MARK: 図形（外部の絵を使わない）。原点は帽子ならつばの下端の中央、しめ飾りなら縄の中央
    private static func makeHat() -> SKNode {
        let root = SKNode()
        let cone = CGMutablePath()
        cone.move(to: CGPoint(x: -21, y: 9))
        cone.addCurve(to: CGPoint(x: 1, y: 36), control1: CGPoint(x: -21, y: 24), control2: CGPoint(x: -10, y: 36))
        cone.addCurve(to: CGPoint(x: 29, y: 22), control1: CGPoint(x: 14, y: 36), control2: CGPoint(x: 28, y: 31))      // 先が横へ垂れる
        cone.addCurve(to: CGPoint(x: 21, y: 9), control1: CGPoint(x: 26, y: 19), control2: CGPoint(x: 23, y: 13))
        cone.closeSubpath()
        let body = SKShapeNode(path: cone)
        body.fillColor = NSColor(calibratedRed: 0.86, green: 0.13, blue: 0.17, alpha: 1)
        body.strokeColor = NSColor(calibratedRed: 0.55, green: 0.06, blue: 0.10, alpha: 1); body.lineWidth = 1
        // つば：頭の丸みに沿って、中ほどが高く両端が低い帯（まっすぐだと髪の上に浮いて見える）
        let band = CGMutablePath()
        band.move(to: CGPoint(x: -25, y: 0)); band.addQuadCurve(to: CGPoint(x: 25, y: 0), control: CGPoint(x: 0, y: 14))
        band.addLine(to: CGPoint(x: 25, y: 9)); band.addQuadCurve(to: CGPoint(x: -25, y: 9), control: CGPoint(x: 0, y: 23))
        band.closeSubpath()
        let white = NSColor(calibratedRed: 0.99, green: 0.99, blue: 0.99, alpha: 1), edge = NSColor(calibratedRed: 0.76, green: 0.76, blue: 0.83, alpha: 1)
        let brim = SKShapeNode(path: band)
        brim.fillColor = white; brim.strokeColor = edge; brim.lineWidth = 1; brim.zPosition = 1
        for x in [-25.0, 25.0] {                                                                                          // 両端を丸く
            let cap = SKShapeNode(circleOfRadius: 4.6)
            cap.position = CGPoint(x: x, y: 4.5); cap.fillColor = white; cap.strokeColor = edge; cap.lineWidth = 1; cap.zPosition = 1
            root.addChild(cap)
        }
        let cover = SKShapeNode(path: band)                                                                               // 両端の丸と帯のつなぎ目の線を消す
        cover.fillColor = white; cover.strokeColor = .clear; cover.zPosition = 1.5
        let pom = SKShapeNode(circleOfRadius: 5.2)
        pom.position = CGPoint(x: 29, y: 17)
        pom.fillColor = white; pom.strokeColor = edge; pom.lineWidth = 1; pom.zPosition = 1
        for n in [body, brim, cover, pom] { root.addChild(n) }
        return root
    }

    private static func makeShimenawa() -> SKNode {
        let root = SKNode()
        let straw = NSColor(calibratedRed: 0.86, green: 0.72, blue: 0.38, alpha: 1)
        let strawDark = NSColor(calibratedRed: 0.62, green: 0.46, blue: 0.20, alpha: 1)
        let rope = CGMutablePath()
        rope.move(to: CGPoint(x: -14, y: 2)); rope.addQuadCurve(to: CGPoint(x: 14, y: 2), control: CGPoint(x: 0, y: -9))     // 縄（中ほどがたるむ）
        let r1 = SKShapeNode(path: rope); r1.strokeColor = strawDark; r1.lineWidth = 5; r1.lineCap = .round
        let r2 = SKShapeNode(path: rope); r2.strokeColor = straw; r2.lineWidth = 3; r2.lineCap = .round; r2.zPosition = 1
        root.addChild(r1); root.addChild(r2)
        for x in [-6.0, 6.0] {                                                                                              // 紙垂（白いぎざぎざ）
            let s = CGMutablePath()
            s.move(to: CGPoint(x: -2.5, y: 0)); s.addLine(to: CGPoint(x: 2.5, y: 0)); s.addLine(to: CGPoint(x: 2.5, y: -4))
            s.addLine(to: CGPoint(x: -0.5, y: -6)); s.addLine(to: CGPoint(x: 2.5, y: -8.5)); s.addLine(to: CGPoint(x: -2.5, y: -8.5))
            s.addLine(to: CGPoint(x: -2.5, y: -4.5)); s.addLine(to: CGPoint(x: 0.5, y: -6)); s.addLine(to: CGPoint(x: -2.5, y: -3)); s.closeSubpath()
            let n = SKShapeNode(path: s); n.fillColor = .white; n.strokeColor = NSColor(calibratedRed: 0.75, green: 0.75, blue: 0.8, alpha: 1); n.lineWidth = 0.6
            n.position = CGPoint(x: x, y: x < 0 ? -4.5 : -4.5); n.zPosition = 0.5
            root.addChild(n)
        }
        let orange = SKShapeNode(circleOfRadius: 3.8)                                                                       // だいだい
        orange.position = CGPoint(x: 0, y: -7.5); orange.fillColor = NSColor(calibratedRed: 0.98, green: 0.55, blue: 0.12, alpha: 1)
        orange.strokeColor = NSColor(calibratedRed: 0.75, green: 0.35, blue: 0.05, alpha: 1); orange.lineWidth = 0.8; orange.zPosition = 2
        let leaf = SKShapeNode(ellipseOf: CGSize(width: 7, height: 3.2))
        leaf.position = CGPoint(x: 4.5, y: -3.8); leaf.zRotation = 0.5; leaf.fillColor = NSColor(calibratedRed: 0.25, green: 0.62, blue: 0.30, alpha: 1)
        leaf.strokeColor = .clear; leaf.zPosition = 2
        root.addChild(orange); root.addChild(leaf)
        return root
    }
}

extension App {
    /// 季節の小物の見直し（Effects.swift の fxStart と 5 秒おきの見直しから）
    func seasonStart() { season.start() }
}
