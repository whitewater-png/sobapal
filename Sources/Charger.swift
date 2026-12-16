// 充電器に反応（案 29）。電源の種類の変化を IOPSNotificationCreateRunLoopSource で受ける。
// つないだら「ありがとうございます」、外したら「いってらっしゃい」。
// 30 秒以内の抜き差しは無視・1 日 6 回まで・邪魔しないモード中と隠している間は言わない（預けない）。電池の無い Mac では何もしない
import AppKit
import IOKit.ps

// PURE-BEGIN
enum ChargerPure {
    static let flapWindow = 30.0, dailyMax = 6

    struct State: Equatable {
        var plugged: Bool? = nil
        var lastChange: Double? = nil
        var day = ""
        var count = 0
    }
    enum Event: Equatable { case none, plugged, unplugged }

    /// 電源の状態を入れる。plugged = 電源につながっているか。day = 日付のキー。muted = 言ってはいけないとき
    static func step(_ s: inout State, plugged: Bool, now: Double, day: String, muted: Bool) -> Event {
        guard let prev = s.plugged else { s.plugged = plugged; return .none }      // 最初は基準を覚えるだけ
        guard plugged != prev else { return .none }                                // 電池の残りが変わっただけ
        let last = s.lastChange
        s.plugged = plugged; s.lastChange = now
        if s.day != day { s.day = day; s.count = 0 }
        if let l = last, now - l < flapWindow { return .none }                     // 30 秒以内の抜き差しは無視
        if muted || s.count >= dailyMax { return .none }
        s.count += 1
        return plugged ? .plugged : .unplugged
    }

    static func dayKey(_ d: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d%02d%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
// PURE-END

enum ChargerProbe {
    /// いま電源アダプタにつながっているか。読めなければ nil
    static func pluggedIn() -> Bool? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? else { return nil }
        return type == kIOPSACPowerValue
    }
}

final class ChargerWatch: NSObject {
    weak var app: App?
    private var state = ChargerPure.State()
    private var source: CFRunLoopSource?
    /// 確認用：言った回数と最後の文。部品の差し替え
    private(set) var noticeCount = 0
    private(set) var lastNotice = ""
    var clock: () -> Double = { ProcessInfo.processInfo.systemUptime }
    /// スリープ復帰後の静かな時間の終わり（復帰後 30 秒は言わない。状態は覚える）
    static let wakeQuiet = 30.0
    private(set) var wakeUntil = 0.0
    var hasBattery: () -> Bool = { MacProbe.battery() != nil }
    var pluggedProvider: () -> Bool? = { ChargerProbe.pluggedIn() }

    init(app: App) { self.app = app; super.init() }

    /// 設定 chargerNotice（既定 true）
    var enabled: Bool { app?.defaults.object(forKey: "chargerNotice") as? Bool ?? true }
    var listening: Bool { source != nil }

    func start() {
        guard source == nil, hasBattery() else { return }                        // 電池の無い Mac では何もしない
        if let p = pluggedProvider() { _ = ChargerPure.step(&state, plugged: p, now: clock(), day: ChargerPure.dayKey(Date()), muted: true) }   // 基準
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        guard let src = IOPSNotificationCreateRunLoopSource({ raw in
            guard let raw else { return }
            let me = Unmanaged<ChargerWatch>.fromOpaque(raw).takeUnretainedValue()
            // 1 秒おいてから見る：スリープ復帰の通知（didWake）より先に電源の通知が来ても、復帰直後の判定が間に合うように
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { me.changed() }
        }, ctx)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        source = src
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
    }

    func stop() {
        if let src = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes) }
        source = nil
        NSWorkspace.shared.notificationCenter.removeObserver(self, name: NSWorkspace.didWakeNotification, object: nil)
    }

    /// スリープ中に抜き差しがあっても、復帰直後には言わない（状態だけ覚える）
    @objc func didWake() { wakeUntil = clock() + Self.wakeQuiet }

    /// 電源の情報が変わった（つないだ・外した・電池の残りが変わった）
    func changed() {
        guard let p = pluggedProvider() else { return }
        evaluate(plugged: p)
    }

    func evaluate(plugged: Bool) {
        guard let app else { return }
        let muted = !enabled || app.guardMuted || clock() < wakeUntil
        switch ChargerPure.step(&state, plugged: plugged, now: clock(), day: ChargerPure.dayKey(Date()), muted: muted) {
        case .plugged: say(app.line("charger_plug", "ありがとうございます。"))
        case .unplugged: say(app.line("charger_unplug", "いってらっしゃい。"))
        case .none: break
        }
    }

    private func say(_ text: String) {
        lastNotice = text
        if app?.guardChat(text) == true { noticeCount += 1 }
    }

    deinit { stop() }
}
