// カーソルについていく（右下に待機）。設定 cursorFollow（既定オフ、docs/TYPE_FOLLOW.md）。
// マウスカーソルが一定距離（startDistance）以上動くと、少し遅れて（followDelay）歩き／小走りでカーソルの右下へ移動して停止する。
// 操作や文字を読む邪魔にならないよう、右下に入らない画面端では 左下 → 右上 → 左上 の順にカーソルに被らない位置へ避ける。
// ドラッグ・ボタン押下中・キャラの体の上に乗っている間・入力欄のそばへ移動中／タイピング中は割り込まない。
// 画面の描画を休んでいる間（IdlePause）でも App.pointerTick 経由で通知を受け、動き出すときだけ描画を起こす。
import AppKit

// PURE-BEGIN
enum CursorFollowLogic {
    static let gapX: CGFloat = 34                  // カーソル先端からキャラ左端までの横余白（右下）
    static let gapY: CGFloat = 24                  // カーソル先端からキャラ上端までの縦余白（右下）
    static let startDistance: CGFloat = 90         // この距離より大きく動いたら追従を始める（キャラへ触りに行く 42〜60pt では逃げない）
    static let immediateDistance: CGFloat = 200    // これ以上大きく動いたら遅延を短くして素早く追う
    static let followDelay: Double = 0.18          // 動き出しの待ち時間（秒）。少し遅れてすっとついてくる
    static let quickDelay: Double = 0.06           // 大きく動いたときの短い待ち時間（秒）
    static let typingHold: Double = 3.0            // タイピング直後、この秒数は入力欄優先でカーソル追従を控える
    static let arriveEpsilon: CGFloat = 1.5        // 到着とみなす距離（pt）
    static let flipThreshold: CGFloat = 12         // 歩行中の左右反転チャタリング防止（pt）
    static let baseSpeed: Double = 280             // 追従の基本速度（pt/s。walkSpeed 設定の 5 段階に比例）
    static let maxSpeed: Double = 680              // 遠くへ動いたときの最高速度（pt/s）
    static let minSpeed: Double = 90               // 到着直前の最低速度（pt/s）
    static let slowRadius: CGFloat = 140           // 目標からこの距離以内で滑らかに減速する
    static let pointerSafeMargin: CGFloat = 12     // 狭い画面でクランプする際、カーソルから最低限離したい余白

    /// カーソル位置 m に対するキャラの停止位置（キャラの左下）。
    /// 優先順位：右下 → 左下 → 右上 → 左上。どれも完全に収まらない狭い画面では、カーソルから最も遠い側へ収める
    static func target(mouse m: CGPoint, size s: CGSize, visible v: CGRect) -> CGPoint? {
        guard m.x.isFinite, m.y.isFinite, s.width > 0, s.height > 0, v.width >= s.width, v.height >= s.height else { return nil }
        let candidates: [CGPoint] = [
            CGPoint(x: m.x + gapX, y: m.y - gapY - s.height),              // 1. 右下（基本の停止位置）
            CGPoint(x: m.x - gapX - s.width, y: m.y - gapY - s.height),    // 2. 左下（右端で入らないとき）
            CGPoint(x: m.x + gapX, y: m.y + gapY),                         // 3. 右上（下端で入らないとき）
            CGPoint(x: m.x - gapX - s.width, y: m.y + gapY),               // 4. 左上（右下隅など）
        ]
        for p in candidates {
            if fits(origin: p, size: s, in: v) { return p }
        }
        // 画面が非常に狭く 4 象限のどれもそのまま入らない場合：クランプ候補のうちカーソルと重ならない／最も遠いものを選ぶ
        let clamped = candidates.map { clamp(origin: $0, size: s, in: v) }
        return clamped.max { a, b in score(origin: a, size: s, mouse: m) < score(origin: b, size: s, mouse: m) }
    }

    private static func fits(origin p: CGPoint, size s: CGSize, in v: CGRect) -> Bool {
        p.x >= v.minX && p.x + s.width <= v.maxX && p.y >= v.minY && p.y + s.height <= v.maxY
    }

    private static func clamp(origin p: CGPoint, size s: CGSize, in v: CGRect) -> CGPoint {
        CGPoint(x: min(max(p.x, v.minX), v.maxX - s.width),
                y: min(max(p.y, v.minY), v.maxY - s.height))
    }

    private static func score(origin p: CGPoint, size s: CGSize, mouse m: CGPoint) -> CGFloat {
        let r = CGRect(origin: p, size: s)
        let dx = max(r.minX - m.x, 0, m.x - r.maxX)
        let dy = max(r.minY - m.y, 0, m.y - r.maxY)
        let edgeDist = hypot(dx, dy)
        let clearBonus: CGFloat = edgeDist >= pointerSafeMargin ? 1000 : 0
        return clearBonus + edgeDist + hypot(r.midX - m.x, r.midY - m.y) * 0.01
    }

    /// 追従を始めるべきか。基準位置から startDistance より離れ、かつカーソルがキャラの体の上に乗っていないとき
    static func shouldStart(anchor: CGPoint?, mouse m: CGPoint, petFrame f: CGRect) -> Bool {
        if f.contains(m) { return false }
        guard let anchor else { return hypot(m.x - f.midX, m.y - f.midY) > startDistance }
        return hypot(m.x - anchor.x, m.y - anchor.y) > startDistance
    }

    /// 動き出しの待ち時間（大きく動いたときは短め）
    static func delay(anchor: CGPoint?, mouse m: CGPoint) -> Double {
        guard let anchor else { return followDelay }
        return hypot(m.x - anchor.x, m.y - anchor.y) >= immediateDistance ? quickDelay : followDelay
    }

    /// 1 フレームの移動ステップ（現在地・目標・経過秒・速度倍率）→ 次の位置と到着したか・進行速度
    static func step(current: CGPoint, target: CGPoint, dt: Double, speedScale: Double) -> (next: CGPoint, arrived: Bool, speed: Double) {
        let dx = target.x - current.x, dy = target.y - current.y
        let dist = hypot(dx, dy)
        if dist <= arriveEpsilon || !dist.isFinite { return (target, true, 0) }
        let clampedDt = min(max(dt, 0.001), 0.1)
        let scale = max(0.5, min(2.0, speedScale))
        // 遠いときは少し速く小走り、近づいたら滑らかに減速（5 段階の速度設定をしっかり反映）
        let farBoost = Double(max(0, dist - slowRadius)) * 1.1 * scale
        let cruise = min(maxSpeed * scale, baseSpeed * scale + farBoost)
        let slowFactor = min(1.0, Double(dist / slowRadius))
        let speed = max(minSpeed * scale, cruise * (0.28 + 0.72 * slowFactor))
        let travel = CGFloat(speed * clampedDt)
        if travel >= dist { return (target, true, speed) }
        let nx = current.x + dx / dist * travel
        let ny = current.y + dy / dist * travel
        return (CGPoint(x: nx, y: ny), false, speed)
    }

    /// 歩行中の向き（右: 1, 左: -1, 維持: 0）。真上・真下付近のチャタリングを防ぐ
    static func facing(dx: CGFloat) -> Int {
        if dx > flipThreshold { return 1 }
        if dx < -flipThreshold { return -1 }
        return 0
    }
}
// PURE-END

final class CursorFollowBox {
    weak var app: App?
    static let key = "cursorFollow"
    init(app: App) { self.app = app }

    var enabled: Bool { app?.defaults.object(forKey: Self.key) as? Bool ?? false }
    private(set) var moving = false
    private(set) var anchor: CGPoint?
    private var targetPos: CGPoint?
    private var pendingTimer: Timer?
    private var lastFrameAt: TimeInterval?
    private var lastFacing: Int = 1

    /// 確認用差し替え口
    var pressedButtons: () -> Int = { NSEvent.pressedMouseButtons }
    var now: () -> Double = { ProcessInfo.processInfo.systemUptime }

    /// 追従移動を止める（つかむ・呼ぶ・画面を移る・設定オフ・入力欄へ跳ぶなど）
    func cancel(resetAnchor: Bool = true) {
        pendingTimer?.invalidate(); pendingTimer = nil
        lastFrameAt = nil
        if resetAnchor { anchor = nil }
        guard moving else { return }
        moving = false
        targetPos = nil
        guard let app else { return }
        app.onEachFrame("cursorFollow", nil)
        app.scene?.walkRate = 1
        if app.scene?.motion.walking == true { app.scene?.play(app.scene.rest) }
        app.updateRate()
    }

    /// ドラッグ終了など、ユーザーがキャラの位置を決めた直後に現在のマウス位置を基準にする
    func setAnchor(_ mouse: CGPoint? = nil) {
        pendingTimer?.invalidate(); pendingTimer = nil
        anchor = mouse ?? NSEvent.mouseLocation
    }

    /// 毎フレーム（App.frame）および描画停止中のマウス通知（App.pointerTick）から呼ばれる
    func tick(mouse: CGPoint? = nil) {
        guard let app else { return }
        guard enabled else {
            if moving || pendingTimer != nil { cancel() }
            return
        }
        let m = mouse ?? NSEvent.mouseLocation
        if let _ = closedGate() {
            if moving || pendingTimer != nil { cancel(resetAnchor: false) }
            return
        }
        // 入力欄追従の直後（タイピング中）は入力欄を優先し、大きくマウスを動かしたときだけ引き継ぐ
        if app.typeFollow.recentlyTyped(within: CursorFollowLogic.typingHold) {
            if !CursorFollowLogic.shouldStart(anchor: anchor, mouse: m, petFrame: app.petFrame) {
                return
            }
        }
        if moving {
            // 移動中にさらにカーソルが動いたら、目標を滑らかに更新する
            if let dest = computeTarget(for: m, app: app) {
                targetPos = dest
                anchor = m
            }
            return
        }
        if anchor == nil { anchor = m; return }
        guard CursorFollowLogic.shouldStart(anchor: anchor, mouse: m, petFrame: app.petFrame) else {
            if pendingTimer != nil { pendingTimer?.invalidate(); pendingTimer = nil }
            return
        }
        // まだ開始予約が無ければ、少し遅れてすっと動き出すタイマーをセット
        if pendingTimer == nil {
            let delay = CursorFollowLogic.delay(anchor: anchor, mouse: m)
            let t = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
                self?.pendingTimer = nil
                self?.beginMoveIfReady()
            }
            t.tolerance = 0.02
            RunLoop.main.add(t, forMode: .common)
            pendingTimer = t
        }
    }

    private func beginMoveIfReady(mouse: CGPoint? = nil) {
        guard let app, enabled, closedGate() == nil else { return }
        let m = mouse ?? NSEvent.mouseLocation
        guard CursorFollowLogic.shouldStart(anchor: anchor, mouse: m, petFrame: app.petFrame) else { return }
        guard let dest = computeTarget(for: m, app: app) else { return }
        if hypot(dest.x - app.petOrigin.x, dest.y - app.petOrigin.y) <= CursorFollowLogic.arriveEpsilon {
            anchor = m
            return
        }
        // 入力欄のそばへ移動中・待機中だったなら、マウス操作へ引き継ぐ
        app.typeFollow.cancelFlight()
        app.typeFollow.handOffToCursor()
        if app.strolling { app.stopStroll() }
        app.perch.detach()

        targetPos = dest
        anchor = m
        moving = true
        lastFrameAt = CACurrentMediaTime()
        let dx = dest.x - app.petOrigin.x
        let dir = CursorFollowLogic.facing(dx: dx)
        if dir != 0 { lastFacing = dir }
        app.scene.walkRate = 0.5
        app.scene.play(lastFacing >= 0 ? .right : .left)
        app.idle.wake()
        app.onEachFrame("cursorFollow") { [weak self] t in self?.advance(t) }
        app.updateRate()
    }

    private func advance(_ t: TimeInterval) {
        guard let app, moving, enabled else { cancel(); return }
        if closedGate() != nil { cancel(resetAnchor: false); return }
        let m = NSEvent.mouseLocation
        if !app.petFrame.contains(m), let updated = computeTarget(for: m, app: app) {
            targetPos = updated
            anchor = m
        }
        guard let dest = targetPos else { cancel(); return }
        let dt = lastFrameAt.map { max(0.001, min(0.1, t - $0)) } ?? (1.0 / 60.0)
        lastFrameAt = t

        let cur = app.petOrigin
        let speedSetting = max(0.5, min(2.0, app.mo.walkSpeed / 90.0))
        let res = CursorFollowLogic.step(current: cur, target: dest, dt: dt, speedScale: speedSetting)
        let dx = dest.x - cur.x
        let dir = CursorFollowLogic.facing(dx: dx)
        if dir != 0 && dir != lastFacing {
            lastFacing = dir
            app.scene.play(dir > 0 ? .right : .left)
        } else if !app.scene.motion.walking {
            app.scene.play(lastFacing >= 0 ? .right : .left)
        }
        let rate = CGFloat(max(0.45, min(2.4, res.speed / 130.0)))
        app.scene.walkRate = rate
        app.movePet(to: res.next)

        if res.arrived {
            moving = false
            targetPos = nil
            lastFrameAt = nil
            app.onEachFrame("cursorFollow", nil)
            app.scene.walkRate = 1
            app.scene.play(app.scene.rest)
            app.savePosition()
            app.updateRate()
        }
    }

    private func computeTarget(for m: CGPoint, app: App) -> CGPoint? {
        let screen = NSScreen.screens.first(where: { $0.frame.contains(m) }) ?? app.petScreen ?? NSScreen.screens.first
        guard let vis = screen?.visibleFrame else { return nil }
        return CursorFollowLogic.target(mouse: m, size: app.petSize, visible: vis)
    }

    /// 閉じている門の名前（開いていれば nil）
    func closedGate() -> String? {
        guard let app, let view = app.view, let scene = app.scene else { return "app" }
        if view.dragging || view.pressed || view.rightPressed || view.trackpadClock { return "pressed" }
        if pressedButtons() != 0 { return "mouseDown" }
        if app.mo.concealed { return "concealed" }
        if app.mo.reduced { return "reduced" }
        if scene.sleeping { return "sleeping" }
        if scene.rest != .idle { return "rest" }
        if !moving && !(scene.motion == .idle || scene.motion.walking) { return "motion" }
        if app.perch.inFlight { return "flight" }
        if app.peek.waiting { return "peek" }
        if app.typeFollow.flying { return "typeFollow" }
        return nil
    }
}
