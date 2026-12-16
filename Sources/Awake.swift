// 見張り中は Mac を眠らせない（案 8）。
// 「自分で頼んだ見張り」（ファイルを落とした見張り・--run・--watch-pid・--watch-file）が 1 つでもある間だけ、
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
    /// run-<pid>（--run）/ pid-<pid>（--watch-pid）/ file-<pid>（--watch-file）/ drop:<UUID>（ファイルを落とした見張り）だけ。
    /// auto:（自動見張り）・cc-（Claude Code）・cli・drop:名前:回数（ドロップの動作の実行）は含めない
    static func isRequested(session: String) -> Bool {
        for prefix in ["run-", "pid-", "file-"] where session.hasPrefix(prefix) {
            let rest = session.dropFirst(prefix.count)
            return !rest.isEmpty && rest.allSatisfy { $0 >= "0" && $0 <= "9" }
        }
        if session.hasPrefix("drop:") { return UUID(uuidString: String(session.dropFirst(5))) != nil }
        return false
    }

    /// いま持つか放すかを決める。requested = 自分で頼んだ見張りの数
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

final class AwakeBox: NSObject {
    weak var app: App?
    /// 日本語の名前は pmset / アクティビティモニタで空（""）になる（実測）ため、ASCII にする
    static let assertionName = "deskpet: watching"
    private(set) var state = AwakePure.State()
    private var assertionID = IOPMAssertionID(0)
    private var timer: Timer?
    /// 確認用：電池の状態の取り方を差し替える
    var batteryProvider: () -> AwakePure.Battery? = { MacProbe.battery().map { AwakePure.Battery(percent: $0.percent, onBattery: $0.onBattery) } }
    /// 確認用：IOPMAssertion を作った回数
    private(set) var acquireCount = 0

    init(app: App) { self.app = app; super.init() }

    /// 設定 awakeWhileWatching（既定 true）
    var enabled: Bool { app?.defaults.object(forKey: "awakeWhileWatching") as? Bool ?? true }
    var holding: Bool { assertionID != 0 }
    /// 作業と今日の記録のメニューの 1 行
    var statusText: String? { holding ? "スリープを止めています（見張り中）" : nil }

    /// 合図のセッションが変わったとき・設定が変わったとき・1 分おき（持っている間だけ）に呼ぶ
    func reevaluate(now: Date = Date()) {
        guard let app else { return }
        let n = enabled ? app.signals.requestedWatchCount : 0
        let battery = n > 0 ? batteryProvider() : nil          // 見張りが無いときは電池を読まない
        let ev = AwakePure.step(&state, enabled: enabled, requested: n, now: now.timeIntervalSince1970, battery: battery)
        switch ev {
        case .none: break
        case .acquire: acquire(); startTimer()
        case .release: releaseAssertion(); stopTimer()
        case .releaseLimit:
            releaseAssertion(); stopTimer()
            app.speak(app.line("awake_limit", "3 時間たったので、スリープを止めるのをやめました。"))
        case .releaseBattery:
            releaseAssertion(); stopTimer()
            app.speak(app.line("awake_battery", "電池が少なくなったので、スリープを止めるのをやめました。"))
        }
    }

    private func acquire() {
        guard assertionID == 0 else { return }
        var id = IOPMAssertionID(0)
        let r = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                            IOPMAssertionLevel(kIOPMAssertionLevelOn), Self.assertionName as CFString, &id)
        if r == kIOReturnSuccess { assertionID = id; acquireCount += 1 }
        else { state = AwakePure.State() }                        // 取れなかった。何もしない（次の見直しでもう一度）
    }

    private func releaseAssertion() {
        guard assertionID != 0 else { return }
        IOPMAssertionRelease(assertionID)
        assertionID = 0
    }

    /// 持っている間だけ、3 時間と電池を 1 分おきに見直す（持っていないときはタイマーを動かさない）
    private func startTimer() {
        timer?.invalidate()
        timer = app?.every(60) { [weak self] in self?.reevaluate() }
    }
    private func stopTimer() { timer?.invalidate(); timer = nil }

    deinit { if assertionID != 0 { IOPMAssertionRelease(assertionID) } }
}
