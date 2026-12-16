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

    private var timer: Timer?
    private var tick = 0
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
        timer?.invalidate()
        timer = app?.every(1) { [weak self] in self?.step() }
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

    private func step(force: Bool = false) {
        guard let app, let scene = app.scene else { return }
        guard enabled else { return }
        // 何かが scene.play を呼んで起きた（合図など）：こちらも起きた扱いに戻す
        if asleep && !scene.sleeping { asleep = false }
        // 起きているときは 10 秒おき、眠っているときは 1 秒おきに見る
        tick += 1
        if !asleep && !force && tick % 10 != 0 { return }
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
    }

    private func wake(greet: Bool) {
        guard let app, asleep else { return }
        let away = Date().timeIntervalSince(sleepBegan) + idleAtSleep
        asleep = false
        app.scene.setSleeping(false)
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
