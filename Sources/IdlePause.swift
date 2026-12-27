// 止まっている間は描かない（案 2）。待機中に「見た目が変わるときだけ」描く。
// ・設定 petIdlePause（Bool、既定 true。設定画面の「表示」に出る）。false なら今まで通り毎回描く（戻し道）
// ・待機のコマ送りを SKAction ではなく「次に替わる時刻」で自前に進める（描かない間も、次に替わる時刻が分かるように）
// ・呼吸の揺れは 1 画素ずつの段階に丸め、段が変わる時刻だけ描く
// ・クリック透過・目で追う・頭なで・重なりフェード・回避は、描画ではなくマウスの動き（許可の要らない NSEvent の監視）と
//   短いタイマー（マウスがキャラの近くにいる間だけ）で動かす。キー入力の監視は使わない
// ・止めないとき：動いている間（tween）・ドラッグ中・窓に乗っている間・なめらか表示・吹き出しが出ている間・眠っている間・
//   体を動かす演出の最中・フェード中・目で追う動きの最中・マウスがキャラの近くで動いている間
// ・取りこぼしの保険：止まっていても 1 秒に 1 回は必ず描く。予備のタイマーも止まりすぎを見張る
import AppKit

// PURE-BEGIN
enum IdlePure {
    static let heartbeat = 1.0                       // 止まっていても、最大この秒数ごとに 1 回は描く
    static let jitterRange = 0.35                    // コマの長さのゆらぎ（SKAction.wait(forDuration:withRange:) と同じ ±17.5%）

    /// コマの長さ d に、0〜1 の乱数 u でゆらぎを付ける
    static func jittered(_ d: Double, unit u: Double) -> Double { d * (1 + jitterRange * (min(max(u, 0), 1) - 0.5)) }

    /// 時刻 now までにコマを進める。durs は 1 周の各コマの長さ、rnd は 0..<1 の乱数。
    /// 返すのは「いまのコマの番号」「次に替わる時刻」「進んだか」。長く止まっていたら追いつかず、いまから数え直す
    static func advance(index: Int, next: Double, now: Double, durs: [Double], rnd: () -> Double) -> (index: Int, next: Double, advanced: Bool) {
        guard !durs.isEmpty, now >= next else { return (index, next, false) }
        var i = index, n = next, steps = 0
        while now >= n && steps < 32 { i = (i + 1) % durs.count; n += jittered(durs[i], unit: rnd()); steps += 1 }
        if now >= n { n = now + durs[i] }
        return (i, n, true)
    }

    /// 呼吸の段（縦の伸び縮みを、画面の 1 画素ずつに丸めた値）。heightPx はキャラの高さ（画素）
    static func breathLevel(t: Double, amp: Double, period: Double, heightPx: Double) -> Int {
        guard amp > 0, period > 0, heightPx > 0 else { return 0 }
        return Int((amp * heightPx * sin(t * 2 * .pi / period)).rounded())
    }
    /// t より後で、呼吸の段が変わる最初の時刻（5ms 刻みで探す）。1 周のあいだ変わらなければ nil
    static func breathNextChange(after t: Double, amp: Double, period: Double, heightPx: Double) -> Double? {
        let l0 = breathLevel(t: t, amp: amp, period: period, heightPx: heightPx)
        var s = t + 0.005
        let end = t + max(period, 0) + 0.02
        while s < end {
            if breathLevel(t: s, amp: amp, period: period, heightPx: heightPx) != l0 { return s }
            s += 0.005
        }
        return nil
    }

    /// 次に描く時刻。コマが替わる時刻・呼吸の段が変わる時刻・最後に描いてから heartbeat 秒後のうち、いちばん早いもの（いま以前なら now）
    static func nextDraw(now: Double, calmNext: Double?, breathNext: Double?, lastDraw: Double, heartbeat: Double = IdlePure.heartbeat) -> Double {
        var n = lastDraw + heartbeat
        if let c = calmNext { n = min(n, c) }
        if let b = breathNext { n = min(n, b) }
        return max(n, now)
    }

    /// 描き続ける理由（どれか 1 つでもあれば止めない）
    struct Busy: Equatable {
        var tweens = false          // 歩く・跳ぶ・落ちるなどの動き
        var dragging = false, pressed = false
        var hooks = false           // 窓に乗っている間の毎フレーム追従
        var overlay = false         // なめらか表示
        var bubble = false          // 吹き出しが出ている間
        var sleeping = false        // 眠っている間（z が浮かぶ）
        var actions = false         // 体をつぶす・前の絵を重ねる・回数つきの動き
        var fading = false          // 重なりフェードの最中
        var easing = false          // 目で追う（9 行の絵のかたむけ）の最中
        var pointer = false         // マウスがキャラの近くで動いている間
        var any: Bool { tweens || dragging || pressed || hooks || overlay || bubble || sleeping || actions || fading || easing || pointer }
    }
    /// 止めてよいか。設定がオフなら止めない（今まで通り毎回描く）
    static func mayPause(enabled: Bool, busy: Busy) -> Bool { enabled && !busy.any }

    // 描画の立て直し：isPaused を false に戻しても、SpriteKit がそのまま 1 回も描かなくなることがある
    // （2026-12 実測。止める・起こすを繰り返すと、数十回に 1 回ほど。キャラが滑るだけでコマが進まず「固まる」）
    static let stallLimit = 1.0                      // 止めていないのに、これだけ描かれなければ立て直す
    static let kickGap = 2.0                         // 立て直しは、この秒数に 1 回まで
    /// 立て直すか。止めていない（paused でない）・最後に描いた（または止めていたのを起こした）時刻から stallLimit 秒より長い・
    /// 前の立て直しから kickGap 秒より長い。起こした時刻も数えるのは、止めていた間（最長 heartbeat 秒）を「描かれない」と数えないため
    static func needsKick(paused: Bool, now: Double, lastDraw: Double, lastWake: Double, lastKick: Double) -> Bool {
        !paused && now - max(lastDraw, lastWake) > stallLimit && now - lastKick > kickGap
    }

    // 予備タイマー（backupTimer）の間隔
    static let backupFastInterval = 0.1
    static let backupSlowInterval = 0.5

    /// 予備タイマーの間隔。省電力停止中または非表示中で、動き・フック・押下・立て直し待ちが無ければ 0.5 秒、それ以外は 0.1 秒
    static func backupInterval(paused: Bool, concealed: Bool, hasTweens: Bool, hasHooks: Bool, pressed: Bool, kickPending: Bool) -> Double {
        if (paused || concealed) && !hasTweens && !hasHooks && !pressed && !kickPending {
            return backupSlowInterval
        }
        return backupFastInterval
    }
}
// PURE-END

final class IdleGovernor {
    weak var app: App?
    init(app: App) { self.app = app }

    private(set) var enabled = false
    private(set) var paused = false
    private(set) var pauseCount = 0, wakeCount = 0       // 確認用：止めた回数・起こした回数
    private var token = 0                                // 起こされたら、止める予約を取り消すための番号
    private var wakeTimer: Timer?
    private var wakeAt = 0.0
    private var lastDraw = CACurrentMediaTime()
    private var lastWake = -Double.infinity              // 止めていたのを最後に起こした時刻（描画の立て直しで、止めていた間を数えないため）
    private var holdUntil = 0.0                          // この時刻まではマウスの動きに合わせて描き続ける
    private var monitors: [Any] = []
    private var nearTimer: Timer?
    private var lastPointer = 0.0, lastPointerTick = CACurrentMediaTime()
    private var lastMouse: CGPoint?
    private(set) var pointerSteps = 0                    // 確認用：マウスの動きで判定を進めた回数
    private(set) var meltypeYielding = false             // Meltype Zenzai 推論中の GPU 協調休止ヒント

    /// Meltype の Zenzai 推論・変換中に Metal GPU を譲る協調ヒント（#3）。
    func setMeltypeYield(_ yielding: Bool) {
        guard yielding != meltypeYielding else { return }
        meltypeYielding = yielding
        if yielding && enabled && !paused {
            if let app, !app.hasTweens, app.view?.dragging != true, app.view?.pressed != true {
                paused = true; pauseCount += 1; kickPending = false
                app.view?.isPaused = true
                app.updateBackupClock()
            }
        } else if !yielding && paused {
            wake()
        }
    }

    // MARK: 設定（petIdlePause。MotionKit.refresh から）
    func configure(enabled on: Bool) {
        guard on != enabled else { return }
        enabled = on
        if let scene = app?.scene {
            scene.timeDriven = on; scene.quantizeBreath = on
            scene.adoptDriving()                          // いまの待機ループを、新しい進め方で作り直す
        }
        if on { startMonitors() } else { stopMonitors(); wake() }
    }

    // MARK: 起こす・止める
    /// 見た目が変わるかもしれないとき（絵が替わる・動き出す・設定が変わるなど）に呼ぶ。動いている間は何もしないのと同じ
    func wake() {
        if meltypeYielding, let app, !app.hasTweens, app.view?.dragging != true, app.view?.pressed != true { return }
        token &+= 1
        wakeTimer?.invalidate(); wakeTimer = nil
        if kickPending { kickPending = false; if !paused { app?.view?.isPaused = false } }   // 立て直しの途中なら戻す
        guard paused else { return }
        paused = false; wakeCount += 1; lastWake = CACurrentMediaTime()
        app?.view?.isPaused = false
        app?.updateBackupClock()
    }

    /// 1 回描き終わるたびに呼ばれる（PetScene.update の最後）。止めてよければ、次に描く時刻まで止める
    func frameEnd(mouse: CGPoint? = nil) {                  // mouse は確認用（マウス位置を与えて試す）
        let now = CACurrentMediaTime()
        lastDraw = now
        guard enabled, let app, let scene = app.scene, app.view != nil else { return }
        // 歩き終わりにキャラがマウスの真下に来た・起動したときからマウスが上にある、などでもイベントは来ないので、
        // 保険の描画のたびに「マウスが近くなら近くのタイマーを起こす」（perf-1）
        if app.panel != nil { startNearTimerIfNeeded(mouse ?? NSEvent.mouseLocation, app.petFrame) }
        let state = busy(now)
        guard IdlePure.mayPause(enabled: enabled, busy: state) else { wakeTimer?.invalidate(); wakeTimer = nil; return }
        let next = IdlePure.nextDraw(now: now, calmNext: scene.calmDeadline, breathNext: scene.breathNextChange(now: now), lastDraw: now)
        schedule(at: next, now: now)
        let mine = token
        // 描き終わったあとで止める（いまの 1 回を描かせてから）。そのあいだに起こされたら取り消す
        RunLoop.main.perform(inModes: [.common]) { [weak self] in self?.pauseNow(token: mine) }
    }

    private func pauseNow(token t: Int) {
        guard enabled, t == token, !paused, let view = app?.view else { return }
        paused = true; pauseCount += 1; kickPending = false  // 本当に止める（立て直しの戻しは要らなくなる）
        view.isPaused = true
        app?.updateBackupClock()
    }

    private func schedule(at next: Double, now: Double) {
        wakeTimer?.invalidate()
        wakeAt = next
        let timer = Timer(fire: Date(timeIntervalSinceNow: max(0, next - now)), interval: 0, repeats: false) { [weak self] _ in self?.wake() }
        timer.tolerance = 0.005
        RunLoop.main.add(timer, forMode: .common)
        wakeTimer = timer
    }

    /// 止めている間の見張り（予備のタイマーから 0.1 秒おき）。起こす時刻をだいぶ過ぎても止まったままなら、強制的に起こす
    func watchdog() {
        guard paused, CACurrentMediaTime() > wakeAt + 0.5 else { return }
        wake()
    }

    /// 描画が戻らないときの立て直し（予備のタイマーから。画面がスリープ・隠している間は呼ばれない）。
    /// 止めていないのに 1 秒より長く 1 回も描かれていなければ、いったん止めて、次の回（予備のタイマーの次の回か wake）で戻す
    /// （こうすると描き始める。実測）。戻すのを DispatchQueue.main.async にしないのは、主キューの処理の中で入れ子のループ
    /// （確認ダイアログなど）が回っている間は走らず、止めたまま残るため。予備のタイマーは .common なので、その間も回る
    private(set) var kickCount = 0                       // 確認用：立て直した回数
    private(set) var kickPending = false                 // 立て直しで止めて、まだ戻していない
    private var lastKick = -Double.infinity
    func renderWatchdog(now: Double = CACurrentMediaTime()) {
        guard let app, let view = app.view else { return }
        if kickPending {                                     // 前の回に止めた分を戻す（そのあいだに本当に止めたのなら、止めたまま）
            kickPending = false
            if !paused { view.isPaused = false }
            app.updateBackupClock()
            return
        }
        guard app.panel?.isVisible == true, !view.isPaused,
              IdlePure.needsKick(paused: paused, now: now, lastDraw: lastDraw, lastWake: lastWake, lastKick: lastKick) else { return }
        lastKick = now; kickCount += 1
        kickPending = true
        view.isPaused = true
        app.updateBackupClock()
    }
    /// 最後に描いた時刻（確認用）
    var lastDrawTime: Double { lastDraw }

    /// いま描き続ける理由（確認用）
    func busyNow() -> IdlePure.Busy { busy(CACurrentMediaTime()) }
    private func busy(_ now: Double) -> IdlePure.Busy {
        guard let app, let scene = app.scene, let view = app.view else { return IdlePure.Busy(tweens: true) }
        return IdlePure.Busy(tweens: app.hasTweens, dragging: view.dragging, pressed: view.pressed, hooks: app.hasFrameHooks,
                             overlay: app.overlay, bubble: app.bubble.isVisible, sleeping: scene.sleeping, actions: scene.hasActiveActions,
                             fading: app.mo.fading, easing: scene.gazeEasing, pointer: now < holdUntil)
    }

    // MARK: マウス（描画と切り離した判定）
    private func startMonitors() {
        guard monitors.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: globalHandler) { monitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: mask, handler: localHandler) { monitors.append(l) }
    }
    /// 監視のハンドラ（登録する本体）。名前をつけて、確認用に外から呼べるようにしてある。
    /// global は他アプリ宛てのイベント（試験では作れないので、ハンドラをそのまま呼ぶ）、local は自分の窓宛て（NSApp.sendEvent で届く）
    private(set) lazy var globalHandler: (NSEvent) -> Void = { [weak self] _ in self?.pointerEvent() }
    private(set) lazy var localHandler: (NSEvent) -> NSEvent? = { [weak self] e in self?.pointerEvent(); return e }
    private func stopMonitors() {
        for m in monitors { NSEvent.removeMonitor(m) }
        monitors = []
        nearTimer?.invalidate(); nearTimer = nil
    }

    /// マウスが動いた。止まっているときは、描画の代わりにここで判定を進める（60 回/秒まで）。
    /// 入口はここ 1 つ：他アプリ宛ての global 監視・体の上の tracking area（PetView.onPointer）・案 19 のホバーもここへ来る。
    /// mouse は確認用（マウス位置を与えて試す。省略すると本物の位置）
    func pointerEvent(mouse: CGPoint? = nil) {
        let now = CACurrentMediaTime()
        guard enabled, now - lastPointer >= 0.016 else { return }
        lastPointer = now
        pointerStep(now, at: mouse)
    }

    /// mouse は確認用（マウス位置を与えて、止まったままの判定を試す）。省くと本物のマウス位置
    func pointerStep(_ now: Double = CACurrentMediaTime(), at mouse: CGPoint? = nil) {
        guard enabled, let app, app.scene != nil, app.panel != nil else { return }
        let dt = min(0.1, now - lastPointerTick); lastPointerTick = now
        pointerSteps += 1
        let m = mouse ?? NSEvent.mouseLocation, f = app.petFrame
        let moved = m != lastMouse; lastMouse = m
        // 目で追う：マウスが目で追う範囲の中で動いているあいだは、描いて追いかける。止まったら 0.4 秒後に止める
        // （近くのタイマーが 30 回/秒で呼んでも、マウスが動いていなければ延ばさない）
        if app.gazeOn, moved, f.insetBy(dx: -520, dy: -520).contains(m) { holdUntil = now + 0.4; wake() }
        if paused { app.pointerTick(dt, mouse: mouse) }   // 動いているときは、描くたびの処理（frame）が同じことをする
        // キャラの近くでは、イベントが来なくても追えるよう短いタイマーで見る（透明な所と体のあいだの出入りなど）
        if f.insetBy(dx: -30, dy: -30).contains(m) {
            startNearTimerIfNeeded(m, f)
        } else if app.view?.pressed != true {             // 離れたら止める（つかんでいる間は残す）
            nearTimer?.invalidate(); nearTimer = nil
        }
    }

    /// マウスがキャラの近く（30pt 以内）なら近くのタイマーを起こす（pointerStep と、保険の描画 frameEnd から）
    private func startNearTimerIfNeeded(_ m: CGPoint, _ f: CGRect) {
        guard nearTimer == nil, f.insetBy(dx: -30, dy: -30).contains(m) else { return }
        let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.nearTick() }
        t.tolerance = 0.01
        RunLoop.main.add(t, forMode: .common)
        nearTimer = t
    }

    /// 確認用：マウスの監視の数（オンなら global と local の 2 つ、オフなら 0）・近くのタイマーが動いているか
    var monitorCount: Int { monitors.count }
    var nearTimerActive: Bool { nearTimer != nil }

    private func nearTick() {
        guard enabled, let app else { nearTimer?.invalidate(); nearTimer = nil; return }
        if !app.petFrame.insetBy(dx: -30, dy: -30).contains(NSEvent.mouseLocation), app.view?.pressed != true {
            nearTimer?.invalidate(); nearTimer = nil; return
        }
        pointerStep()
    }
}

extension App {
    /// 描かなくても、マウスの動きで進める判定（クリック透過・目で追う・頭なで・重なりフェード・回避）
    /// mouse は確認用（マウス位置を与えて試す。省略すると本物の位置）
    func pointerTick(_ dt: TimeInterval, mouse: CGPoint? = nil) {
        guard panel != nil, scene != nil, view != nil else { return }
        mo.syncIfNeeded()
        mo.tick(dt, mouse: mouse); gazeTick(dt, mouse: mouse); hitTest(at: mouse)
        touchTick(dt, mouse: mouse)                            // 案 19・23：ホバーの吹き出し・画面のはしでひょっこり（Touch.swift）
        cursorFollow.tick(mouse: mouse)                        // 描画停止中でもマウス移動で追従を起こす
        if view.pressed || view.dragging { idle.wake() }       // 押された・つかまれたら、描いて動きに付き合う
    }
}
