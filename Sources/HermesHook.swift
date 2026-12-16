// 案 11 Hermes の作業も見守る。Hermes のシェルフック（config.yaml の hooks:）から `deskpet --hermes-hook` を呼ぶと、
// 標準入力の JSON を読んで、Claude Code と同じ合図（作業中・完了・解除）に直して送る。受け取る側は今までのまま。
// 必ず 0 で、何も出力せず、1 秒以内に終わる（Hermes を止めない）。Hermes の設定には書かない（手順は docs/HERMES_HOOK.md）
import Foundation

// PURE-BEGIN
/// 1 つのセッションの作業中の時刻（epoch 秒）。first は最初の作業中、last は最後の作業中
struct HermesTimes: Equatable { var first: Double; var last: Double }

enum HermesHookLogic {
    /// 作業がこの秒数以上続いていたときだけ「完了」を知らせる（短い返事のたびには跳ねない）
    static let doneAfter: Double = 30
    /// 作業中の合図がこの秒数以上とだえたら、別の作業として数え直す
    static let staleGap: Double = 30 * 60
    /// 覚えておく長さ（1 日）と件数
    static let keepSec: Double = 86_400
    static let maxSessions = 200

    enum Action: Equatable {
        case none
        case work(session: String)
        case done(session: String, text: String)
        case idle(session: String)
    }

    enum Event: Equatable { case tool, end(completed: Bool) }

    /// セッション名に使える文字（英数字と . _ -）だけにする。ほかは _ に。長さは limit まで。空なら "_"
    static func safe(_ s: String, limit: Int) -> String {
        var out = ""
        for u in s.unicodeScalars.prefix(limit) {
            let v = u.value
            let ok = (v >= 0x30 && v <= 0x39) || (v >= 0x41 && v <= 0x5A) || (v >= 0x61 && v <= 0x7A) || u == "." || u == "_" || u == "-"
            out.unicodeScalars.append(ok ? u : "_")
        }
        return out.isEmpty ? "_" : out
    }

    /// 文字列の短い指紋（FNV-1a 32 ビットの 16 進 8 けた）。整形で情報が落ちた名前どうしを区別する
    static func fingerprint(_ s: String) -> String {
        var h: UInt32 = 2_166_136_261
        for b in s.utf8 { h ^= UInt32(b); h = h &* 16_777_619 }
        return String(format: "%08x", h)
    }

    /// safe に整える。文字を変えた・切ったときだけ「-指紋」を付けて（全体で limit 文字以内）、別の ID が同じ名前にならないようにする
    static func tag(_ s: String, limit: Int) -> String {
        if s.unicodeScalars.count <= limit, safe(s, limit: limit) == s { return s }
        return safe(s, limit: limit - 9) + "-" + fingerprint(s)
    }

    /// hermes:<プロファイル>:<セッション ID>（全体で 100 文字以内）
    static func sessionName(profile: String?, sessionID: String?) -> String {
        let p = (profile ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let s = (sessionID ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return "hermes:\(p.isEmpty ? "default" : tag(p, limit: 24)):\(s.isEmpty ? "unknown" : tag(s, limit: 60))"
    }

    /// Hermes のフック入力 → (場面, セッション名, プロファイル)。対象外は nil
    static func parse(_ json: [String: Any]) -> (event: Event, session: String, profile: String)? {
        guard let name = json["hook_event_name"] as? String else { return nil }
        let profile = (json["profile"] as? String) ?? ""
        let session = sessionName(profile: profile, sessionID: json["session_id"] as? String)
        let shown = profile.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "default" : safe(profile, limit: 24)
        switch name {
        case "post_tool_call":                       // 道具を 1 つ使い終えた（pre_tool_call は Hermes を止めうるので使わない）
            return (.tool, session, shown)
        case "on_session_end":                       // 返事の終わり（1 回ごとに来る）
            let extra = json["extra"] as? [String: Any] ?? [:]
            func flag(_ k: String) -> Bool? { (extra[k] as? Bool) ?? (json[k] as? Bool) }
            // 完了と言えるのは completed が true で、失敗・中断の印が無いときだけ。印が読めないときは何も言わない側へ
            let completed = flag("completed") == true && flag("failed") != true && flag("interrupted") != true
            return (.end(completed: completed), session, shown)
        default:
            return nil
        }
    }

    /// 状態（セッションごとの時刻）を更新して、送る合図を決める
    static func decide(_ json: [String: Any], table: inout [String: HermesTimes], now: Double) -> Action {
        guard let p = parse(json) else { return .none }
        switch p.event {
        case .tool:
            var t = table[p.session] ?? HermesTimes(first: now, last: now)
            if now - t.last > staleGap { t.first = now }       // 長くとだえたら別の作業
            t.last = now
            table[p.session] = t
            return .work(session: p.session)
        case .end(let completed):
            let t = table.removeValue(forKey: p.session)
            guard completed, let t, now - t.last <= staleGap, now - t.first >= doneAfter else { return .idle(session: p.session) }
            let text = p.profile == "default" ? "Hermes の作業が終わりました。おつかれさまです。" : "Hermes（\(p.profile)）の作業が終わりました。おつかれさまです。"
            return .done(session: p.session, text: text)
        }
    }

    /// 1 日たったもの・未来の時刻のもの（時計を進めてから戻したなど。1 分の誤差は許す）を消し、200 件を超えたら古い方から落とす
    static func prune(_ table: inout [String: HermesTimes], now: Double) {
        table = table.filter { now - $0.value.last <= keepSec && $0.value.last <= now + 60 }
        if table.count > maxSessions {
            let keep = table.sorted { $0.value.last > $1.value.last }.prefix(maxSessions)
            table = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
    }

    /// 保存した Data → 覚え。1 件ずつ読む（壊れた 1 件で全部を失わない）。JSON として読めないときだけ broken
    static func decodeTable(_ data: Data?) -> (table: [String: HermesTimes], broken: Bool) {
        guard let data, !data.isEmpty else { return ([:], false) }
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return ([:], true) }
        var out: [String: HermesTimes] = [:]
        for (k, v) in obj["sessions"] as? [String: Any] ?? [:] {
            guard let e = v as? [String: Any], let f = (e["first"] as? NSNumber)?.doubleValue, let l = (e["last"] as? NSNumber)?.doubleValue else { continue }
            out[k] = HermesTimes(first: f, last: l)
        }
        return (out, false)
    }

    static func encodeTable(_ t: [String: HermesTimes]) -> Data {
        let s = t.mapValues { ["first": $0.first, "last": $0.last] }
        return (try? JSONSerialization.data(withJSONObject: ["v": 1, "sessions": s], options: [.sortedKeys])) ?? Data()
    }
}
// PURE-END

/// 最初の作業中の時刻を覚えるファイル（Application Support/deskpet/hermes-sessions.json）。送る側は呼ばれるたびに別のプロセスなので、
/// 受け取る側ではなくここに置く。flock で同時に呼ばれても壊れないようにする。取れなければ覚えなしで続ける
enum HermesSessionFile {
    static var url: URL { DeskpetPaths.support.appendingPathComponent("hermes-sessions.json") }

    /// body に覚えを渡して更新させる。ファイルを扱えなかったら false（覚えなしで body を呼ぶのは呼ぶ側）
    static func update(deadline: Date, _ body: (inout [String: HermesTimes]) -> Void) -> Bool {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let fd = open(url.path, O_RDWR | O_CREAT, 0o600)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var locked = false
        while !locked && Date() < deadline {
            if flock(fd, LOCK_EX | LOCK_NB) == 0 { locked = true } else { usleep(10_000) }
        }
        guard locked else { return false }
        defer { flock(fd, LOCK_UN) }
        let raw = try? FileHandle(fileDescriptor: fd, closeOnDealloc: false).readToEnd()
        let r = HermesHookLogic.decodeTable(raw)
        if r.broken, let raw {                      // 読めなかった生データは退避してから作り直す
            try? raw.write(to: url.appendingPathExtension("broken"))
        }
        var table = r.table
        body(&table)
        HermesHookLogic.prune(&table, now: Date().timeIntervalSince1970)
        let data = HermesHookLogic.encodeTable(table)
        guard ftruncate(fd, 0) == 0 else { return false }
        return data.withUnsafeBytes { pwrite(fd, $0.baseAddress, data.count, 0) } == data.count
    }
}

extension CLI {
    /// 標準入力を最後まで読む。deadline までに終わらなければ nil。上限を超えた分は読み捨てる（書き手を EPIPE にしない）
    static func readStdin(deadline: Date, limit: Int) -> Data? {
        var data = Data(), over = false
        var buf = [UInt8](repeating: 0, count: 65_536)
        while true {
            let remain = deadline.timeIntervalSinceNow
            if remain <= 0 { return nil }
            var p = pollfd(fd: 0, events: Int16(POLLIN), revents: 0)
            let r = poll(&p, 1, Int32(max(1, min(remain, 0.2) * 1000)))
            if r < 0 { if errno == EINTR { continue }; return nil }
            if r == 0 { continue }
            let n = read(0, &buf, buf.count)
            if n < 0 { if errno == EINTR || errno == EAGAIN { continue }; return nil }
            if n == 0 { break }
            if !over { data.append(contentsOf: buf[0..<n]); if data.count > limit { over = true; data = Data() } }
        }
        return over ? nil : data
    }

    /// `--hermes-hook`：Hermes のフック用。何があっても何も出さず 0 で、1 秒以内に終わる
    static func hermesHookCommand() -> Int32 {
        let start = Date()
        // 何かが引っかかっても 0.9 秒で必ず 0 で終わる（Hermes を待たせない）
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.9) { exit(0) }
        guard let data = readStdin(deadline: start.addingTimeInterval(0.6), limit: 8 * 1024 * 1024),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              HermesHookLogic.parse(obj) != nil else { return 0 }
        let now = Date().timeIntervalSince1970
        var action = HermesHookLogic.Action.none
        let stored = HermesSessionFile.update(deadline: start.addingTimeInterval(0.8)) { table in
            action = HermesHookLogic.decide(obj, table: &table, now: now)
        }
        if !stored {                                   // 覚えを扱えなかった：作業中は送り、終わりは黙って解除
            var empty: [String: HermesTimes] = [:]
            action = HermesHookLogic.decide(obj, table: &empty, now: now)
        }
        switch action {
        case .none: break
        case .work(let s): send("work", "", session: s)
        case .done(let s, let text): send("done", text, session: s)
        case .idle(let s): send("idle", "", session: s)
        }
        return 0
    }
}
