// 外からの合図（Claude Code のフック・見張りコマンド → キャラ）
// 送る側は同じ実行ファイルを引数つきで呼ぶ（CLI）。届け方は分散通知だけで、ポートは開けない
import AppKit

/// 合図の通り道の名前。確認用には環境変数 DESKPET_SIGNAL_NAME（jp.ryo.deskpet. で始まるもの）で別の通り道にでき、
/// 動いている本物の deskpet に試験の合図が届かない
let signalName = Notification.Name(ProcessInfo.processInfo.environment["DESKPET_SIGNAL_NAME"]
    .flatMap { $0.hasPrefix("jp.ryo.deskpet.") && $0 != "jp.ryo.deskpet.signal" ? $0 : nil } ?? "jp.ryo.deskpet.signal")
let signalKinds = ["work", "waiting", "done", "failed", "idle", "say"]

// MARK: - 送る側
enum CLI {
    static let usage = """
    使い方: deskpet [オプション]
      --signal KIND [TEXT] [--session ID]   KIND = work / waiting / done / failed / idle / say
      --hook                                Claude Code のフック用（stdin の JSON を読む）
      --hermes-hook                         Hermes のフック用（stdin の JSON を読む。docs/HERMES_HOOK.md）
      --run -- CMD ARGS...                  コマンドを実行して、終わりを知らせる
      --watch-pid PID [名前]                そのプロセスが終わるまで待って知らせる
      --watch-file PATH                     ファイルのサイズが安定したら知らせる（推定）
      --help-signal                         この説明
    """

    static func run(_ args: [String]) -> Int32? {
        guard let head = args.first else { return nil }
        let rest = Array(args.dropFirst())
        switch head {
        case "--signal": return signalCommand(rest)
        case "--hook": return hookCommand()
        case "--hermes-hook": return hermesHookCommand()      // HermesHook.swift
        case "--run": return runCommand(rest)
        case "--watch-pid": return watchPid(rest)
        case "--watch-file": return watchFile(rest)
        case "--help-signal": print(usage); return 0
        default: return nil
        }
    }

    // 分散通知で送る（text 200 文字・session 100 文字で切る）
    static func send(_ kind: String, _ text: String = "", session: String = "cli") {
        let info = ["kind": kind, "text": String(text.prefix(200)), "session": String(session.prefix(100))]
        DistributedNotificationCenter.default().postNotificationName(
            signalName, object: nil, userInfo: info, deliverImmediately: true)
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))   // 即終了で通知が落ちないように
    }

    static func fail(_ msg: String) -> Int32 {
        FileHandle.standardError.write(Data((msg + "\n" + usage + "\n").utf8))
        return 2
    }

    static func signalCommand(_ a: [String]) -> Int32 {
        var rest = a, session = "cli"
        if let i = rest.firstIndex(of: "--session") {
            guard i + 1 < rest.count else { return fail("--session に ID がありません") }
            session = rest[i + 1]; rest.removeSubrange(i...(i + 1))
        }
        guard let kind = rest.first, signalKinds.contains(kind) else { return fail("KIND が不正です") }
        send(kind, rest.dropFirst().joined(separator: " "), session: session)
        return 0
    }

    /// フック入力 → 合図。純粋関数
    static func hookSignal(_ json: [String: Any]) -> (kind: String, text: String, session: String)? {
        guard let ev = json["hook_event_name"] as? String else { return nil }
        let sid = (json["session_id"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "?"
        let session = "cc-" + sid
        let kind: String
        switch ev {
        case "UserPromptSubmit", "PreToolUse", "PostToolUse", "SubagentStart": kind = "work"
        case "Notification":
            let msg = json["message"] as? String ?? ""
            if (json["notification_type"] as? String) == "idle_prompt"
                || msg.contains("waiting for your input") { return nil }
            kind = "waiting"
        case "Stop": kind = "done"
        case "SessionEnd": kind = "idle"
        default:
            // ツール 1 回の失敗（PostToolUseFailure など）は作業の途中なので失敗扱いにしない。止まったものだけ失敗
            if ev.contains("Tool") { kind = "work" }
            else if ev.hasPrefix("Stop") && (ev.contains("Fail") || ev.contains("Error")) { kind = "failed" }
            else { return nil }
        }
        return (kind, "", session)
    }

    static func hookCommand() -> Int32 {
        var data = Data()
        let limit = 2 * 1024 * 1024
        let fh = FileHandle.standardInput
        var over = false
        while true {                                   // 上限を超えた分も最後まで読み捨てる（書き手を EPIPE にしない）
            let chunk = fh.availableData
            if chunk.isEmpty { break }
            if !over { data.append(chunk); over = data.count > limit }
        }
        if over { return 0 }                           // 切り詰めた JSON は読めないので、何もしない
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let s = hookSignal(obj) {
            send(s.kind, s.text, session: s.session)
        }
        return 0                                       // 何があっても静かに 0
    }

    static func runCommand(_ a: [String]) -> Int32 {
        var cmd = a
        if cmd.first == "--" { cmd.removeFirst() }
        guard let first = cmd.first else { return fail("コマンドがありません") }
        let name = (first as NSString).lastPathComponent
        let session = "run-\(getpid())"
        send("work", "", session: session)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        p.arguments = cmd
        do { try p.run() } catch {
            send("failed", "\(name) を起動できませんでした。", session: session)
            return 127
        }
        // Ctrl-C は子にも届くので、こちらは無視して子の終わりを待つ（子を起動した後に無視する＝子には引き継がない）。
        // TERM・HUP は子に伝えて待つ
        let guards = trap([SIGINT: { }, SIGTERM: { p.terminate() }, SIGHUP: { p.terminate() }])
        let alive = keepAlive(session)
        p.waitUntilExit()
        alive.cancel(); _ = guards
        let code = p.terminationStatus
        if p.terminationReason == .uncaughtSignal {
            send("idle", "", session: session)
            send("say", "\(name) を止めました。", session: "cli")
            return 128 + code
        }
        if code == 0 { send("done", "\(name) が終わりました。", session: session) }
        else { send("failed", "\(name) が失敗しました（コード \(code)）。", session: session) }
        return code
    }

    /// シグナルを受けて handler を呼ぶ（既定の動き＝即終了は止める）。返り値を持っている間だけ有効
    static func trap(_ table: [Int32: () -> Void]) -> [DispatchSourceSignal] {
        table.map { sig, f in
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .global())
            src.setEventHandler(handler: f)
            src.resume()
            return src
        }
    }

    /// 見張りを Ctrl-C などで止めたら、作業中を解いてから終わる（30 分「作業中」のまま残さない）
    static func stopOnSignal(_ session: String) -> [DispatchSourceSignal] {
        let bye = { send("idle", "", session: session); exit(130) }
        return trap([SIGINT: bye, SIGTERM: bye, SIGHUP: bye])
    }

    /// 長い見張りでもアプリ側の 30 分の掃除で消えないよう、5 分おきに作業中を送り直す
    static func keepAlive(_ session: String) -> DispatchSourceTimer {
        let t = DispatchSource.makeTimerSource(queue: .global())
        t.schedule(deadline: .now() + 300, repeating: 300)
        t.setEventHandler { send("work", "", session: session) }
        t.resume()
        return t
    }

    static func watchPid(_ a: [String]) -> Int32 {
        guard let s = a.first, let pid = Int32(s), pid > 0 else { return fail("PID が不正です") }
        let name = a.count > 1 ? a[1] : s
        let session = "pid-\(pid)-\(getpid())"          // 見張り先の pid と、この CLI の pid（CLI が消えたら数えなくなる。S4）
        send("work", "", session: session)
        let guards = stopOnSignal(session), alive = keepAlive(session)
        defer { alive.cancel(); _ = guards }
        while true {
            if kill(pid, 0) != 0 && errno == ESRCH { break }
            Thread.sleep(forTimeInterval: 1)
        }
        send("done", "\(name) が終わりました。", session: session)
        return 0
    }

    static func watchFile(_ a: [String]) -> Int32 {
        guard let path = a.first, !path.isEmpty else { return fail("PATH がありません") }
        let name = (path as NSString).lastPathComponent
        let session = "file-\(getpid())"
        send("work", "", session: session)
        let guards = stopOnSignal(session), alive = keepAlive(session)
        defer { alive.cancel(); _ = guards }
        var last: UInt64? = nil, same = 0
        while true {
            let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? UInt64) ?? nil
            if let size = size {
                same = (size > 0 && size == last) ? same + 1 : 0
                last = size
                if same >= 3 { break }
            } else { last = nil; same = 0 }
            Thread.sleep(forTimeInterval: 2)
        }
        send("idle", session: session)
        send("say", "\(name) のサイズが安定しました（完成は未確認）。", session: session)
        return 0
    }
}

// MARK: - 受ける側（アプリ）
final class SignalCenter {
    weak var app: App?
    private var sessions: [String: (state: String, seen: Date)] = [:]
    private var lastDone: [String: Date] = [:]
    /// アプリの中（inject）から入れた見張りの名前。送り主の pid が名前から分からないもの（drop:…・古い形の pid-）は、ここにあるものだけ眠らせない数に入れる（S4）
    private var insideSessions = Set<String>()
    private var sweeper: Timer?

    init(app: App) { self.app = app }

    var enabled: Bool {
        get { (app?.defaults.object(forKey: "signals") as? Bool) ?? true }
        set {
            app?.defaults.set(newValue, forKey: "signals")
            if !newValue { sessions.removeAll(); insideSessions.removeAll(); app?.awake.reevaluate() }
        }
    }
    /// 自分で頼んだ見張り（--run・--watch-pid・--watch-file・ファイルを落とした見張り）で作業中のものの数（案 8）
    /// --run と --watch-file は送っている CLI 自身の pid が分かるので、CLI が消えていたら（SIGKILL など）数えない
    var requestedWatchCount: Int {
        sessions.reduce(0) { n, kv in
            guard kv.value.state == "work", AwakePure.isRequested(session: kv.key) else { return n }
            if let pid = AwakePure.ownerPid(session: kv.key) { if !AwakeProbe.alive(pid) { return n } }
            else if AwakePure.countsOnlyInside(session: kv.key), !insideSessions.contains(kv.key) { return n }       // S4：送り主が分からない名前は、アプリの中から入れたものだけ数える
            return n + 1
        }
    }
    var hasWork: Bool { enabled && sessions.values.contains { $0.state == "work" } }
    var hasWaiting: Bool { enabled && sessions.values.contains { $0.state == "waiting" } }

    func start() {
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(received(_:)), name: signalName, object: nil,
            suspensionBehavior: .deliverImmediately)
        sweeper = app?.every(60) { [weak self] in self?.sweep() }
    }

    /// アプリの中から合図を入れる（ファイルを落とした見張り・重い処理の自動見張りなど）
    func inject(_ kind: String, text: String = "", session: String) {
        handle(["kind": kind, "text": text, "session": session], inside: true)
    }

    @objc private func received(_ n: Notification) {
        if Thread.isMainThread { handle(n.userInfo) }
        else { DispatchQueue.main.async { [weak self] in self?.handle(n.userInfo) } }
    }

    /// inside: アプリ内の機能（ドロップの見張り・自動見張り）からの合図。「Claude Code・見張りの知らせ」を切っていても受ける
    private func handle(_ info: [AnyHashable: Any]?, inside: Bool = false) {
        guard enabled || inside, let app = app,
              let kind = info?["kind"] as? String, signalKinds.contains(kind) else { return }
        let text = Lines.clean(info?["text"] as? String ?? "", limit: 80)
        var session = Lines.clean(info?["session"] as? String ?? "", limit: 100)
        if session.isEmpty { session = "?" }
        let canPlay = !(app.view?.dragging ?? false)
        let now = Date()
        switch kind {
        case "work":
            app.fx.workSignal(session)                  // 案 26：作業の始まりの時刻を覚える（最初の work から）
            sessions[session] = ("work", now)
            if inside { insideSessions.insert(session) }
        case "waiting":
            let was = sessions[session]?.state
            app.fx.workWaiting(session)                 // 案 26：確認待ちの間は作業の長さに入れない
            sessions[session] = ("waiting", now)
            if was != "waiting" {
                if canPlay { app.scene.play(.waving, loops: 1) }
                app.speak(text.isEmpty ? app.line("cc_waiting", "確認をお願いします。") : text)
            }
        case "done":
            sessions[session] = nil; insideSessions.remove(session)
            if let t = lastDone[session], now.timeIntervalSince(t) < 3 { break }
            lastDone[session] = now
            app.stats.note(.taskDone)
            app.fx.finished(session: session, success: true)     // 案 26：60 秒以上続いた作業なら紙吹雪
            if canPlay { app.scene.play(.jumping, loops: 2) }
            app.speak(text.isEmpty ? app.line("cc_done", "終わりました。おつかれさまです。") : text)
        case "failed":
            sessions[session] = nil; insideSessions.remove(session)
            app.fx.finished(session: session, success: false)    // 案 26：失敗では出さない（始まりの時刻だけ忘れる）
            if canPlay { app.scene.play(.failed, loops: 1) }
            app.speak(text.isEmpty ? app.line("cc_failed", "うまくいかなかったみたいです。") : text)
        case "idle":
            sessions[session] = nil; insideSessions.remove(session)
            app.fx.workCancelled(session)
        default:                                       // say
            if !text.isEmpty { app.speak(text) }
        }
        if kind != "say" {
            app.sessionDots.record(session: session, kind: kind, text: text, appBundleID: info?["app"] as? String)
        }
        app.updateRest()
        app.awake.reevaluate()
    }

    private func sweep() {
        let limit = Date().addingTimeInterval(-30 * 60)
        let before = sessions.count
        sessions = sessions.filter { $0.value.seen > limit }
        insideSessions = insideSessions.filter { sessions[$0] != nil }
        lastDone = lastDone.filter { $0.value > limit }
        if sessions.count != before { app?.updateRest(); app?.awake.reevaluate() }
    }

    func statusText() -> String? {
        guard enabled else { return nil }
        let w = sessions.values.filter { $0.state == "work" }.count
        let q = sessions.values.filter { $0.state == "waiting" }.count
        var parts: [String] = []
        if w > 0 { parts.append("作業中 \(w)") }
        if q > 0 { parts.append("確認待ち \(q)") }
        return parts.isEmpty ? nil : "知らせ：" + parts.joined(separator: "・")
    }
}