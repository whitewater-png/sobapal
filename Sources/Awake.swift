// 見張り中は Mac を眠らせない（案 8）。
// 「自分で頼んだ見張り」（ファイルを落とした見張り・ドロップの動作の実行・--run・--watch-pid・--watch-file）が 1 つでもある間だけ、
// IOPMAssertion（PreventUserIdleSystemSleep）を持つ。画面のスリープは止めない。
// 自動見張り（CPU からの推定）と Claude Code の合図には連動しない。3 時間で必ず放す。電池駆動で残り 20% 未満なら放す
import AppKit
import IOKit.pwr_mgt

// PURE-BEGIN
enum AwakePure {
    static let maxHold = 3.0 * 3600
    static let lowBattery = 20

    struct Battery: Equatable {
        var percent: Int
        var onBattery: Bool
    }
    struct State: Equatable {
        var held = false
        var heldSince: Double? = nil
        var capped = false          // 3 時間で放した。いまの見張りが全部なくなるまで持ち直さない
    }
    enum Event: Equatable { case none, acquire, release, releaseLimit, releaseBattery }

    /// 合図のセッション名のうち「自分で頼んだ見張り」か。
    /// run-<pid>（--run）/ pid-<pid>（--watch-pid）/ file-<pid>（--watch-file）/ drop:<UUID>（ファイルを落とした見張り）/
    /// drop:<名前>:<回数>（ドロップの動作の実行）だけ。
    /// auto:（自動見張り）・cc-（Claude Code）・cli は含めない
    static func isRequested(session: String) -> Bool {
        if session.hasPrefix("pid-") {            // pid-<見張り先>-<CLI の pid>（いまの形）／ pid-<見張り先>（古い形）
            let parts = session.dropFirst(4).split(separator: "-", omittingEmptySubsequences: false)
            return (1...2).contains(parts.count) && parts.allSatisfy { !$0.isEmpty && $0.allSatisfy { $0 >= "0" && $0 <= "9" } }
        }
        for prefix in ["run-", "file-"] where session.hasPrefix(prefix) {
            let rest = session.dropFirst(prefix.count)
            return !rest.isEmpty && rest.allSatisfy { $0 >= "0" && $0 <= "9" }
        }
        guard session.hasPrefix("drop:") else { return false }
        let rest = String(session.dropFirst(5))
        if UUID(uuidString: rest) != nil { return true }                       // ファイルを落とした見張り
        guard let i = rest.lastIndex(of: ":") else { return false }           // 動作の実行：<名前>:<回数>
        let name = rest[rest.startIndex..<i], count = rest[rest.index(after: i)...]
        return !name.isEmpty && !count.isEmpty && count.allSatisfy { $0 >= "0" && $0 <= "9" }
    }

    /// そのセッションを送っている CLI 自身の pid（run-<pid>・file-<pid>・pid-<見張り先>-<CLI の pid>。古い形の pid-<見張り先> は見張り先の pid なので対象外）。
    /// CLI が SIGKILL などで消えたとき、合図の掃除（30 分）を待たずに数えるのをやめるために使う
    static func ownerPid(session: String) -> Int32? {
        for prefix in ["run-", "file-"] where session.hasPrefix(prefix) {
            return Int32(session.dropFirst(prefix.count))
        }
        if session.hasPrefix("pid-") {
            let parts = session.dropFirst(4).split(separator: "-", omittingEmptySubsequences: false)
            return parts.count == 2 ? Int32(parts[1]) : nil
        }
        return nil
    }

    /// 送り主の pid が名前から分からないもの（drop:…・古い形の pid-<見張り先>）。外から（分散通知で）送られても数えない＝アプリの中（inject）から入れたものだけ数える（S4）。
    /// 同じ利用者の別プロセスが合図を送り続けて、Mac の眠りを最長 3 時間止めることを防ぐ
    static func countsOnlyInside(session: String) -> Bool {
        isRequested(session: session) && ownerPid(session: session) == nil
    }

    /// いま持つか放すかを決める。requested = 自分で頼んだ見張りの数。now は単調な時計の秒（壁時計を戻しても 3 時間が延びない）
    static func step(_ s: inout State, enabled: Bool, requested: Int, now: Double, battery: Battery?) -> Event {
        guard enabled, requested > 0 else {
            s.capped = false
            if s.held { s.held = false; s.heldSince = nil; return .release }
            return .none
        }
        let low = battery.map { $0.onBattery && $0.percent < lowBattery } ?? false
        if s.held {
            if now - (s.heldSince ?? now) >= maxHold { s.held = false; s.heldSince = nil; s.capped = true; return .releaseLimit }
            if low { s.held = false; s.heldSince = nil; return .releaseBattery }
            return .none
        }
        if s.capped || low { return .none }
        s.held = true; s.heldSince = now
        return .acquire
    }
}
// PURE-END

enum AwakeClock {
    private static let base: (Double, Double) = {
        var t = mach_timebase_info_data_t(); mach_timebase_info(&t)
        return (Double(t.numer), Double(t.denom))
    }()
    /// 単調に進む時計（秒）。スリープ中も進み、壁時計を戻しても戻らない（mach_continuous_time）
    static func continuous() -> Double { Double(mach_continuous_time()) * base.0 / base.1 / 1_000_000_000 }
}

enum AwakeProbe {
    /// その pid のプロセスが生きているか。pid が 1 未満なら「いない」。権限が無くて確かめられない（EPERM）ときは「いる」
    static func alive(_ pid: Int32) -> Bool {
        guard pid >= 1 else { return false }
        return kill(pid, 0) == 0 || errno != ESRCH
    }
}

final class AwakeBox: NSObject {
    weak var app: App?
    /// 日本語の名前は pmset / アクティビティモニタで空（""）になる（実測）ため、ASCII にする
    static let assertionName = "deskpet: watching"
    private(set) var state = AwakePure.State()
    private var assertionID = IOPMAssertionID(0)
    private var timer: Timer?
    /// 持っている間に 3 時間と電池を見直す間隔（秒）。確認用に差し替えられる
    var tickInterval: TimeInterval = 60
    /// 時計（単調）。確認用に差し替えられる
    var clock: () -> Double = { AwakeClock.continuous() }
    /// 確認用：電池の状態の取り方を差し替える
    var batteryProvider: () -> AwakePure.Battery? = { MacProbe.battery().map { AwakePure.Battery(percent: $0.percent, onBattery: $0.onBattery) } }
    /// 確認用：IOPMAssertion の作り方を差し替える（nil を返すと「作れなかった」）
    var createAssertion: () -> IOPMAssertionID? = {
        var id = IOPMAssertionID(0)
        let r = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                            IOPMAssertionLevel(kIOPMAssertionLevelOn), AwakeBox.assertionName as CFString, &id)
        return r == kIOReturnSuccess ? id : nil
    }
    /// 確認用：IOPMAssertion を作った回数
    private(set) var acquireCount = 0

    init(app: App) { self.app = app; super.init() }

    /// 設定 awakeWhileWatching（既定 true）
    var enabled: Bool { app?.defaults.object(forKey: "awakeWhileWatching") as? Bool ?? true }
    var holding: Bool { assertionID != 0 }
    /// 見直しのタイマーが動いているか（持っている間だけ動く）
    var timerActive: Bool { timer != nil }
    /// 作業と今日の記録のメニューの 1 行
    var statusText: String? { holding ? "スリープを止めています（見張り中）" : nil }

    /// 合図のセッションが変わったとき・設定が変わったとき・tickInterval おき（持っている間だけ）に呼ぶ
    func reevaluate(now: Double? = nil) {
        guard let app else { return }
        let n = enabled ? app.signals.requestedWatchCount : 0
        let battery = n > 0 ? batteryProvider() : nil          // 見張りが無いときは電池を読まない
        let ev = AwakePure.step(&state, enabled: enabled, requested: n, now: now ?? clock(), battery: battery)
        switch ev {
        case .none: break
        case .acquire: acquire()
        case .release: releaseAssertion()
        case .releaseLimit:
            releaseAssertion()
            app.speak(app.line("awake_limit", "3 時間たったので、Mac が眠れるようにしました。"))
        case .releaseBattery:
            releaseAssertion()
            app.speak(app.line("awake_battery", "電池が少なくなったので、Mac が眠れるようにしました。"))
        }
        // タイマーは持っている間だけ（作れなかったとき・放したときは止める）
        if holding { startTimer() } else { stopTimer() }
    }

    private func acquire() {
        guard assertionID == 0 else { return }
        if let id = createAssertion() { assertionID = id; acquireCount += 1 }
        else { state = AwakePure.State() }                        // 取れなかった。何もしない（次の合図でもう一度）
    }

    private func releaseAssertion() {
        guard assertionID != 0 else { return }
        IOPMAssertionRelease(assertionID)
        assertionID = 0
    }

    private func startTimer() {
        guard timer == nil else { return }
        timer = app?.every(tickInterval) { [weak self] in self?.reevaluate() }
    }
    private func stopTimer() { timer?.invalidate(); timer = nil }

    deinit { if assertionID != 0 { IOPMAssertionRelease(assertionID) } }
}
