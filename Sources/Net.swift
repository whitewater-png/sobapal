// ネットの切断と復帰（案 10）。NWPathMonitor で「つながっているか」だけを見る（Wi-Fi の名前などは見ない・出さない）。
// 10 秒以上つながっていない状態が続いたら「ネットが切れたみたいです」、そのあと戻ったら「つながりました」。
// 黙るとき：スリープ復帰後 30 秒・邪魔しないモード中（預けずに捨てる）・キャラを隠している間・設定オフ
import AppKit
import Network

// PURE-BEGIN
enum NetPure {
    static let downAfter = 10.0, wakeQuiet = 30.0

    struct State: Equatable {
        var downSince: Double? = nil        // つながっていない状態が始まった時刻
        var announcedDown = false           // 「切れた」と言った（言っていないときは、戻っても言わない）
        var dropped = false                 // 黙るべきときに 10 秒を過ぎた切断。この切断については何も言わない
        var wakeUntil = 0.0                 // スリープ復帰後の静かな時間の終わり
    }
    enum Event: Equatable { case none, down, up }

    /// 1 回分の観測。connected = いまつながっているか。muted = 邪魔しないモード中・隠している間・設定オフ
    static func step(_ s: inout State, connected: Bool, now: Double, muted: Bool) -> Event {
        if connected {
            let said = s.announcedDown
            s.downSince = nil; s.dropped = false; s.announcedDown = false
            return said && !muted && now >= s.wakeUntil ? .up : .none
        }
        if s.downSince == nil { s.downSince = now }
        if s.announcedDown || s.dropped { return .none }
        guard now - (s.downSince ?? now) >= downAfter else { return .none }
        if muted { s.dropped = true; return .none }                // 預けずに捨てる（古いネットの知らせを後で出さない）
        if now < s.wakeUntil { return .none }                      // 復帰直後は待つ。まだ切れていれば 30 秒後に言う
        s.announcedDown = true
        return .down
    }

    /// スリープから復帰した。切れた時刻を数え直し、30 秒は静かにする
    static func woke(_ s: inout State, now: Double) {
        s.wakeUntil = now + wakeQuiet
        if s.downSince != nil && !s.announcedDown { s.downSince = now }
    }

    /// つながっていない間、次に見直すまでの秒数。見直す必要が無ければ nil
    static func nextCheck(_ s: State, now: Double) -> Double? {
        guard let d = s.downSince, !s.announcedDown, !s.dropped else { return nil }
        return max(0.2, max(d + downAfter, s.wakeUntil) - now)
    }
}
// PURE-END

final class NetWatch: NSObject {
    weak var app: App?
    private var state = NetPure.State()
    private var monitor: NWPathMonitor?
    private var lastConnected: Bool?
    private var checkWork: DispatchWorkItem?
    /// 確認用：言った回数と最後の文。時計の差し替え
    private(set) var noticeCount = 0
    private(set) var lastNotice = ""
    /// スリープ中は進まない時計（復帰したときに眠っていた時間が「切れていた時間」に入らない）
    var clock: () -> Double = { ProcessInfo.processInfo.systemUptime }

    init(app: App) { self.app = app; super.init() }

    /// 設定 netNotice（既定 true）
    var enabled: Bool { app?.defaults.object(forKey: "netNotice") as? Bool ?? true }
    var running: Bool { monitor != nil }

    func start() {
        guard monitor == nil else { return }
        let m = NWPathMonitor()
        m.pathUpdateHandler = { [weak self] path in
            let c: Bool? = path.status == .satisfied ? true : path.status == .unsatisfied ? false : nil   // requiresConnection は見ない
            DispatchQueue.main.async { self?.pathChanged(c) }
        }
        m.start(queue: DispatchQueue(label: "deskpet.net", qos: .utility))
        monitor = m
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
    }

    func stop() {
        monitor?.cancel(); monitor = nil
        NSWorkspace.shared.notificationCenter.removeObserver(self, name: NSWorkspace.didWakeNotification, object: nil)
        checkWork?.cancel(); checkWork = nil
    }

    func pathChanged(_ connected: Bool?) {
        guard let connected else { return }
        lastConnected = connected
        evaluate()
    }

    @objc func didWake() {
        NetPure.woke(&state, now: clock())
        evaluate()
    }

    func evaluate() {
        checkWork?.cancel(); checkWork = nil
        guard let c = lastConnected, let app else { return }
        let muted = !enabled || app.quiet.holding || app.mo.concealed || app.petHidden
        switch NetPure.step(&state, connected: c, now: clock(), muted: muted) {
        case .down: say(app.line("net_down", "ネットが切れたみたいです。"))
        case .up: say(app.line("net_up", "つながりました。"))
        case .none: break
        }
        if let wait = NetPure.nextCheck(state, now: clock()) {          // 切れている間は、10 秒後（復帰直後なら 30 秒後）に 1 回だけ見直す
            let w = DispatchWorkItem { [weak self] in self?.evaluate() }
            checkWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: w)
        }
    }

    private func say(_ text: String) {
        lastNotice = text
        if app?.guardChat(text) == true { noticeCount += 1 }
    }
}
