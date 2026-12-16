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
    // 帽子の大きさと、かぶせる深さ（petSize.width 138 のときの pt。実際は窓の幅 / 138 倍する）
    /// 帽子の大きさ（最初の図形に対する倍率。以前は 1.0 で、頭の上に浮いて見えた）
    static let hatScale = 0.62
    /// 図形の中での、つばの中ほどの上端の高さ（図形の原点＝つばの下端の両端から数える。縮める前の値）
    static let hatBrimTop = 20.0
    /// 白い縁（つばの中ほどの上端）を、髪のてっぺんより下げる量。頭の高さ（髪のてっぺん〜あご＝約 41）の 1〜2 割
    static let hatBrimDrop = 6.0
    /// 目安にしている頭の高さ（キャラの絵で髪のてっぺん〜あご）
    static let headHeightRef = 41.0
    /// 図形の原点（つばの下端）を、頭のてっぺんから下げる量
    static let hatSink = hatBrimDrop + hatBrimTop * hatScale

    /// 頭のてっぺんから sink 下げて付けた小物（高さ hatH）が、窓の上（height − margin）に収まるか。収まらないコマでは下げて収める（下げ幅には限りがある）
    static func fitsAbove(headY: Double, hatH: Double, height: Double, margin: Double, sink: Double) -> Bool {
        headY - sink + hatH <= height - margin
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
    static let hatH = CGFloat(46 * SeasonLogic.hatScale + 2)      // 帽子の高さ（先の垂れ・縁取りを含めた余裕つき。petSize.width 138 のとき）
    static let hatSink = CGFloat(SeasonLogic.hatSink)             // 頭のてっぺんから、帽子の原点（つばの下端）まで下げる量
    static let hatRoughWidth = CGFloat(64 * SeasonLogic.hatScale) // 帽子の幅（両端の丸〜ぽんぽん）。確認用
    static let shimenawaCenter = CGPoint(x: 9, y: -7)            // しめ飾りの輪の中心を、頭のてっぺんの中心からずらす量（髪の右上に付ける。petSize.width 138 のとき）
    static let shimenawaTop: CGFloat = 25                         // 輪の中心から飾りのいちばん上まで（松・かたむきを含む）

    func start() {
        refresh()                                   // 絵が替わるたびの置き直しは EffectsBox.start の onShown から呼ぶ
    }

    /// 日付・設定・出してよいかを見て、小物を付け外しする。変わったら新しい小物を返す
    @discardableResult
    func refresh() -> SeasonLogic.Prop {
        guard let app, let scene = app.scene else { return .none }
        // 帽子・しめ飾りは動かないので、じっとしている・省エネのときも付ける（隠れている間と設定オフだけ外す）
        let want = SeasonLogic.shown(prop: SeasonLogic.prop(on: today, calendar: cal), enabled: enabled, may: app.fx.mayShowStatic(setting: true))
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
            // 窓の上に収まらないコマ（頭が窓のてっぺんに近い）では、輪の中心を下げて収める（下げるのは 3pt まで。それ以上下げると紙垂が目にかかるので、松の先が少し切れるほうを選ぶ）
            let y = SeasonLogic.hatBase(headY: Double(head.y), hatH: Double(Self.shimenawaTop * k), height: Double(scene.petSize.height), margin: 1,
                                        sink: Double(-Self.shimenawaCenter.y * k), maxLower: Double(3 * k))
            n.position = CGPoint(x: head.x + Self.shimenawaCenter.x * k, y: CGFloat(y)); n.zRotation = -0.1
            // 収まらないコマ（跳ぶ）は輪を下げて収めるので、垂れる紙垂が前髪にかかる → そのコマでは紙垂を出さない（輪・水引・松だけ）
            let fits = SeasonLogic.fitsAbove(headY: Double(head.y), hatH: Double(Self.shimenawaTop * k), height: Double(scene.petSize.height), margin: 1, sink: Double(-Self.shimenawaCenter.y * k))
            n.enumerateChildNodes(withName: "shide") { c, _ in c.isHidden = !fits }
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

    // MARK: 図形（外部の絵を使わない）。原点は帽子ならつばの下端の中央、しめ飾りなら輪の中心
    /// サンタ帽。図形は大きめ（幅 64 × 高さ 46）に描き、hatScale 倍に縮めて載せる。
    /// つばは頭の丸みに沿う帯（中ほどが高く両端が低い）。まっすぐだと髪の上に浮いて見える
    private static func makeHat() -> SKNode {
        let root = SKNode()
        let hat = SKNode()
        hat.setScale(CGFloat(SeasonLogic.hatScale))
        root.addChild(hat)
        let cone = CGMutablePath()
        cone.move(to: CGPoint(x: -21, y: 9))
        cone.addCurve(to: CGPoint(x: 1, y: 46), control1: CGPoint(x: -21, y: 30), control2: CGPoint(x: -10, y: 46))
        cone.addCurve(to: CGPoint(x: 29, y: 26), control1: CGPoint(x: 14, y: 46), control2: CGPoint(x: 28, y: 39))      // 先が横へ垂れる
        cone.addCurve(to: CGPoint(x: 21, y: 9), control1: CGPoint(x: 26, y: 22), control2: CGPoint(x: 23, y: 14))
        cone.addQuadCurve(to: CGPoint(x: -21, y: 9), control: CGPoint(x: 0, y: 17))                                   // 底はつばの帯の中に隠れる曲線
        cone.closeSubpath()
        let body = SKShapeNode(path: cone)
        body.fillColor = NSColor(calibratedRed: 0.86, green: 0.13, blue: 0.17, alpha: 1)
        body.strokeColor = NSColor(calibratedRed: 0.55, green: 0.06, blue: 0.10, alpha: 1); body.lineWidth = 1.2
        let top = SeasonLogic.hatBrimTop
        let band = CGMutablePath()
        band.move(to: CGPoint(x: -25, y: 0)); band.addQuadCurve(to: CGPoint(x: 25, y: 0), control: CGPoint(x: 0, y: 22))      // 下の縁（中ほどの高さ 11）
        band.addLine(to: CGPoint(x: 25, y: 9)); band.addQuadCurve(to: CGPoint(x: -25, y: 9), control: CGPoint(x: 0, y: 2 * top - 9))   // 上の縁（中ほどの高さ top）
        band.closeSubpath()
        let white = NSColor(calibratedRed: 0.99, green: 0.99, blue: 0.99, alpha: 1), edge = NSColor(calibratedRed: 0.72, green: 0.72, blue: 0.80, alpha: 1)
        let brim = SKShapeNode(path: band)
        brim.fillColor = white; brim.strokeColor = edge; brim.lineWidth = 1.2; brim.zPosition = 1
        for x in [-25.0, 25.0] {                                                                                          // 両端を丸く
            let cap = SKShapeNode(circleOfRadius: 4.6)
            cap.position = CGPoint(x: x, y: 4.5); cap.fillColor = white; cap.strokeColor = edge; cap.lineWidth = 1.2; cap.zPosition = 1
            hat.addChild(cap)
        }
        let cover = SKShapeNode(path: band)                                                                               // 両端の丸と帯のつなぎ目の線を消す
        cover.fillColor = white; cover.strokeColor = .clear; cover.zPosition = 1.5
        let pom = SKShapeNode(circleOfRadius: 5.4)
        pom.position = CGPoint(x: 29, y: 21)
        pom.fillColor = white; pom.strokeColor = edge; pom.lineWidth = 1.2; pom.zPosition = 1
        for n in [body, brim, cover, pom] { hat.addChild(n) }
        return root
    }

    /// しめ飾り：紅白の縄の輪（濃い赤の縁に、白をまだらに重ねてよじれて見せる）・上に赤い水引の蝶結びと金の結び目・下に白い紙垂（しで）2 枚・後ろに松の緑。
    /// 髪の右上に付ける髪飾りの大きさ（輪の外径 約 18、全体 約 24 × 32。頭の 1/4 ほど）。紙垂は髪の上に垂れ、顔にかからない長さ
    private static func makeShimenawa() -> SKNode {
        let root = SKNode()
        let red = NSColor(calibratedRed: 0.86, green: 0.12, blue: 0.16, alpha: 1)
        let redDark = NSColor(calibratedRed: 0.50, green: 0.05, blue: 0.09, alpha: 1)
        let white = NSColor(calibratedRed: 0.99, green: 0.99, blue: 0.99, alpha: 1)
        let gold = NSColor(calibratedRed: 1.0, green: 0.78, blue: 0.16, alpha: 1)
        let goldDark = NSColor(calibratedRed: 0.72, green: 0.48, blue: 0.05, alpha: 1)
        let pine = NSColor(calibratedRed: 0.13, green: 0.48, blue: 0.22, alpha: 1)
        let pineDark = NSColor(calibratedRed: 0.05, green: 0.30, blue: 0.12, alpha: 1)
        let paperEdge = NSColor(calibratedRed: 0.42, green: 0.45, blue: 0.62, alpha: 1)

        // 松（輪の後ろから、短い葉の束を扇のように）
        for (a, len) in [(-0.75, 10.5), (-0.28, 12.5), (0.28, 12.5), (0.75, 10.5)] {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 0, y: 5)); p.addLine(to: CGPoint(x: CGFloat(sin(a) * len), y: CGFloat(5 + cos(a) * len)))
            let edge = SKShapeNode(path: p); edge.strokeColor = pineDark; edge.lineWidth = 4.0; edge.lineCap = .round; edge.zPosition = -1.2
            let n = SKShapeNode(path: p); n.strokeColor = pine; n.lineWidth = 2.6; n.lineCap = .round; n.zPosition = -1
            root.addChild(edge); root.addChild(n)
        }
        // 紙垂（白いぎざぎざ。輪の下から 2 枚。長さ 11。髪の茶色の上で白く見える）
        for (x, drop) in [(-4.4, 0.0), (4.4, 1.6)] {
            let s = CGMutablePath()
            let pts: [(Double, Double)] = [(-3.6, 0), (3.6, 0), (3.6, -3.4), (1.0, -4.7), (3.6, -6.0), (3.6, -8.2), (1.0, -9.4), (3.6, -10.6),
                                           (-3.6, -10.6), (-3.6, -7.3), (-1.0, -6.0), (-3.6, -4.8)]
            s.move(to: CGPoint(x: pts[0].0, y: pts[0].1))
            for p in pts.dropFirst() { s.addLine(to: CGPoint(x: p.0, y: p.1)) }
            s.closeSubpath()
            let n = SKShapeNode(path: s); n.fillColor = white; n.strokeColor = paperEdge; n.lineWidth = 1.0
            n.position = CGPoint(x: x, y: -5.4 - drop); n.zPosition = -0.5; n.name = "shide"
            root.addChild(n)
        }
        // 紅白の縄の輪
        let ring = CGPath(ellipseIn: CGRect(x: -6.6, y: -6.6, width: 13.2, height: 13.2), transform: nil)
        let outline = SKShapeNode(path: ring); outline.strokeColor = redDark; outline.lineWidth = 6.2; outline.zPosition = 0
        let base = SKShapeNode(path: ring); base.strokeColor = red; base.lineWidth = 4.4; base.zPosition = 0.2
        let twist = SKShapeNode(path: ring.copy(dashingWithPhase: 0, lengths: [2.4, 3.2]))                                  // 白をまだらに重ねる
        twist.strokeColor = white; twist.lineWidth = 4.4; twist.lineCap = .butt; twist.zPosition = 0.4
        for n in [outline, base, twist] { n.fillColor = .clear; root.addChild(n) }
        // 水引の蝶結び（赤い 2 つの輪 + 金の結び目）。輪の上に置く
        for s in [-1.0, 1.0] {
            let loop = SKShapeNode(ellipseOf: CGSize(width: 8.0, height: 5.0))
            loop.position = CGPoint(x: CGFloat(s) * 4.6, y: 8.6); loop.zRotation = CGFloat(-s) * 0.5
            loop.fillColor = .clear; loop.strokeColor = red; loop.lineWidth = 2.4; loop.zPosition = 1
            let rim = SKShapeNode(ellipseOf: CGSize(width: 8.0, height: 5.0))
            rim.position = loop.position; rim.zRotation = loop.zRotation
            rim.fillColor = .clear; rim.strokeColor = redDark; rim.lineWidth = 4.0; rim.zPosition = 0.8
            root.addChild(rim); root.addChild(loop)
        }
        let knot = SKShapeNode(circleOfRadius: 2.7)
        knot.position = CGPoint(x: 0, y: 7.8); knot.fillColor = gold; knot.strokeColor = goldDark; knot.lineWidth = 0.9; knot.zPosition = 2
        root.addChild(knot)
        return root
    }
}

extension App {
    /// 季節の小物の見直し（Effects.swift の fxStart と 5 秒おきの見直しから）
    func seasonStart() { season.start() }
}
