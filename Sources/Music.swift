// 案 25 音楽が鳴ると揺れる：出力の音声機器が使われていると（kAudioDevicePropertyDeviceIsRunningSomewhere。許可は要らない。機器は開かない）、
// 30 秒以上続いたら体を小さくリズムよく左右に揺らし、ときどき「♪」を出す。テンポは固定（1 秒に 2 拍。曲には合わせない＝録音の許可が要るため）。
// 3 分で止め、そのあと 30 分は出さない。通話中・邪魔しないモード中・作業中・確認待ち・眠り・歩き・窓に乗って移動中は出さない。
// 通話の判定（45 秒）を待たない：マイク・カメラが使用中なら（通話の設定や邪魔しないモードを切っていても）始めない・止める。読み取りは背景キューで行う
// 揺らすのは pet 全体の回転（足もとが支点）。描く回数は frame hook（今の描く回数＝毎秒 20 回前後。30 回/秒を超えない）。設定 musicSway（既定 true）
// 音量 0 の再生や動画でも機器は使われているので反応する（既知）
import AppKit
import CoreAudio
import SpriteKit

// PURE-BEGIN
enum MusicLogic {
    static let startAfter = 30.0, maxRun = 180.0, rest = 1800.0, beatsPerSecond = 2.0

    struct State: Equatable {
        var since: Double?          // 音が鳴り続けている始まり
        var swayStart: Double?      // いまの揺れの始まり（揺れていなければ nil）
        var used = 0.0              // この鳴り方で、すでに揺れた秒数（場面が邪魔をして止めた分）
        var restUntil: Double?      // この時刻までは出さない
    }
    enum Action: Equatable { case none, start, stop }

    /// 見直し（数秒おき）。running＝出力機器が使われているか、blocked＝揺れてはいけない場面か。start / stop を返す
    static func step(_ s: inout State, running: Bool, blocked: Bool, now: Double,
                     startAfter: Double = MusicLogic.startAfter, maxRun: Double = MusicLogic.maxRun, rest: Double = MusicLogic.rest) -> Action {
        guard running else {                                         // 音が止まった：揺れも数え直しも止める（休みは続く）
            let was = s.swayStart != nil
            s.since = nil; s.swayStart = nil; s.used = 0
            return was ? .stop : .none
        }
        if s.since == nil || now < s.since! { s.since = now }        // 鳴り始め（時計が戻ったときも数え直す）
        if let st = s.swayStart {
            let total = s.used + max(0, now - st)
            if total >= maxRun { s.swayStart = nil; s.used = 0; s.restUntil = now + rest; return .stop }
            if blocked { s.used = total; s.swayStart = nil; return .stop }
            return .none
        }
        if blocked { return .none }
        if let r = s.restUntil, now < r { return .none }
        if let since = s.since, now - since >= startAfter { s.swayStart = now; return .start }
        return .none
    }

    /// 揺れてはいけない場面。blockedNow が App の状態を集めて渡す（どれか 1 つでも true なら揺れない）。
    /// 項目の既定値は置かない（足したのに App から渡し忘れるとビルドが通らないように）。1 つずつ試験できるよう、判断はここに置く
    struct Situation: Equatable {
        var notAllowed: Bool       // 出してはいけない（設定オフ・じっとしている・省エネ・隠れている）
        var quietHolding: Bool     // 邪魔しないモードで預かり中
        var inCall: Bool           // 通話中（邪魔しないモードの判定）
        var hasWork: Bool          // 作業中（Claude Code などの合図）
        var hasWaiting: Bool       // 確認待ち
        var pomodoroFocus: Bool    // ポモドーロの集中
        var restBusy: Bool         // 待機以外の動き（手を振る・跳ぶなど）
        var chatBusy: Bool         // チャットの返事を待っている
        var sleeping: Bool         // 眠っている
        var awayAsleep: Bool       // 離席で眠っている
        var strolling: Bool        // 散歩中
        var walking: Bool          // 歩きの絵
        var perchFlight: Bool      // 窓へ移動中
        var dragging: Bool         // つかまれている
        var pressed: Bool          // 押されている
        var tossing: Bool          // 投げて飛んでいる・つかんだあとの傾きを戻している（touch の動き。傾きを書くのが重ならないように）
        var micInUse: Bool         // マイク・カメラが使用中（通話の判定を待たない）
        var blocked: Bool {
            notAllowed || quietHolding || inCall || hasWork || hasWaiting || pomodoroFocus || restBusy || chatBusy
                || sleeping || awayAsleep || strolling || walking || perchFlight || dragging || pressed || tossing || micInUse
        }
        /// 何の邪魔も無い場面（試験用）
        static let calm = Situation(notAllowed: false, quietHolding: false, inCall: false, hasWork: false, hasWaiting: false, pomodoroFocus: false, restBusy: false,
                                    chatBusy: false, sleeping: false, awayAsleep: false, strolling: false, walking: false, perchFlight: false,
                                    dragging: false, pressed: false, tossing: false, micInUse: false)
    }

    /// 揺れの角度（rad）。amp が最大。1 拍ごとに左右が替わる（1 秒に beatsPerSecond 拍＝1 周は 2 拍）
    static func angle(t: Double, amp: Double) -> Double { amp * sin(2 * .pi * (beatsPerSecond / 2) * t) }
    /// 次の ♪ までの秒数（2.5〜4.5 秒）。u は 0〜1 の乱数
    static func noteGap(unit u: Double) -> Double { 2.5 + 2 * (u.isFinite ? min(max(u, 0), 1) : 0) }
}
// PURE-END

enum MusicProbe {
    /// 既定の出力機器が、どこかで使われているか。読めなければ nil。機器は開かない・許可は要らない
    static func outputRunning() -> Bool? {
        var a = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var dev = AudioObjectID(kAudioObjectUnknown), size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &dev) == noErr, dev != kAudioObjectUnknown else { return nil }
        var b = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var v: UInt32 = 0, vs = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(dev, &b, 0, nil, &vs, &v) == noErr else { return nil }
        return v != 0
    }
}

final class MusicBox: NSObject {
    weak var app: App?
    init(app: App) { self.app = app; super.init() }

    var enabled: Bool { app?.defaults.object(forKey: "musicSway") as? Bool ?? true }
    /// 確認用：鳴っているか・マイクが使われているかを外から与える（nil なら実測）
    var forced: Bool?
    var micForced: Bool?
    /// 確認用：時計と限度（試験で短くできる）
    var clock: () -> Double = { CACurrentMediaTime() }
    var startAfter = MusicLogic.startAfter, maxRun = MusicLogic.maxRun, rest = MusicLogic.rest
    private(set) var state = MusicLogic.State()
    private(set) var swaying = false
    private(set) var noteCount = 0                               // 確認用：出した ♪ の数
    private(set) var probeCount = 0                              // 確認用：背景キューで機器を読んだ回数
    private var swayT0 = 0.0, nextNote = 0.0, lastCheck = 0.0
    private var lastRunning = false, micBusy = false             // 直近の読み取り（場面が急に変わったとき、読み直さずに見直すため）
    private var sample: (at: Double, running: Bool, mic: Bool)?
    private var probing = false
    private var probeStart = 0.0                                 // 背景の読み取りを始めた時刻（clock）。戻らないまま probeTimeout たったら「読めなかった」とみなす（R4・S5）
    static let probeTimeout = 5.0
    /// 確認用：機器の読み取り（背景キューで呼ぶ）。実測の道（forced なし）をそのまま通したまま、読んだ結果だけ差し替えられる（R1）
    var outputProbe: () -> Bool? = { MusicProbe.outputRunning() }
    var micProbe: () -> Bool? = { CallProbe.inUse() }
    static let amp = 0.045                                       // 最大の傾き（rad。約 2.6 度。頭の高さで ±7pt ほど）
    static let sampleKeep = 2.0                                  // 機器の読み取りは、揺れている間の 0.5 秒おきの見直しでも 2 秒に 1 回まで

    /// 揺れてはいけない場面か（判断は MusicLogic.Situation。ここでは App の状態を集めるだけ）
    func blockedNow() -> Bool {
        guard let app, let scene = app.scene, let view = app.view else { return true }
        return MusicLogic.Situation(
            notAllowed: !app.fx.mayShow(setting: enabled),
            quietHolding: app.quiet.holding, inCall: app.quiet.call.inCall,
            hasWork: app.signals.hasWork, hasWaiting: app.signals.hasWaiting, pomodoroFocus: app.pomodoro.isFocus,
            restBusy: scene.rest != .idle, chatBusy: app.chat.busy,
            sleeping: scene.sleeping, awayAsleep: app.away.asleep,
            strolling: app.strolling, walking: scene.motion.walking, perchFlight: app.perch.inFlight,
            dragging: view.dragging, pressed: view.pressed,
            tossing: app.toss.tossing || app.isAnimating("toss-settle"),       // touch（案 24）：投げて飛んでいる間・放したあと傾きを戻している間（Toss.settleTilt の tween）
            micInUse: micBusy).blocked
    }

    /// 見直し（5 秒おき・設定の変更・揺れている間の 0.5 秒おき・限度の時刻ちょうど）。始める・止める・休む
    /// 機器は背景キューで読み、結果を main で受ける（coreaudiod が詰まっても main を待たせない）
    func poll() {
        guard app?.scene != nil else { return }
        guard enabled else { sample = nil; apply(running: false, mic: false); return }       // オフなら機器も読まない
        if let f = forced { apply(running: f, mic: micForced ?? false); return }
        let now = clock()
        if let s = sample, (0..<Self.sampleKeep).contains(now - s.at) { apply(running: s.running, mic: s.mic); return }          // 時計が戻ったとき（試験）は古い読み取りとして読み直す
        guard !probing else {
            // 背景の読み取りが戻らない（coreaudiod が詰まっている）。揺れが 3 分を過ぎても続かないよう、5 秒たったら「読めなかった」とみなして止める
            if now - probeStart >= Self.probeTimeout { apply(running: false, mic: false) }
            return
        }
        probing = true; probeStart = now
        let outputProbe = self.outputProbe, micProbe = self.micProbe       // main で控えてから背景へ（差し替えを背景から読まない）
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let running = outputProbe() ?? false
            let mic = running ? (micProbe() ?? false) : false                // 鳴っていないときはマイクを見る必要が無い
            DispatchQueue.main.async {
                guard let self else { return }
                self.probing = false; self.probeCount += 1
                self.sample = (self.clock(), running, mic)
                self.apply(running: running, mic: mic)
            }
        }
    }

    /// つかまれたなど場面が急に変わったとき：機器は読み直さず、直近の値のまま見直す（揺れていなければ何もしない）
    func sceneChanged() { if swaying { apply(running: forced ?? lastRunning, mic: micForced ?? micBusy) } }

    private func apply(running runningNow: Bool, mic: Bool) {
        lastRunning = runningNow; micBusy = mic
        let running = enabled && runningNow
        let now = clock()
        switch MusicLogic.step(&state, running: running, blocked: blockedNow(), now: now, startAfter: startAfter, maxRun: maxRun, rest: rest) {
        case .start:
            beginSway()
            let left = max(0.05, maxRun - state.used)
            DispatchQueue.main.asyncAfter(deadline: .now() + left + 0.05) { [weak self] in self?.poll() }   // 3 分ちょうどに止める（5 秒の見直しを待たない）
        case .stop: endSway()
        case .none: if swaying && state.swayStart == nil { endSway() }
        }
    }

    private func beginSway() {
        guard let app, !swaying else { return }
        swaying = true
        swayT0 = CACurrentMediaTime(); lastCheck = swayT0; nextNote = swayT0 + 1.2
        app.onEachFrame("fx.music") { [weak self] t in self?.swayTick(t) }
    }

    func endSway() {
        guard swaying else { return }
        swaying = false
        app?.onEachFrame("fx.music", nil)
        app?.fx.setSway(0)
    }

    private func swayTick(_ t: TimeInterval) {
        guard swaying else { return }
        app?.fx.setSway(CGFloat(MusicLogic.angle(t: t - swayT0, amp: Self.amp)))
        if t - lastCheck >= 0.5 { lastCheck = t; poll(); if !swaying { return } }          // 場面が変わったら、5 秒を待たずに止める
        if t >= nextNote { nextNote = t + MusicLogic.noteGap(unit: .random(in: 0..<1)); note() }
    }

    /// ♪ を 1 つ、頭の横から浮かべる
    func note() {
        guard let app, let scene = app.scene else { return }
        noteCount += 1
        let head = scene.headPoint(row: Motion.idle.row, col: 0)
        let W = Double(scene.petSize.width), H = Double(scene.petSize.height)
        let l = SKLabelNode(text: "♪")
        l.fontName = "HelveticaNeue-Bold"; l.fontSize = 17; l.fontColor = NSColor(calibratedRed: 0.38, green: 0.58, blue: 1.0, alpha: 1)
        l.verticalAlignmentMode = .center; l.horizontalAlignmentMode = .center
        let side: Double = Bool.random() ? 1 : -1
        let x0 = Double(head.x) + side * W * 0.27, y0 = Double(head.y) - 14
        let dist = FxPure.riseDistance(startY: y0, height: H, margin: 8, want: 30)
        let phase = Double.random(in: 0..<(2 * .pi))
        app.fx.add(l, life: 1.7, smooth: false) { p in
            let pos = FxPure.clamp(x: x0 + side * 6 * p + 3 * sin(p * 2 * .pi * 1.5 + phase), y: y0 + FxPure.rise(p: p, dist: dist), halfW: W / 2, height: H, margin: 8)
            l.position = CGPoint(x: pos.x, y: pos.y)
            l.alpha = CGFloat(FxPure.fade(p: p))
            l.zRotation = CGFloat(0.25 * sin(p * 9 + phase))
        }
    }
}
