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
}
// PURE-END

final class MeltypeLinkBox: NSObject {
    weak var app: App?
    private var timer: Timer?
    private(set) var running = false
    private var lastSeen: Date?
    private var override = false
    /// いま隠れているか（tick・bringBack で決め直す）
    private(set) var away = false
    /// 確認用：動いているアプリの識別名の一覧を差し替える
    var probeBundleIDs: (() -> [String?])?

    init(app: App) { self.app = app }

    var enabled: Bool { app?.defaults.bool(forKey: MeltypeLinkLogic.key) ?? false }

    func start() {
        tick()
        let t = Timer(timeInterval: MeltypeLinkLogic.tickSeconds, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common); timer = t
    }
    func stop() { timer?.invalidate(); timer = nil }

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
    }

    /// 手で呼び戻したとき（隠れている間だけ効く）。時間で隠したのが戻るときは呼ばない
    func bringBack() {
        if away { override = true }
        settle(enabled: enabled)
    }

    /// 隠れる・出るを決め直し、変わったときだけ表示を反映する
    private func settle(enabled on: Bool) {
        let a = MeltypeLinkLogic.away(enabled: on, running: running, lastSeen: lastSeen, now: Date(), override: override)
        guard a != away else { return }
        away = a
        app?.mo.applyVisibility()
    }
}
