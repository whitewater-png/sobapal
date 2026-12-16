// 案 24 持ち上げるとぶらぶら・投げられる
// ・ドラッグ中：直近の位置を数点ためて横の速さを出し、速さに合わせて体を少し傾ける（最大 ±12°、放すと戻る）
// ・放したとき：速さが 700pt/s 以上なら、その速さで飛んで今の画面の中へ落ちる。重力は Perch の落下と同じ 2400pt/s²。
//   左右のふちで 1 回だけ跳ね返り（横の速さは半分）、床（画面の下・Dock の上）か窓の上辺に着く。窓に乗るかどうかは Perch.afterDrop と同じ規則
// ・「じっとしている」設定・視差効果を減らすときは今まで通り（放した所で跳ねるだけ）。省エネ中は傾けない（揺れを出さない）
// ・飛んでいる間は App の tween（キー flight）で進めるので、描かないで待つ仕組み（IdleGovernor）は止まらない
import AppKit
import SpriteKit

// PURE-BEGIN 純粋な部分（速さの計算・傾き・跳ね返り・着地点）
enum TossPure {
    static let gravity = 2400.0                          // Perch.fall と同じ
    static let minSpeed = 700.0, maxSpeed = 2600.0       // 放したときの速さ（pt/s）の下限・上限
    static let bounce = 0.5                              // 左右のふちで跳ね返るときの速さの割合
    static let sampleWindow = 0.12                       // 速さを出すのに使う直近の秒数
    static let stale = 0.1                               // 最後の動きからこれより後に放したら、止まっていた扱い
    static let maxTilt = 12.0 * Double.pi / 180          // 傾きの最大（±12°）
    static let tiltFullSpeed = 1500.0                    // この横の速さで最大の傾き
    static let hop = 420.0                               // 床や窓の上から横に投げたとき、少し浮かせる上向きの速さ

    struct Sample: Equatable { var t: Double; var x: Double; var y: Double }

    /// 直近の位置から速さ（pt/s、y は上向きが正）。放す前に止まっていた・点が足りないときは 0
    static func velocity(_ s: [Sample], now: Double) -> (vx: Double, vy: Double) {
        guard let last = s.last, now - last.t <= stale else { return (0, 0) }
        guard let first = s.first(where: { last.t - $0.t <= sampleWindow }), last.t - first.t >= 0.016 else { return (0, 0) }
        let dt = last.t - first.t
        return ((last.x - first.x) / dt, (last.y - first.y) / dt)
    }

    /// 横の速さから体の傾き（ラジアン。進む向きへ上が傾く＝右へ動かすと時計回りの負）。±12° まで
    static func tilt(vx: Double) -> Double {
        max(-maxTilt, min(maxTilt, -vx / tiltFullSpeed * maxTilt))
    }

    static func shouldToss(speed: Double) -> Bool { speed >= minSpeed }

    struct Bounds { var xMin: Double, xMax: Double, ground: Double, ceiling: Double }   // キャラの左下（足もと）の動ける範囲
    struct Surface: Equatable { var y: Double; var lo: Double; var hi: Double }         // 窓の上辺の高さと、足の中心が入っていてよい x の範囲

    struct Plan {
        var x0: Double, y0: Double, vx: Double, vy: Double
        var tWall: Double?                               // 壁（左右のふち）に当たる時刻
        var vx2: Double                                  // 跳ね返ったあとの横の速さ
        var xWall: Double
        var xMin: Double, xMax: Double
        var duration: Double
        var landedOn: Int?                               // 乗った窓（surfaces の番号）。床なら nil
        var landY: Double
        var bounced: Bool { if let w = tWall { return w < duration }; return false }
        func xAt(_ t: Double) -> Double {
            guard let w = tWall, t > w else { return min(max(x0 + vx * t, xMin), xMax) }
            return min(max(xWall + vx2 * (t - w), xMin), xMax)                       // 2 回目の壁では止まる
        }
        func position(at t: Double) -> (x: Double, y: Double) {
            let t = min(max(t, 0), duration)
            if t >= duration { return (xAt(duration), landY) }
            return (xAt(t), y0 + vy * t - 0.5 * TossPure.gravity * t * t)
        }
        var end: (x: Double, y: Double) { position(at: duration) }
    }

    /// 放した位置と速さから、飛ぶ道筋を決める。範囲（bounds）の外にいたら先に中へ寄せる（別の画面へは飛ばさない）
    static func plan(start: (x: Double, y: Double), v: (vx: Double, vy: Double), bounds b: Bounds, width: Double, surfaces: [Surface]) -> Plan {
        let g = gravity
        let x0 = min(max(start.x, b.xMin), b.xMax)
        let y0 = min(max(start.y, b.ground), b.ceiling)
        var vx = v.vx, vy = v.vy
        let sp = hypot(vx, vy)
        if sp > maxSpeed { vx *= maxSpeed / sp; vy *= maxSpeed / sp }
        // 床や窓の上にいるなら、少し浮かせる（横に滑るだけ・下に叩くだけにならない）
        let cx0 = x0 + width / 2
        let grounded = y0 - b.ground < 2 || surfaces.contains { abs($0.y - y0) < 2 && cx0 >= $0.lo && cx0 <= $0.hi }
        if grounded { vy = max(vy, hop) }
        vy = min(vy, (2 * g * max(0, b.ceiling - y0)).squareRoot())                   // 頭が画面の上へ出ない
        // 左右のふち
        var tWall: Double?
        var xWall = x0
        let vx2 = -vx * bounce
        if abs(vx) > 1e-9 {
            let dist = vx > 0 ? b.xMax - x0 : x0 - b.xMin
            tWall = max(0, dist) / abs(vx)
            xWall = vx > 0 ? b.xMax : b.xMin
        }
        var plan = Plan(x0: x0, y0: y0, vx: vx, vy: vy, tWall: tWall, vx2: vx2, xWall: xWall, xMin: b.xMin, xMax: b.xMax,
                        duration: 0, landedOn: nil, landY: b.ground)
        // 下りで足もとの高さを横切る時刻（いちばん遅い解）。床はいつでも受け止める
        func descend(_ sy: Double) -> Double? {
            let disc = vy * vy + 2 * g * (y0 - sy)
            return disc < 0 ? nil : (vy + disc.squareRoot()) / g
        }
        var best = descend(b.ground) ?? 0
        var landed: Int?
        var landY = b.ground
        for (i, s) in surfaces.enumerated() where s.y > b.ground && s.y <= b.ceiling {
            guard let t = descend(s.y), t > 1e-6, t < best else { continue }
            let cx = plan.xAt(t) + width / 2
            if cx >= s.lo && cx <= s.hi { best = t; landed = i; landY = s.y }
        }
        plan.duration = best; plan.landedOn = landed; plan.landY = landY
        return plan
    }
}
// PURE-END

/// 案 24：ドラッグ中の傾きと、放したときに投げる
final class TossBox {
    weak var app: App?
    private var samples: [TossPure.Sample] = []
    private var angle = 0.0                               // いまの傾き（ラジアン）
    private var lastFrame: Double?
    private(set) var tossing = false                      // 投げて飛んでいる最中
    private(set) var lastPlan: TossPure.Plan?             // 確認用：直近に投げた道筋
    private(set) var lastEnd: CGPoint?                    // 確認用：直近に着いた位置と、窓に乗ったか
    private(set) var lastPerched = false
    var tilt: Double { angle }                            // 確認用：いまの傾き（ラジアン）
    static let hookKey = "toss-tilt"
    init(app: App) { self.app = app }

    var enabled: Bool { app?.defaults.object(forKey: "petToss") as? Bool ?? true }

    // MARK: ドラッグ中
    func begin() {
        samples = []; angle = 0; lastFrame = nil; tossing = false
        app?.cancelAnimation("toss-settle")                  // 放して戻している最中にまたつかんだら、戻す動きを止める（傾きを 2 か所が書いて震えないように）
        guard let app, enabled, !app.mo.reduced, !app.mo.eco else { return }       // 揺れは「じっとしている」・省エネのときは出さない
        app.onEachFrame(Self.hookKey) { [weak self] t in self?.frame(t) }
    }

    /// つかんで動かした先（キャラの左下・画面座標）。毎回の mouseDragged から
    func track(_ origin: CGPoint, now: Double = CACurrentMediaTime()) {
        samples.append(.init(t: now, x: Double(origin.x), y: Double(origin.y)))
        if samples.count > 24 { samples.removeFirst(samples.count - 24) }
    }

    func velocity(now: Double = CACurrentMediaTime()) -> (vx: Double, vy: Double) { TossPure.velocity(samples, now: now) }

    /// 描くたび（onEachFrame）に傾きを進める。t は確認用に与えられる（本番は CACurrentMediaTime の時刻）
    func frame(_ t: Double) {
        guard let app else { return }
        let dt = min(0.1, t - (lastFrame ?? t)); lastFrame = t
        let target = TossPure.tilt(vx: velocity(now: t).vx)
        angle += (target - angle) * (1 - pow(0.78, dt * 60))
        app.scene.pet.zRotation = CGFloat(angle)
    }

    /// 傾きを戻す（放したとき・つかまれたとき）。いまの傾きから 0.25 秒で戻す
    func settleTilt() {
        guard let app else { return }
        app.onEachFrame(Self.hookKey, nil)
        let from = angle; angle = 0; lastFrame = nil
        guard abs(from) > 0.002 else { app.scene.pet.zRotation = 0; return }
        if app.mo.reduced { app.scene.pet.zRotation = 0; return }
        app.animate("toss-settle", duration: 0.25, step: { [weak app] k in
            app?.scene.pet.zRotation = CGFloat(from * (1 - k) * (1 - k))
        }, done: { [weak app] in app?.scene.pet.zRotation = 0 })
    }

    // MARK: 放したとき
    /// 勢いがあれば投げて true（着地のあとの後始末も自分でやる）。投げないなら false（今まで通りの放し方）
    @discardableResult
    func release(now: Double = CACurrentMediaTime(), velocity vOverride: (vx: Double, vy: Double)? = nil) -> Bool {
        guard let app else { return false }
        let v = vOverride ?? velocity(now: now)
        samples = []
        guard enabled, !app.mo.reduced, TossPure.shouldToss(speed: hypot(v.vx, v.vy)),
              let s = app.petScreen?.visibleFrame else { return false }
        // 別の画面へは飛ばさない：いまの画面の可視範囲に収める
        let w = Double(app.petSize.width), h = Double(app.petSize.height)
        let b = TossPure.Bounds(xMin: Double(s.minX), xMax: Double(s.maxX) - w, ground: Double(s.minY), ceiling: Double(s.maxY) - h)
        guard b.xMax >= b.xMin, b.ceiling >= b.ground else { return false }
        // 窓の上辺（Perch がオンのときだけ。乗れる窓の規則は Perch と同じ：頭が画面の上へ出ない・見えている上辺に足の中心が入る）
        var surfaces: [TossPure.Surface] = []
        let wins: [PerchWindow] = app.perch.enabled ? app.perch.windows() : []
        for win in wins {
            guard let span = win.span else { continue }
            surfaces.append(.init(y: Double(win.frame.maxY), lo: Double(span.lowerBound), hi: Double(span.upperBound)))
        }
        let f = app.petFrame
        let plan = TossPure.plan(start: (Double(f.minX), Double(f.minY)), v: v, bounds: b, width: w, surfaces: surfaces)
        guard plan.duration > 0.05 else { return false }
        lastPlan = plan
        fly(plan, ground: b.ground)
        return true
    }

    private func fly(_ plan: TossPure.Plan, ground: Double) {
        guard let app else { return }
        tossing = true
        app.peek.leave()
        app.scene.play(.jumping)
        let dur = plan.duration
        app.animate("flight", duration: dur, step: { [weak self] k in
            guard let app = self?.app else { return }
            let p = plan.position(at: k * dur)
            app.movePet(to: CGPoint(x: p.x, y: p.y))
            app.scene.airHeight = CGFloat(p.y - ground)
        }, done: { [weak self] in self?.land() })
    }

    private func land() {
        tossing = false
        guard let app else { return }
        app.scene.airHeight = 0
        app.clampToScreen()
        app.perch.afterDrop()                              // 窓の上辺なら乗る（落としたときと同じ規則）
        lastEnd = app.petOrigin; lastPerched = app.perch.perched
        app.savePosition()
        app.scene.play(.jumping, loops: 1)
        app.scene.squash(0.12)
        app.updateRate()
    }
}
