// Mac の調子：メモリ・CPU・電池を 10 秒おきに測り、困りそうなときだけ知らせる（権限不要の項目のみ）
import AppKit
import IOKit.ps

// MARK: 判定（純粋）
struct MacSample {
    var memUsage: Double?        // 0〜1
    var memPressure: Int32?      // 1 正常 / 2 警告 / 4 危険
    var cpu: Double?             // 0〜1（初回 nil）
    var battery: Int?            // 0〜100（電池なしは nil）
    var onBattery: Bool = false
}

enum MacAlert: Equatable { case mem, cpu, battLow, battCrit }

struct MacJudge {
    static let interval: TimeInterval = 30 * 60
    private(set) var memHigh = false
    private(set) var cpuHigh = false
    private(set) var cpuHist: [Double] = []
    private(set) var lowDone = false
    private(set) var critDone = false
    private var last: [MacAlert: Date] = [:]

    private mutating func fire(_ a: MacAlert, _ now: Date, _ out: inout [MacAlert]) {
        if let t = last[a], now.timeIntervalSince(t) < Self.interval { return }
        last[a] = now
        out.append(a)
    }

    mutating func feed(_ s: MacSample, now: Date) -> [MacAlert] {
        var out: [MacAlert] = []
        // メモリ：逼迫レベルがあればそれ、無ければ使用率（0.92 で入り 0.85 未満で解除）
        let memNow: Bool?
        if let p = s.memPressure { memNow = p >= 2 ? true : (p <= 1 ? false : memHigh) }
        else if let u = s.memUsage { memNow = u >= 0.92 ? true : (u < 0.85 ? false : memHigh) }
        else { memNow = nil }
        if let m = memNow {
            if m && !memHigh { fire(.mem, now, &out) }
            memHigh = m
        }
        // CPU：直近 3 回の平均
        if let c = s.cpu {
            cpuHist.append(c); if cpuHist.count > 3 { cpuHist.removeFirst() }
            if cpuHist.count == 3 {
                let avg = cpuHist.reduce(0, +) / 3
                if avg >= 0.85 && !cpuHigh { cpuHigh = true; fire(.cpu, now, &out) }
                else if avg < 0.60 { cpuHigh = false }
            }
        }
        // 電池
        if let b = s.battery {
            if !s.onBattery { lowDone = false; critDone = false }
            else {
                if b <= 10 && !critDone { critDone = true; lowDone = true; fire(.battCrit, now, &out) }
                else if b <= 20 && !lowDone { lowDone = true; fire(.battLow, now, &out) }
            }
        }
        return out
    }
}

enum MacText {
    static func percent(_ v: Double) -> Int { Int((min(max(v, 0), 1) * 100).rounded()) }
    static func statusLine(_ s: MacSample) -> String? {
        var parts: [String] = []
        if let m = s.memUsage { parts.append("メモリ \(percent(m))%") }
        if let c = s.cpu { parts.append("CPU \(percent(c))%") }
        if let b = s.battery { parts.append("電池 \(b)%") }
        return parts.isEmpty ? nil : parts.joined(separator: "・")
    }
}

// MARK: 実測
enum MacProbe {
    static func memoryUsage() -> Double? {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        var pageSize: vm_size_t = 0
        guard host_page_size(mach_host_self(), &pageSize) == KERN_SUCCESS, pageSize > 0 else { return nil }
        let pages = UInt64(stats.wire_count) + UInt64(stats.active_count) + UInt64(stats.compressor_page_count)
        let total = Double(ProcessInfo.processInfo.physicalMemory)
        guard total > 0 else { return nil }
        return min(1, max(0, Double(pages) * Double(pageSize) / total))
    }

    static func memoryPressure() -> Int32? {
        var v: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &v, &size, nil, 0) == 0, v > 0 else { return nil }
        return v
    }

    /// user+system+nice / 全体 の生カウンタ（busy, total）
    static func cpuTicks() -> (busy: UInt64, total: UInt64)? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return nil }
        let t = info.cpu_ticks
        let user = UInt64(t.0), sys = UInt64(t.1), idle = UInt64(t.2), nice = UInt64(t.3)
        return (user + sys + nice, user + sys + idle + nice)
    }

    /// 差分から 0〜1。巻き戻りや変化なしは nil
    static func cpuLoad(prev: (busy: UInt64, total: UInt64)?, cur: (busy: UInt64, total: UInt64)?) -> Double? {
        guard let p = prev, let c = cur, c.total > p.total, c.busy >= p.busy else { return nil }
        return min(1, max(0, Double(c.busy - p.busy) / Double(c.total - p.total)))
    }

    static func battery() -> (percent: Int, onBattery: Bool)? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType,
                  let cur = d[kIOPSCurrentCapacityKey] as? Int,
                  let mx = d[kIOPSMaxCapacityKey] as? Int, mx > 0 else { continue }
            let pct = min(100, max(0, Int((Double(cur) / Double(mx) * 100).rounded())))
            let state = d[kIOPSPowerSourceStateKey] as? String
            return (pct, state == kIOPSBatteryPowerValue)
        }
        return nil
    }
}

// MARK: 本体
final class MacWatch {
    weak var app: App?
    private var timer: Timer?
    private var judge = MacJudge()
    private var prevTicks: (busy: UInt64, total: UInt64)?
    private var latest: MacSample?

    init(app: App) { self.app = app }

    var enabled: Bool {
        get { (app?.defaults.object(forKey: "macWatch") as? Bool) ?? true }
        set {
            app?.defaults.set(newValue, forKey: "macWatch")
            if !newValue { latest = nil; prevTicks = nil; judge = MacJudge() }
            else { measure() }
        }
    }

    var statusLine: String? {
        guard enabled, let s = latest else { return nil }
        return MacText.statusLine(s)
    }

    func start() {
        guard let app else { return }
        timer?.invalidate()
        timer = app.every(10) { [weak self] in self?.measure() }
        measure()
    }

    private func measure() {
        guard enabled else { return }
        let ticks = MacProbe.cpuTicks()
        var s = MacSample()
        s.memUsage = MacProbe.memoryUsage()
        s.memPressure = MacProbe.memoryPressure()
        s.cpu = MacProbe.cpuLoad(prev: prevTicks, cur: ticks)
        if let t = ticks { prevTicks = t }
        if let b = MacProbe.battery() { s.battery = b.percent; s.onBattery = b.onBattery }
        latest = s
        app?.meltypeBridge.noteMacSample(s)
        for a in judge.feed(s, now: Date()) { notify(a, s) }
    }

    private func notify(_ a: MacAlert, _ s: MacSample) {
        guard let app, app.panel != nil else { return }
        let drag = app.view?.dragging ?? false
        switch a {
        case .mem:
            if !drag { app.scene.play(.failed, loops: 1) }
            app.fx.sweat()                                       // 案 22：頭の上に汗（30 秒）
            // 知らせのきっかけは macOS の「逼迫」。使用率の数字は低く見えることがあり紛らわしいので添えない
            app.speak(app.line("mac_mem", "メモリがいっぱいです。使っていないアプリを閉じませんか。"))
        case .cpu:
            app.fx.sweat()                                       // 案 22：頭の上に汗（30 秒）
            app.speak(app.line("mac_cpu", "Mac ががんばりすぎています。重い作業が動いていませんか。"))
        case .battLow:
            let b = s.battery ?? 0
            let t = app.line("mac_batt_low", "電池が少なくなってきました（NN%）。")
            app.speak(t.contains("NN") ? t.replacingOccurrences(of: "NN", with: "\(b)") : t + "（\(b)%）")
        case .battCrit:
            app.speak(app.line("mac_batt_crit", "電池がもうすぐなくなります。充電しませんか。"))
        }
    }
}
