// 重い処理（ffmpeg・書き出し・文字起こしなど）を自動で見つけて、終わるまで見張る
// 5 秒おきにプロセス一覧を読み、CPU を使い続けているものを「始まった」、消えたら「終わった」と見なす
import AppKit

// MARK: 判定・読み取り（純粋。App に依存しない）
// PURE-BEGIN
/// 見張り 1 件の状態遷移
struct AWState {
    var started = false
    var highSince: Double? = nil
    var lowSince: Double? = nil
    var startedAt: Double? = nil
    mutating func reset() { self = AWState() }
}
enum AWEvent: Equatable { case none, started, ended }

/// 走査の間隔（案 3）。対象が 1 つも見つからない走査が続いたら 5 → 15 → 30 秒に伸ばし、見つかったら 5 秒に戻す
struct AWBackoff: Equatable {
    static let steps: [Double] = [5, 15, 30]
    static let emptyPerStep = 6                 // 空振りがこの回数続くごとに 1 段伸ばす
    private(set) var empty = 0
    var interval: Double { Self.steps[min(empty / Self.emptyPerStep, Self.steps.count - 1)] }
    /// 1 回の走査の結果を入れて、次の間隔（秒）を返す
    mutating func feed(found: Bool) -> Double {
        empty = found ? 0 : min(empty + 1, Self.emptyPerStep * Self.steps.count)
        return interval
    }
}

enum AWRule {
    static let minAge = 20.0, highUsage = 0.3, appHigh = 30.0, appLow = 60.0

    /// 1 回分の観測 → 状態遷移。usage は直近 10 秒の CPU（1 コア = 1.0）。gone = プロセスが消えた
    /// 終わりのとき、lowSince / startedAt は残す（呼び出し側が所要時間を出して reset する）
    static func step(_ s: inout AWState, isApp: Bool, now: Double, age: Double, usage: Double?, gone: Bool) -> AWEvent {
        if gone { return s.started ? .ended : .none }
        guard let u = usage else { return .none }
        if !isApp {                                    // プロセス型：条件を満たしたら開始。終わりは消えたとき
            if !s.started && age >= minAge && u >= highUsage {
                s.started = true; s.startedAt = now - age
                return .started
            }
            return .none
        }
        // アプリ型：高い状態が 30 秒続けば開始、低い状態が 60 秒続けば終了
        if u >= highUsage {
            s.lowSince = nil
            if s.highSince == nil { s.highSince = now }
            if !s.started, age >= minAge, let h = s.highSince, now - h >= appHigh {
                s.started = true; s.startedAt = h
                return .started
            }
        } else {
            if !s.started { s.highSince = nil; return .none }
            if s.lowSince == nil { s.lowSince = now }
            if let l = s.lowSince, now - l >= appLow { return .ended }
        }
        return .none
    }

    /// CPU 履歴 [(時刻, 累計 CPU 秒)] から直近 10 秒ほどの使用率を出す。足りなければ nil
    static func usage(_ hist: [(t: Double, cpu: Double)], now: Double) -> Double? {
        guard let cur = hist.last else { return nil }
        guard let old = hist.last(where: { $0.t <= now - 9 }), cur.t > old.t else { return nil }
        return max(0, (cur.cpu - old.cpu) / (cur.t - old.t))
    }

    static let defaultProcs: Set<String> = [
        "ffmpeg", "handbrakecli", "x264", "x265", "mlx_whisper", "whisper", "whisper-cli", "whisper-cpp",
        "realesrgan-ncnn-vulkan", "hermes-ffmpeg",
    ]
    static let defaultApps: Set<String> = ["adobe media encoder", "compressor", "handbrake", "topaz video ai"]

    /// 実行ファイル名（と python の引数）→ (表示名, アプリ型か)。対象外は nil
    static func match(base: String, args: [String]?, extra: [String]) -> (name: String, isApp: Bool)? {
        let low = base.lowercased()
        if defaultApps.contains(low) || low.range(of: #"^adobe (premiere pro|media encoder)( [0-9]{4})?$"#, options: .regularExpression) != nil { return (base, true) }
        if defaultProcs.contains(low) { return (base, false) }
        if extra.contains(where: { $0.lowercased() == low }) { return (base, false) }
        if low.hasPrefix("python"), let a = args {
            // 引数の「ファイル名らしい部分」に mlx_whisper / whisper を含むもの
            for x in a.dropFirst() {
                let l = ((x as NSString).lastPathComponent).lowercased()
                if l.contains("mlx_whisper") { return ("mlx_whisper", false) }
                if l == "whisper" || l.hasPrefix("whisper") || l == "-m whisper" { return ("whisper", false) }
            }
            if a.count >= 3, a[1] == "-m", a[2].lowercased().contains("whisper") {
                return (a[2].lowercased().contains("mlx") ? "mlx_whisper" : "whisper", false)
            }
        }
        return nil
    }
}

struct ProcRow {
    var pid: Int32, ppid: Int32
    var path: String
    var start: Double        // 起動時刻（epoch 秒）
}

enum ProcReader {
    static let me = getuid()

    /// 自分のユーザーのプロセス一覧
    static func list() -> [ProcRow] {
        let n0 = proc_listallpids(nil, 0)
        if n0 <= 0 { return [] }
        var pids = [pid_t](repeating: 0, count: Int(n0) + 64)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        if n <= 0 { return [] }
        var out: [ProcRow] = []
        var pathBuf = [CChar](repeating: 0, count: 4096)
        for pid in pids.prefix(Int(n)) where pid > 0 {
            var info = proc_bsdinfo()
            let r = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size))
            if r != Int32(MemoryLayout<proc_bsdinfo>.size) || info.pbi_uid != me { continue }
            let len = proc_pidpath(pid, &pathBuf, UInt32(pathBuf.count))
            let path = len > 0 ? String(cString: pathBuf) : ""
            let start = Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1_000_000
            out.append(ProcRow(pid: pid, ppid: Int32(info.pbi_ppid), path: path, start: start))
        }
        return out
    }

    private static let timebase: (Double, Double) = {
        var t = mach_timebase_info_data_t(); mach_timebase_info(&t)
        return (Double(t.numer), Double(t.denom))
    }()

    /// 累計 CPU 秒（user + system）。読めなければ nil
    static func cpuSeconds(_ pid: pid_t) -> Double? {
        var ri = rusage_info_v2()
        let r = withUnsafeMutablePointer(to: &ri) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V2, $0) }
        }
        if r != 0 { return nil }
        let ticks = Double(ri.ri_user_time) + Double(ri.ri_system_time)
        return ticks * timebase.0 / timebase.1 / 1_000_000_000
    }

    /// 引数（KERN_PROCARGS2）。読めなければ nil
    static func args(_ pid: pid_t) -> [String]? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        if sysctl(&mib, 3, nil, &size, nil, 0) != 0 || size <= 8 { return nil }
        size = min(size, 256 * 1024)
        var buf = [UInt8](repeating: 0, count: size)
        if sysctl(&mib, 3, &buf, &size, nil, 0) != 0 || size <= 8 { return nil }
        let argc = Int(buf.withUnsafeBytes { $0.load(as: Int32.self) })
        var i = 4
        while i < size && buf[i] != 0 { i += 1 }        // 実行パス
        while i < size && buf[i] == 0 { i += 1 }        // 詰め物
        var out: [String] = []
        while i < size && out.count < min(argc, 64) {
            var j = i
            while j < size && buf[j] != 0 { j += 1 }
            out.append(String(decoding: buf[i..<j], as: UTF8.self))
            i = j + 1
        }
        return out
    }

    /// 祖先に deskpet 本体（--run・見張り・ドロップの実行を含む）がいるか
    static func underDeskpet(_ pid: pid_t, rows: [Int32: ProcRow]) -> Bool {
        var cur = rows[pid]?.ppid ?? 0
        var hops = 0
        while cur > 1 && hops < 8 {
            guard let r = rows[cur] else { return false }
            if r.path.hasSuffix("deskpet.app/Contents/MacOS/deskpet") { return true }
            // Claude Code の下で動く処理は、フックの合図が知らせるので二重にしない
            if r.path.hasSuffix("/claude") || r.path.contains("/claude/versions/") { return true }
            cur = r.ppid; hops += 1
        }
        return false
    }

    /// 見張り候補（対象の名前に合い、deskpet の子孫でないもの）の観測
    struct Seen { var pid: Int32; var name: String; var isApp: Bool; var start: Double; var cpu: Double }
    static func scan(extra: [String]) -> [Seen] {
        let rows = list()
        var map: [Int32: ProcRow] = [:]
        for r in rows { map[r.pid] = r }
        var out: [Seen] = []
        for r in rows {
            let base = (r.path as NSString).lastPathComponent
            if base.isEmpty { continue }
            let isPy = base.lowercased().hasPrefix("python")
            guard let m = AWRule.match(base: base, args: isPy ? args(r.pid) : nil, extra: extra) else { continue }
            if underDeskpet(r.pid, rows: map) { continue }
            guard let cpu = cpuSeconds(r.pid) else { continue }
            out.append(Seen(pid: r.pid, name: m.name, isApp: m.isApp, start: r.start, cpu: cpu))
        }
        return out
    }
}
// PURE-END

final class AutoWatch: NSObject {
    weak var app: App?

    private struct Track {
        var name: String, isApp: Bool, start: Double
        var hist: [(t: Double, cpu: Double)] = []
        var st = AWState()
        var lastWork = Date.distantPast
        var missed = 0
    }
    private var tracks: [String: Track] = [:]        // キー = "pid:起動時刻"
    private var timer: Timer?
    private var busy = false
    private var announced: [String: Date] = [:]      // 名前ごとの「見張ります」の最終時刻
    private var backoff = AWBackoff()                // 走査の間隔（見つからない間は伸ばす）
    private(set) var interval = AWBackoff.steps[0]

    init(app: App) { self.app = app }

    var enabled: Bool {
        get { (app?.defaults.object(forKey: "autoWatch") as? Bool) ?? false }
        set {
            let was = enabled
            app?.defaults.set(newValue, forKey: "autoWatch")
            if was && !newValue { clearAll() }
            if !was && newValue { backoff = AWBackoff(); if timer != nil, interval != backoff.interval { schedule(backoff.interval) } }
        }
    }

    private var extraNames: [String] {
        (app?.defaults.array(forKey: "autoWatchNames") as? [Any])?.compactMap { $0 as? String } ?? []
    }

    var statusText: String? {
        guard enabled else { return nil }
        let live = tracks.values.filter { $0.st.started }
        guard let first = live.first else { return nil }
        return live.count == 1 ? "自動見張り中：\(first.name)" : "自動見張り中：\(first.name) ほか \(live.count - 1) 件"
    }

    func start() { schedule(backoff.interval) }

    private func schedule(_ sec: Double) {
        timer?.invalidate()
        interval = sec
        timer = app?.every(sec) { [weak self] in self?.tick() }
    }

    private var ignored = Set<String>()
    func fillJobs(_ menu: NSMenu) {
        for (key,t) in tracks.sorted(by: { $0.key < $1.key }) where t.st.started {
            let row = menu.addItem(withTitle: "このプロセスの見張りを解除：\(t.name) (\(key.split(separator:":")[0]))", action:#selector(stopJob(_:)),keyEquivalent:"")
            row.representedObject = key; row.target = self
        }
    }
    @objc private func stopJob(_ row:NSMenuItem) {
        guard let key = row.representedObject as? String, tracks[key]?.st.started == true else { return }
        ignored.insert(key); tracks[key] = nil
        app?.signals.inject("idle",session:"auto:\(key.split(separator:":")[0])")
    }
    private func clearAll() {
        ignored.removeAll()
        for (key, t) in tracks where t.st.started { app?.signals.inject("idle", session: "auto:\(key.split(separator: ":")[0])") }
        tracks.removeAll()
        app?.updateRest()
    }

    private func tick() {
        guard enabled, !busy else { return }
        busy = true
        let extra = extraNames
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let seen = ProcReader.scan(extra: extra)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.busy = false
                if self.enabled { self.apply(seen, now: Date().timeIntervalSince1970) }
            }
        }
    }

    func apply(_ seen: [ProcReader.Seen], now: Double) {
        guard let app = app else { return }
        // 対象が 1 つも見つからない走査が続くあいだは、間隔を伸ばす（見つかったら 5 秒に戻る）
        let next = backoff.feed(found: !seen.isEmpty || tracks.values.contains { $0.st.started })
        if next != interval { schedule(next) }
        var present = Set<String>()
        for s in seen {
            let key = "\(s.pid):\(Int(s.start))"
            present.insert(key)
            if ignored.contains(key) { continue }
            var t = tracks[key] ?? Track(name: Lines.clean(s.name, limit: 30), isApp: s.isApp, start: s.start)
            t.missed = 0
            t.hist.append((now, s.cpu))
            t.hist = Array(t.hist.suffix(6))
            let ev = AWRule.step(&t.st, isApp: t.isApp, now: now, age: now - t.start,
                                 usage: AWRule.usage(t.hist, now: now), gone: false)
            if ev == .started { began(key, &t) }
            else if ev == .ended {                                                  // アプリ型：低い状態が続いた
                finish(key, t, now: now)
                t.st.reset()
            }
            else if t.st.started, Date().timeIntervalSince(t.lastWork) >= 300 {      // 5 分おきに入れ直す
                t.lastWork = Date()
                app.signals.inject("work", session: "auto:\(s.pid)")
            }
            tracks[key] = t
        }
        ignored.formIntersection(present)
        // 見えなくなったもの
        for (key, var t) in tracks where !present.contains(key) {
            let ev = AWRule.step(&t.st, isApp: t.isApp, now: now, age: now - t.start, usage: nil, gone: true)
            if ev == .ended { finish(key, t, now: now) }
            tracks[key] = nil
        }
        app.meltypeBridge.noteHeavyJobChanged(active: tracks.values.contains { $0.st.started })
        app.updateRest()
    }

    private func began(_ key: String, _ t: inout Track) {
        guard let app = app else { return }
        t.lastWork = Date()
        let pid = key.split(separator: ":")[0]
        app.signals.inject("work", session: "auto:\(pid)")
        if let last = announced[t.name], Date().timeIntervalSince(last) < 600 { return }
        announced[t.name] = Date()
        app.speak("\(t.name) を見張ります。")
    }

    private func finish(_ key: String, _ t: Track, now: Double) {
        guard let app = app else { return }
        let pid = key.split(separator: ":")[0]
        let end = t.isApp ? (t.st.lowSince ?? now) : now
        let begin = t.st.startedAt ?? t.start
        let min = Swift.max(1, Int(((end - begin) / 60).rounded()))
        app.signals.inject("idle", session: "auto:\(pid)")
        app.speak("\(t.name) の処理が落ち着いたようです（約\(min) 分）。結果を確認してください。")
        app.stats.note(.autoWatchDone)
    }
}
