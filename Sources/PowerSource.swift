// 電源の種類（電池で動いているか）。案 6「電池のときも省エネ」。許可は要らない（電源の状態を読むだけ）
// 電池の無い Mac（デスクトップ）は、いつも「電源につながっている」と扱う
import Foundation
import IOKit.ps

// PURE-BEGIN
enum PowerPure {
    /// IOPSGetProvidingPowerSourceType の文字列から「電池で動いている」か。
    /// "Battery Power" だけが電池。"AC Power"・"UPS Power"・取れなかったとき（nil）・知らない文字列は、電源につながっている扱い
    static func onBattery(providingType t: String?) -> Bool { t == "Battery Power" }
}
// PURE-END

/// 電源の種類を読み、変わったときに知らせる（IOPSNotificationCreateRunLoopSource）。
/// 描くたびには読まない。読むのは起動時と変化の通知のときだけ
final class PowerWatch {
    private(set) var onBattery = false
    var onChange: ((Bool) -> Void)?
    private var source: CFRunLoopSource?

    init() { onBattery = Self.read() }
    deinit { stop() }

    /// 電源の種類を今すぐ読む（IOKit が返さない・電池が無い Mac は false）
    static func read() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return false }
        let t = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
        return PowerPure.onBattery(providingType: t)
    }

    func start() {
        guard source == nil else { return }
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        guard let s = IOPSNotificationCreateRunLoopSource({ c in
            guard let c else { return }
            let me = Unmanaged<PowerWatch>.fromOpaque(c).takeUnretainedValue()
            DispatchQueue.main.async { me.refresh() }
        }, ctx)?.takeRetainedValue() else { return }
        source = s
        CFRunLoopAddSource(CFRunLoopGetMain(), s, .commonModes)
    }
    func stop() {
        if let s = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes); source = nil }
    }
    private func refresh() {
        let now = Self.read()
        guard now != onBattery else { return }
        onBattery = now
        onChange?(now)
    }
}
