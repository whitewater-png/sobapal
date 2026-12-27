// Meltype と一緒に動く（設定 withMeltype。既定オフ）
// オンのとき、Meltype（入力メソッド）が動いていない間はキャラを隠し、動き出したら出す。
// 読むのは「動いているアプリの一覧」の識別名だけ（許可は要らない）。Meltype には何も送らないし、何も起動しない。
// Meltype の入れ替え・再起動で一瞬いなくなっても、すぐには隠れない（graceSeconds）。
// 隠れている間でも、メニューの「キャラクターを呼び戻す」（ショートカットを使っていれば ⌃⌥⌘P）で出せる（次に Meltype を見つけるまで有効）。
// 隠れるかどうかは見張り（tick）と呼び戻しのときだけ決め直す（concealed はよく読まれるので、そのたびに設定や時計を読まない）。
import AppKit

// PURE-BEGIN
enum MeltypeLinkLogic {
    static let key = "withMeltype"
    static let bundleID = "io.github.yksr-melt.inputmethod.Meltype"
    /// 動いていたのが見えなくなってから隠れるまでの秒数
    static let graceSeconds: TimeInterval = 15
    /// 見張る間隔
    static let tickSeconds: TimeInterval = 3
    /// 通知購読があるときの、通常時の念のための見張り間隔（猶予カウントダウン中のみ tickSeconds を使う）
    static let fallbackPollSeconds: TimeInterval = 10

    static func isMeltype(_ bundleID: String?) -> Bool { bundleID == Self.bundleID }
    /// 動いているアプリの識別名の一覧に Meltype があるか
    static func containsMeltype(_ bundleIDs: [String?]) -> Bool { bundleIDs.contains { isMeltype($0) } }

    /// 隠れるか。lastSeen = 最後に動いているのを見た時刻（起動してから一度も見ていなければ nil）。
    /// override = 隠れている間に手で呼び戻した
    static func away(enabled: Bool, running: Bool, lastSeen: Date?, now: Date, override: Bool) -> Bool {
        guard enabled, !running, !override else { return false }
        guard let seen = lastSeen else { return true }           // 起動したときから Meltype がいない
        return now.timeIntervalSince(seen) >= graceSeconds
    }

    /// 次にポーリングする間隔。猶予期間（graceSeconds）のカウントダウン中だけ tickSeconds、それ以外は fallbackPollSeconds
    static func pollInterval(enabled: Bool, running: Bool, away: Bool, lastSeen: Date?, override: Bool) -> TimeInterval {
        if enabled && !running && !away && !override && lastSeen != nil { return tickSeconds }
        return fallbackPollSeconds
    }
}
// PURE-END

final class MeltypeLinkBox: NSObject {
    weak var app: App?
    private var timer: Timer?
    private var timerInterval: TimeInterval = 0
    private var observers: [NSObjectProtocol] = []
    private(set) var running = false
    private var lastSeen: Date?
    private var override = false
    /// いま隠れているか（tick・bringBack で決め直す）
    private(set) var away = false
    /// 確認用：動いているアプリの識別名の一覧を差し替える
    var probeBundleIDs: (() -> [String?])?
    /// Meltype 連携ブリッジからイベント駆動で生存通知を受けているか（受けている間はフォールバックポーリングを抑える）
    private var bridgeEventDriven = false

    init(app: App) { self.app = app }
    deinit { stop() }

    var enabled: Bool { app?.defaults.bool(forKey: MeltypeLinkLogic.key) ?? false }

    func start() {
        stop()
        tick()
        scheduleTimer()
        let ws = NSWorkspace.shared.notificationCenter
        let handler: (Notification) -> Void = { [weak self] n in
            guard let self, self.enabled else { return }
            if let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
               !MeltypeLinkLogic.isMeltype(app.bundleIdentifier) { return }
            self.tick()
        }
        observers = [
            ws.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main, using: handler),
            ws.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main, using: handler),
        ]
    }
    func stop() {
        timer?.invalidate(); timer = nil; timerInterval = 0
        let ws = NSWorkspace.shared.notificationCenter
        for o in observers { ws.removeObserver(o) }
        observers = []
    }

    /// Meltype 連携ブリッジから起動・終了のイベント通知を受ける（#5）
    func notifyBridgeLifecycle(running isRunning: Bool) {
        bridgeEventDriven = isRunning
        guard enabled else { return }
        running = isRunning
        if isRunning { lastSeen = Date(); override = false }
        settle(enabled: true)
        if timer != nil { scheduleTimer() }
    }

    /// Meltype の入力セッション（activateServer / deactivateServer）をイベント駆動で反映する（#5）
    func notifyBridgeSession(active: Bool) {
        bridgeEventDriven = true
        guard enabled else { return }
        if active {
            running = true
            lastSeen = Date()
            override = false
            settle(enabled: true)
        }
    }

    private func scheduleTimer() {
        var interval = MeltypeLinkLogic.pollInterval(enabled: enabled, running: running, away: away, lastSeen: lastSeen, override: override)
        if bridgeEventDriven && running && enabled { interval = 60 }   // イベント駆動中は保険の 60 秒のみ
        if timer != nil && abs(timerInterval - interval) < 1e-6 { return }
        timer?.invalidate()
        timerInterval = interval
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common); timer = t
    }

    func tick() {
        let on = enabled
        if on {
            let ids = probeBundleIDs?() ?? NSWorkspace.shared.runningApplications.map { $0.bundleIdentifier }
            running = MeltypeLinkLogic.containsMeltype(ids)
            if running { lastSeen = Date(); override = false }
        } else {
            running = false; override = false
        }
        settle(enabled: on)
        if timer != nil { scheduleTimer() }
    }

    /// 手で呼び戻したとき（隠れている間だけ効く）。時間で隠したのが戻るときは呼ばない
    func bringBack() {
        if away { override = true }
        settle(enabled: enabled)
        if timer != nil { scheduleTimer() }
    }

    /// 隠れる・出るを決め直し、変わったときだけ表示を反映する
    private func settle(enabled on: Bool) {
        let a = MeltypeLinkLogic.away(enabled: on, running: running, lastSeen: lastSeen, now: Date(), override: override)
        guard a != away else { return }
        away = a
        app?.mo.applyVisibility()
    }
}
