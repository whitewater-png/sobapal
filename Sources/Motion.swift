// 動きまわり：大きさ・透明度・一時隠し・端避難・クリック透過・回避・重なりフェード・画面共有時の非表示・
// 省電力と「動きを減らす」・最前面・画面の選択と切断・散歩/おしゃべりの頻度と速さ・性格・頭なで/長押し。
// 設定は UserDefaults（petScale petOpacity petPass petFade petDodge petEco petStill petTop petShareHide
// walkSpeed walkRate chatRate petMood）。App への口は main.swift の App 末尾（mo / refreshAppearance など）
import AppKit

// PURE-BEGIN
enum MotionPure {
    static let scaleRange = 0.5...1.8, opacityRange = 0.25...1.0
    static let speedRange = 0.5...2.0, walkRateRange = 0.0...2.0, chatRateRange = 0.25...2.0
    static let longPress = 0.6                      // 長押しとみなす秒数

    static func clamp(_ v: Double, _ r: ClosedRange<Double>, def: Double) -> Double {
        v.isFinite ? min(max(v, r.lowerBound), r.upperBound) : def
    }

    // 性格 0いつも通り 1おっとり 2元気 3甘えん坊 4しっかり者 5無口（範囲外はいつも通り）
    struct Mood { let walk: Double, chat: Double, speed: Double }
    static func mood(_ m: Int) -> Mood {
        switch m {
        case 1: return Mood(walk: 0.6, chat: 0.8, speed: 0.75)
        case 2: return Mood(walk: 1.5, chat: 1.4, speed: 1.25)
        case 3: return Mood(walk: 0.8, chat: 1.5, speed: 1.0)
        case 4: return Mood(walk: 1.0, chat: 0.8, speed: 1.0)
        case 5: return Mood(walk: 1.0, chat: 0.25, speed: 1.0)
        default: return Mood(walk: 1, chat: 1, speed: 1)
        }
    }
    /// tick 秒おきの判定で散歩を始める確率（頻度 1・いつも通りなら 12 秒に 1 回の割合）
    static func strollChance(rate: Double, mood m: Int, tick: Double) -> Double {
        let r = clamp(rate, walkRateRange, def: 1)
        return min(1, max(0, tick / 12 * r * mood(m).walk))
    }
    /// 次に話しかけるまでの秒数。base は元の間隔
    static func chatGap(base: Double, rate: Double, mood m: Int) -> Double {
        base / (clamp(rate, chatRateRange, def: 1) * mood(m).chat)
    }
    static func walkSpeed(base: Double, setting: Double, mood m: Int) -> Double {
        base * clamp(setting, speedRange, def: 1) * mood(m).speed
    }

    // 省電力（自動）と「動きを減らす」
    /// 省エネにするか。setting は「省エネ（自動）」、batterySetting は「電池のときも省エネ」（既定は電池を見ない＝今まで通り）
    static func ecoActive(setting: Bool, lowPower: Bool, thermalHigh: Bool, onBattery: Bool = false, batterySetting: Bool = false) -> Bool {
        setting && (lowPower || thermalHigh || (batterySetting && onBattery))
    }
    static func fps(active: Bool, eco: Bool) -> Int { active ? (eco ? 30 : 60) : (eco ? 15 : 20) }
    static func reduced(still: Bool, system: Bool) -> Bool { still || system }

    /// 回避：マウスから離れる先の x（キャラの左端）。端では反対へ逃げる（端避難）。範囲に必ず収める
    static func dodgeTarget(petMinX: Double, width: Double, mouseX: Double, minX: Double, maxX: Double, dist: Double) -> Double {
        let hi = max(minX, maxX - width)
        var dir: Double = (petMinX + width / 2 < mouseX) ? -1 : 1
        var t = petMinX + dir * dist
        if t < minX || t > hi { dir = -dir; t = petMinX + dir * dist }
        return min(max(t, minX), hi)
    }

    /// 重なりフェード：マウスが重なったら薄くして、下のものを見えるようにする
    static func fadeTarget(opacity: Double, fade: Bool, over: Bool) -> Double {
        fade && over ? max(0.08, opacity * 0.25) : opacity
    }
    static func visible(hidden: Bool, shareHide: Bool, sharing: Bool) -> Bool { !hidden && !(shareHide && sharing) }
    /// 一時隠しの復帰時刻。0 以下は無期限（nil）
    static func hideUntil(minutes: Int, now: Date) -> Date? { minutes > 0 ? now.addingTimeInterval(Double(minutes) * 60) : nil }
    /// 画面の選択・切断のときの置き場所（可視領域の右下）
    static func homeOrigin(visible r: CGRect, size: CGSize) -> CGPoint { CGPoint(x: r.maxX - size.width - 40, y: r.minY) }

    /// 頭なで：頭の上でマウスを左右に動かし、minLeg（既定 18pt）以上の往復を 1.6 秒以内に 2 回折り返したら成立（成立後 4.5 秒はクールダウン）。
    /// なでている途中で一瞬（0.25 秒以内）頭の端からはみ出しても折り返し回数を維持する
    struct StrokeDetector {
        static let minLeg: Double = 18.0
        static let window: Double = 1.6
        static let cooldown: Double = 4.5
        static let outGrace: Double = 0.25
        private var lastX: Double?, dir = 0.0, leg = 0.0, revs: [Double] = [], cool = -1.0
        private var outSince: Double? = nil
        mutating func feed(x: Double, inHead: Bool, t: Double) -> Bool {
            if !inHead {
                if outSince == nil { outSince = t }
                if t - (outSince ?? t) > Self.outGrace { lastX = nil; dir = 0; leg = 0; revs = [] }
                return false
            }
            outSince = nil
            guard let lx = lastX else { lastX = x; return false }
            let dx = x - lx
            guard abs(dx) >= 2 else { return false }       // 手ぶれは無視
            lastX = x
            let d: Double = dx > 0 ? 1 : -1
            if d == dir { leg += abs(dx) } else {
                if dir != 0 { if leg >= Self.minLeg { revs.append(t) } else { revs = [] } }
                dir = d; leg = abs(dx)
            }
            revs = revs.filter { t - $0 <= Self.window }
            if revs.count >= 2, t >= cool { cool = t + Self.cooldown; revs = []; return true }
            return false
        }
    }
}
// PURE-END

final class MotionKit {
    weak var app: App?
    private(set) var hidden = false
    private(set) var fading = false                                                       // 重なりフェードの最中（描き続ける）
    private var hideTimer: Timer?
    private var stroke = MotionPure.StrokeDetector()
    private var fade: CGFloat = 1
    private var dodgeAt = Date.distantPast
    private var overflow = 0
    private var kept: [(text:String,hold:TimeInterval?,lock:Bool,valid:(() -> Bool)?)] = []                    // 隠れている間の知らせ（出てきたときにまとめて出す）
    private var appliedScale = 1.0

    private var d: UserDefaults { app?.defaults ?? .standard }

    // MARK: 設定と環境の値（描くたびには読み直さない）
    // 設定は起動時・DeskpetPreferences 通知（refresh）・UserDefaults の変更通知のとき、
    // 低電力モード・温度・視差効果・電源は、それぞれのシステム通知のときだけ読み直して値で持つ。
    private struct Cached {
        var eco = true, ecoBattery = true, still = false, pass = false, fade = false, dodge = false, gaze = true, idlePause = true
        var opacity = 1.0
    }
    private var cached = Cached()
    private var lowPower = false, thermalHigh = false, systemReduce = false
    /// 電池で動いているか（PowerWatch が変化を知らせる）。電池の無い Mac は常に false
    var onBattery = false { didSet { if onBattery != oldValue { ecoChanged() } } }
    private var prefsDirty = false
    private var observers: [NSObjectProtocol] = []
    private var power: PowerWatch?

    private func reloadPrefs() {
        prefsDirty = false
        cached = Cached(eco: flag("petEco", true), ecoBattery: flag("petEcoBattery", true), still: flag("petStill", false),
                        pass: flag("petPass", false), fade: flag("petFade", false), dodge: flag("petDodge", false),
                        gaze: flag("gaze", true), idlePause: flag("petIdlePause", true),
                        opacity: num("petOpacity", 1, MotionPure.opacityRange))
    }
    private func reloadSystem() {
        lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        thermalHigh = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
        systemReduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
    /// UserDefaults が（どこからでも）書き換えられていたら、次の 1 回だけ読み直す。描くたびの確認は Bool 1 つだけ
    func syncIfNeeded() { if prefsDirty { reloadPrefs() } }
    /// 省エネかどうかが変わったかもしれないとき（描く回数と絵のコマ数に反映する）
    private func ecoChanged() { app?.updateRate(); app?.scene?.thin = eco }

    /// システムの「視差効果を減らす」が切り替わった。止まっている描画も起こして、すぐ見た目に反映する
    func systemReduceChanged() {
        systemReduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        app?.scene?.still = reduced
        app?.scene?.onWake?()
    }

    init(app: App) {
        self.app = app
        reloadPrefs(); reloadSystem()
        let nc = NotificationCenter.default, ws = NSWorkspace.shared.notificationCenter
        observers = [
            nc.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
                self?.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled; self?.ecoChanged()
            },
            nc.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.reloadSystem(); self?.ecoChanged()
            },
            ws.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.systemReduceChanged()
            },
            nc.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in self?.prefsDirty = true },
        ]
        let w = PowerWatch()
        onBattery = w.onBattery
        w.onChange = { [weak self] b in self?.onBattery = b }
        w.start()
        power = w
    }
    deinit { for o in observers { NotificationCenter.default.removeObserver(o); NSWorkspace.shared.notificationCenter.removeObserver(o) } }

    private func num(_ key: String, _ def: Double, _ r: ClosedRange<Double>) -> Double {
        MotionPure.clamp(d.object(forKey: key) as? Double ?? def, r, def: def)
    }
    private func flag(_ key: String, _ def: Bool) -> Bool { d.object(forKey: key) as? Bool ?? def }

    var scale: Double { num("petScale", 1, MotionPure.scaleRange) }
    var opacity: Double { cached.opacity }
    var mood: Int { d.object(forKey: "petMood") as? Int ?? 0 }
    var pass: Bool { cached.pass }
    /// マウスを目で追う（App.gazeOn の本体。書くと値も更新する）
    var gazeOn: Bool { get { syncIfNeeded(); return cached.gaze } }
    func setGaze(_ v: Bool) { d.set(v, forKey: "gaze"); cached.gaze = v }
    var shareHide: Bool { flag("petShareHide", false) }
    var reduced: Bool { MotionPure.reduced(still: cached.still, system: systemReduce) }
    var eco: Bool {
        MotionPure.ecoActive(setting: cached.eco, lowPower: lowPower, thermalHigh: thermalHigh,
                             onBattery: onBattery, batterySetting: cached.ecoBattery)
    }
    var strollChanceEvery4s: Double { MotionPure.strollChance(rate: num("walkRate", 1, MotionPure.walkRateRange), mood: mood, tick: 4) }
    func chatGap(_ base: Double) -> Double { MotionPure.chatGap(base: base, rate: num("chatRate", 1, MotionPure.chatRateRange), mood: mood) }
    var walkSpeed: Double { MotionPure.walkSpeed(base: 90, setting: num("walkSpeed", 1, MotionPure.speedRange), mood: mood) }

    /// 画面共有中か（Quiet が 4 秒おきに調べる）
    var sharing = false { didSet { if sharing != oldValue { applyVisibility() } } }
    var concealed: Bool { !MotionPure.visible(hidden: hidden, shareHide: shareHide, sharing: sharing) || (app?.meltypeLink.away ?? false) }

    // MARK: 設定の反映
    func refresh() {
        guard let app, let panel = app.panel, let scene = app.scene else { return }
        reloadPrefs(); reloadSystem()                // 設定の変更通知はここへ来る。読み直すのはここと起動時だけ
        // 大きさ（足もとの中央を動かさずに変える）
        let k = scale
        if abs(k - appliedScale) > 0.001 {
            let old = app.petFrame
            appliedScale = k
            app.petSize = CGSize(width: (petHeight * 192 / 208 * k).rounded(), height: (petHeight * k).rounded())
            scene.pet.setScale(CGFloat(k))
            app.applyStage(origin: CGPoint(x: old.midX - app.petSize.width / 2, y: old.minY))
            app.clampToScreen(); app.savePosition()
        }
        panel.level = flag("petTop", true) ? .floating : .normal
        scene.still = reduced
        scene.thin = eco
        app.idle.configure(enabled: cached.idlePause)       // 止まっている間は描かない（設定 petIdlePause。既定オン）
        app.idle.wake()
        fade = CGFloat(opacity); panel.alphaValue = fade
        app.updateRate()
        app.meltypeLink.tick()                       // 「Meltype と一緒に動く」を切り替えた直後も、いまの Meltype の様子で決める
        applyVisibility()
    }

    // MARK: 一時隠し
    func hide(minutes: Int) {
        hideTimer?.invalidate(); hideTimer = nil
        hidden = true
        if let until = MotionPure.hideUntil(minutes: minutes, now: Date()) {
            let t = Timer(fire: until, interval: 0, repeats: false) { [weak self] _ in self?.reveal() }
            RunLoop.main.add(t, forMode: .common); hideTimer = t
        }
        app?.cursorFollow.cancel()
        app?.stopStroll()
        applyVisibility()
    }
    func reveal() {
        hideTimer?.invalidate(); hideTimer = nil
        hidden = false
        applyVisibility()
        app?.clampToScreen()
    }
    func applyVisibility() {
        guard let app, let panel = app.panel else { return }
        let vis = MotionPure.visible(hidden: hidden, shareHide: shareHide, sharing: sharing) && !app.meltypeLink.away   // Meltype と一緒に動く（MeltypeLink.swift）
        app.idle.wake()
        if vis && !panel.isVisible {
            panel.orderFrontRegardless()
            flushKept()
        } else if !vis && panel.isVisible {
            if app.bubble.locked, let text = app.bubble.lockedText {
                keep(text,hold:max(10,app.bubble.lockedRemaining),lock:true)
            }
            app.bubble.hide(); panel.orderOut(nil)
            app.pocket.hidePanel()
            app.inputMode.hideNow()
        }
        app.sessionDots.refreshVisibility()
    }
    /// 隠れている間の知らせは捨てずに預かる
    func keep(_ text: String, hold: TimeInterval?, lock: Bool, valid: (() -> Bool)? = nil) {
        // いま出せない分（「今日はもう言わない」の間など）は、あとで有効に戻れば出るので消さない（L2）。
        // 上限（8 件）に来たときだけ、無効な分を先に 1 件外す（捨てた件数には数えない）。出す直前（flushKept）でも捨てる
        if kept.count >= 8 {
            if let i = kept.firstIndex(where: { !($0.valid?() ?? true) }) { kept.remove(at: i) }
            else { overflow += 1; kept.removeFirst() }
        }
        kept.append((text,hold,lock,valid))
    }
    private func flushKept() {
        guard !kept.isEmpty, let app else { return }
        // 出す直前に、今の状態で出してよいか確かめ直す（預けたあとに「今日はもう休憩を言わない」を選んだ・日が変わった、など。P1・P3）
        let items = kept.filter { $0.valid?() ?? true }, extra = overflow
        kept = []; overflow = 0
        let summary = extra > 0 ? "ほかに \(extra) 件。通知履歴をご確認ください。\n" : ""
        guard !items.isEmpty else {
            if extra > 0 { app.presentNotice(summary.trimmingCharacters(in: .newlines)) }
            return
        }
        let text = items.count == 1 ? items[0].text : QuietPure.combine(items.map { $0.text })
        let hold = items.compactMap { $0.hold }.max()
        // 邪魔しないモード中でまた預かり直すときも、確かめ直しを引き継ぐ
        let carry: (() -> Bool)? = items.contains { $0.valid != nil } ? { items.contains { $0.valid?() ?? true } } : nil
        app.presentNotice(summary + text, hold:hold, lock:items.contains { $0.lock }, valid: carry)
    }

    // MARK: 毎フレーム（重なりフェード・頭なで・回避）
    func tick(_ dt: TimeInterval, mouse: CGPoint? = nil) {
        guard let app, let panel = app.panel, let scene = app.scene, let view = app.view, panel.isVisible else { return }
        let f = app.petFrame, m = mouse ?? NSEvent.mouseLocation          // mouse は確認用（マウス位置を与えて試す）
        let down = NSEvent.pressedMouseButtons != 0
        let over = f.contains(m) && !view.dragging && !view.pressed
        let target = CGFloat(MotionPure.fadeTarget(opacity: cached.opacity, fade: cached.fade, over: over))
        if abs(target - fade) > 0.004 {
            fade += (target - fade) * CGFloat(1 - pow(0.8, dt * 30))
            panel.alphaValue = fade
        } else if panel.alphaValue != target { fade = target; panel.alphaValue = target }
        fading = abs(target - fade) > 0.004
        if fading { app.idle.wake() }

        // 頭なで：頭〜顔（上半分＋左右の髪まわりまで余裕を持たせた領域）の上でマウスを左右に動かす
        let head = CGRect(x: f.minX + f.width * 0.10, y: f.minY + f.height * 0.45, width: f.width * 0.80, height: f.height * 0.50)
        let inHead = head.contains(m) && !down && !view.dragging && !hidden
        if stroke.feed(x: Double(m.x), inHead: inHead, t: CACurrentMediaTime()) {
            if !reduced { scene.squash(0.05) }
            app.onStroke?()
        }

        // 回避：マウスが近づいたら離れる（動きを減らす設定・眠っている間・つかまれている間・カーソル追従中はしない）
        if cached.dodge, !reduced, !down, !hidden, Date() >= dodgeAt, !app.strolling, !scene.sleeping, !app.peek.waiting,
           !app.perch.inFlight, !app.typeFollow.holding, !app.cursorFollow.enabled, scene.motion == .idle, scene.rest == .idle {
            let c = CGPoint(x: f.midX, y: f.midY)
            if hypot(m.x - c.x, m.y - c.y) < max(60, f.width * 0.55), let s = app.petScreen?.visibleFrame {
                dodgeAt = Date().addingTimeInterval(1.5)
                let x = MotionPure.dodgeTarget(petMinX: Double(f.minX), width: Double(f.width), mouseX: Double(m.x),
                                               minX: Double(s.minX), maxX: Double(s.maxX), dist: 170)
                app.walkTo(x: CGFloat(x), fast: true)
            }
        }
    }

    // MARK: メニュー（親が fill に差し込む）
    func fillMenu(_ menu: NSMenu) {
        guard let app else { return }
        // 非表示・復帰の操作は Desktop が提供する。
        if NSScreen.screens.count > 1 {
            let sub = NSMenu()
            for (i, s) in NSScreen.screens.enumerated() {
                let it = sub.addItem(withTitle: s.localizedName, action: #selector(App.motionMoveToScreen(_:)), keyEquivalent: "")
                it.target = app; it.tag = i; it.state = s == app.petScreen ? .on : .off
            }
            menu.addItem(withTitle: "表示する画面", action: nil, keyEquivalent: "").submenu = sub
        }
    }
}

extension App {
    var petHidden: Bool { mo.hidden || meltypeLink.away }

    /// 設定（大きさ・透明度・最前面・動きを減らす・画面共有時の非表示）を反映する
    func refreshAppearance() { mo.refresh() }
    func hidePet(minutes: Int) { mo.hide(minutes: minutes) }
    func revealPet() { meltypeLink.bringBack(); mo.reveal() }

    /// キャラを指定の画面（可視領域の右下）へ移す
    func movePet(to screen: NSScreen) {
        stopStroll(); perch.cancelFlight(); typeFollow.cancelFlight(); cursorFollow.cancel()
        applyStage(origin: MotionPure.homeOrigin(visible: screen.visibleFrame, size: petSize))
        clampToScreen(); savePosition()
    }

    /// 画面の構成が変わったとき。いる画面が無くなっていたら、メニューバーのある画面へ戻す
    func screensChanged() {
        let c = CGPoint(x: petFrame.midX, y: petFrame.midY)
        if !NSScreen.screens.contains(where: { $0.frame.contains(c) }), let s = NSScreen.screens.first {
            movePet(to: s)
        } else {
            applyStage(origin: petOrigin); clampToScreen()
        }
        mo.applyVisibility()
    }

    /// x（キャラの左端）まで台形の速さで歩く。散歩・回避から使う
    func walkTo(x: CGFloat, fast: Bool = false) {
        let start = petOrigin.x
        let d = abs(x - start)
        guard d > 30, !strolling else { return }
        typeFollow.cancelFlight()                            // 入力欄のそばへ跳んでいる途中なら止める（同じ位置を 2 つの動きで書き合わない）
        cursorFollow.cancel(resetAnchor: false)
        let dir: Double = x > start ? 1 : -1
        let speed = mo.walkSpeed
        let vmax = fast ? speed * 1.8 : speed, ta = 0.3, total = d / vmax + ta
        scene.walkRate = 0.35
        scene.play(dir > 0 ? .right : .left)
        let gain = CGFloat(max(0.5, min(2, speed / 90)))     // 速いほど足の回転も速く
        animate("walk", duration: total, step: { [weak self] k in
            guard let self else { return }
            guard self.scene.motion.walking else { self.stopStroll(); return }
            let (pos, v) = trapezoid(t: k * total, d: d, vmax: vmax, ta: ta)
            self.movePet(to: CGPoint(x: start + dir * pos, y: self.petOrigin.y))
            self.scene.walkRate = CGFloat(max(0.35, v / vmax)) * gain
        }, done: { [weak self] in self?.stopStroll() })
    }

    @objc func motionReveal() { revealPet() }
    @objc func motionHide(_ s: NSMenuItem) { hidePet(minutes: s.tag) }
    @objc func motionMoveToScreen(_ s: NSMenuItem) {
        guard NSScreen.screens.indices.contains(s.tag) else { return }
        movePet(to: NSScreen.screens[s.tag])
    }
}
