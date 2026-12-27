// 離席したら眠る：無操作が続いたら（Claude Code の作業中・ポモドーロ中でなければ）眠る絵にして、戻ったら起きる。
// 無操作の秒数は CGEventSource から読む（権限は要らない）
import AppKit

// PURE-BEGIN
enum AwayPure {
    enum Action { case sleep, wake, none }

    /// 眠る・起きる・そのまま。
    /// 画面が消えている／ロック中は無操作秒数があてにならないので、眠る側へ倒し、起きるのは戻りの通知に任せる
    static func decide(idle: Double, threshold: Double, asleep: Bool, restIsIdle: Bool,
                       dragging: Bool, flying: Bool, screenOff: Bool) -> Action {
        if asleep { return (!screenOff && idle < 2) ? .wake : .none }
        guard restIsIdle, !dragging, !flying else { return .none }
        return (screenOff || idle >= threshold) ? .sleep : .none
    }

    /// 戻ったときに「おかえり」を言うか（離席が 10 分以上）
    static func saysWelcome(awaySec: Double) -> Bool { awaySec >= 600 }

    /// 離席監視タイマーの間隔（秒）。起床中は 10 秒、睡眠中は 1 秒
    static let awakeInterval: TimeInterval = 10
    static let asleepInterval: TimeInterval = 1

    static func pollInterval(asleep: Bool) -> TimeInterval {
        asleep ? asleepInterval : awakeInterval
    }
}
// PURE-END

final class AwayWatch {
    weak var app: App?
    init(app: App) { self.app = app }

    var enabled: Bool {
        get { app?.defaults.object(forKey: "away") as? Bool ?? true }
        set {
            app?.defaults.set(newValue, forKey: "away")
            if !newValue && asleep { wake(greet: false) }
        }
    }
    private(set) var asleep = false
    /// 画面スリープ中またはスクリーンロック中か（Perch 等からも参照）
    var screenLockedOrOff: Bool { screenOff || locked }

    private var timer: Timer?
    private var timerInterval: TimeInterval = 0
    private var sleepBegan = Date()
    private var idleAtSleep = 0.0
    private var lastIdle = 0.0
    private var screenOff = false           // 画面スリープ中
    private var locked = false              // スクリーンロック中
    private var observing = false
    private let threshold: Double = {
        if let s = ProcessInfo.processInfo.environment["DESKPET_AWAY_SEC"], let v = Double(s), v > 0 { return v }
        return 300
    }()

    func start() {
        timer?.invalidate(); timer = nil; timerInterval = 0
        scheduleTimer()
        guard !observing else { return }
        observing = true
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.screenOff = true; self?.step(force: true)
        }
        ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.screenOff = false
            if self.asleep && !self.locked { self.wake(greet: true) }
        }
        let dc = DistributedNotificationCenter.default()
        dc.addObserver(forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            self?.locked = true; self?.step(force: true)
        }
        dc.addObserver(forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.locked = false
            if self.asleep && !self.screenOff { self.wake(greet: true) }
        }
    }

    /// 本人が触った合図。眠っていたらすぐ起こす（返事はクリック処理側が出す）
    func touched() { if asleep { wake(greet: false) } }

    private func idleSeconds() -> Double {
        guard let any = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any)
    }

    private func scheduleTimer() {
        let interval = AwayPure.pollInterval(asleep: asleep)
        if timer != nil && abs(timerInterval - interval) < 1e-6 { return }
        timer?.invalidate()
        timerInterval = interval
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.step() }
        t.tolerance = asleep ? 0.1 : 1.0
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func step(force: Bool = false) {
        guard let app, let scene = app.scene else { return }
        guard enabled else { return }
        // 非表示中は眠らせず、眠っていたら静かに起こして 10 秒タイマーに戻す
        if app.mo.concealed {
            if asleep { wake(greet: false) }
            return
        }
        // 何かが scene.play を呼んで起きた（合図など）：こちらも起きた扱いに戻す
        if asleep && !scene.sleeping { asleep = false; scheduleTimer() }
        let off = screenOff || locked
        let idle = idleSeconds()
        if asleep { lastIdle = max(lastIdle, idle) }
        switch AwayPure.decide(idle: idle, threshold: threshold, asleep: asleep, restIsIdle: scene.rest == .idle,
                               dragging: app.view.dragging, flying: app.perch.inFlight, screenOff: off) {
        case .sleep: fallAsleep(idle: idle)
        case .wake: wake(greet: true)
        case .none: break
        }
    }

    private func fallAsleep(idle: Double) {
        guard let app, !asleep else { return }
        if app.strolling { app.stopStroll() }
        asleep = true
        sleepBegan = Date(); idleAtSleep = idle; lastIdle = idle
        app.scene.setSleeping(true)
        scheduleTimer()
    }

    private func wake(greet: Bool) {
        guard let app, asleep else { return }
        let away = Date().timeIntervalSince(sleepBegan) + idleAtSleep
        asleep = false
        app.scene.setSleeping(false)
        scheduleTimer()
        app.meltypeBridge.noteAwayWoke()
        guard greet else { return }
        app.scene.squash(0.07)
        // 確認用に DESKPET_AWAY_WELCOME_SEC で「おかえり」を言う離席の長さを縮められる
        let welcome = ProcessInfo.processInfo.environment["DESKPET_AWAY_WELCOME_SEC"].flatMap(Double.init)
        if welcome.map({ max(away, lastIdle) >= $0 }) ?? AwayPure.saysWelcome(awaySec: max(away, lastIdle)) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak app] in
                if app?.morning.greet(.welcomeBack) == true { return }   // 案 20：その日はじめてなら朝のひとこと
                app?.say("welcome_back")
            }
        }
    }
}
