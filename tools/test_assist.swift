// assist 担当の純粋部分のテスト。 bash tools/test_assist.sh
import Foundation
var ok = 0, ng = 0
func check(_ t: String, _ c: Bool, _ d: String = "") { if c { ok += 1; print("OK \(t)") } else { ng += 1; print("NG \(t) \(d)") } }

// ---- 案 14 休憩の声かけ ----
check("14 間隔 既定 60", BreakLogic.interval(nil) == 60)
check("14 間隔 範囲外は収める", BreakLogic.interval(5) == 30 && BreakLogic.interval(-1) == 30 && BreakLogic.interval(999) == 120)
check("14 間隔 15 分刻み", BreakLogic.interval(45) == 45 && BreakLogic.interval(37) == 30 && BreakLogic.interval(38) == 45 && BreakLogic.interval(100) == 105 && BreakLogic.interval(120) == 120)
do {
    // 60 分ごと・目の休憩なし：59 分は何もなし、60 分で 1 回、61 分では出さない
    var s = BreakLogic.State()
    var r = BreakLogic.decide(elapsedMin: 59, state: s, interval: 60, eye: false); s = r.state
    check("14 59 分は無し", r.action == .none)
    r = BreakLogic.decide(elapsedMin: 60, state: s, interval: 60, eye: false); s = r.state
    check("14 60 分で休憩", r.action == .rest)
    r = BreakLogic.decide(elapsedMin: 61, state: s, interval: 60, eye: false); s = r.state
    check("14 61 分は出さない", r.action == .none)
    r = BreakLogic.decide(elapsedMin: 120, state: s, interval: 60, eye: false)
    check("14 120 分でもう 1 回", r.action == .rest)
}
do {
    // 30 分
    var s = BreakLogic.State(); var n = 0
    for m in 1...120 { let r = BreakLogic.decide(elapsedMin: m, state: s, interval: 30, eye: false); s = r.state; if r.action == .rest { n += 1 } }
    check("14 30 分ごとなら 120 分で 4 回", n == 4, "\(n)")
    s = BreakLogic.State(); n = 0
    for m in 1...240 { let r = BreakLogic.decide(elapsedMin: m, state: s, interval: 120, eye: false); s = r.state; if r.action == .rest { n += 1 } }
    check("14 120 分ごとなら 240 分で 2 回", n == 2, "\(n)")
}
do {
    // 目の休憩：20 分ごと。休憩と同じ回（60 分）は休憩だけ
    var s = BreakLogic.State(); var rest: [Int] = [], eye: [Int] = []
    for m in 1...120 { let r = BreakLogic.decide(elapsedMin: m, state: s, interval: 60, eye: true); s = r.state
        if r.action == .rest { rest.append(m) }; if r.action == .eye { eye.append(m) } }
    check("14 目の休憩は 20・40・80・100 分（60・120 は休憩だけ）", eye == [20, 40, 80, 100] && rest == [60, 120], "\(eye) \(rest)")
    // 45 分ごと：90 分は休憩と目（80 分の次の 100 でなく、90 の回で目は出さない）
    s = BreakLogic.State(); rest = []; eye = []
    for m in 1...100 { let r = BreakLogic.decide(elapsedMin: m, state: s, interval: 45, eye: true); s = r.state
        if r.action == .rest { rest.append(m) }; if r.action == .eye { eye.append(m) } }
    check("14 45 分ごと：休憩 45・90、目 20・40・60・80・100", rest == [45, 90] && eye == [20, 40, 60, 80, 100], "\(eye) \(rest)")
    // 同じ分に両方の回：休憩だけ出し、目の回は消費する（次の分で目を出さない）
    s = BreakLogic.State()
    var r = BreakLogic.decide(elapsedMin: 60, state: s, interval: 60, eye: true); s = r.state
    check("14 60 分は休憩だけ", r.action == .rest)
    r = BreakLogic.decide(elapsedMin: 61, state: s, interval: 60, eye: true)
    check("14 直後に目の休憩を出さない", r.action == .none)
    // 目の休憩がオフの間も回は進む：途中でオンにしてもまとめて出さない
    s = BreakLogic.State()
    r = BreakLogic.decide(elapsedMin: 50, state: s, interval: 60, eye: false); s = r.state
    check("14 オフのとき目は出ない", r.action == .none)
    r = BreakLogic.decide(elapsedMin: 51, state: s, interval: 60, eye: true)
    check("14 オンにした直後に溜まった分を出さない", r.action == .none)
    // 間隔を途中で変えても、すぐには言わない
    s = BreakLogic.State()
    r = BreakLogic.decide(elapsedMin: 60, state: s, interval: 60, eye: false); s = r.state
    r = BreakLogic.decide(elapsedMin: 70, state: s, interval: 30, eye: false)
    check("14 60→30 に変えても直後は言わない", r.action == .none)
    r = BreakLogic.decide(elapsedMin: 90, state: s, interval: 30, eye: false)
    check("14 60→30 に変えると 90 分で言う", r.action == .rest)
    // 作業が途切れて数え直す（State() に戻す）と、最初から数える
    r = BreakLogic.decide(elapsedMin: 10, state: BreakLogic.State(), interval: 60, eye: false)
    check("14 数え直し", r.action == .none)
}
do {
    // 今日はもう言わない：日付が変わると戻る
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
    let d1 = cal.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 23, minute: 59, second: 30))!
    let d2 = cal.date(from: DateComponents(year: 2026, month: 12, day: 17, hour: 0, minute: 0, second: 1))!
    let d3 = cal.date(from: DateComponents(year: 2026, month: 12, day: 16, hour: 0, minute: 0, second: 0))!
    let key = BreakLogic.dayKey(d1, cal: cal)
    check("14 日付キー", key == "2026-12-16", key)
    check("14 言わない：同じ日は有効", BreakLogic.muted(stored: key, now: d1, cal: cal) && BreakLogic.muted(stored: key, now: d3, cal: cal))
    check("14 言わない：0 時を過ぎると戻る", !BreakLogic.muted(stored: key, now: d2, cal: cal))
    check("14 言わない：空・nil は戻る", !BreakLogic.muted(stored: "", now: d1, cal: cal) && !BreakLogic.muted(stored: nil, now: d1, cal: cal))
    check("14 切り替え：言わない→戻す", BreakLogic.toggled(stored: nil, now: d1, cal: cal) == key && BreakLogic.toggled(stored: key, now: d1, cal: cal) == "")
    check("14 切り替え：昨日の印は今日の分として言わない扱いにする", BreakLogic.toggled(stored: "2026-12-15", now: d1, cal: cal) == key)
}
check("14 捨てる条件", BreakLogic.shouldSpeak(mutedToday: false, quiet: false, concealed: false)
      && !BreakLogic.shouldSpeak(mutedToday: true, quiet: false, concealed: false)
      && !BreakLogic.shouldSpeak(mutedToday: false, quiet: true, concealed: false)
      && !BreakLogic.shouldSpeak(mutedToday: false, quiet: false, concealed: true))


// ---- 案 18 呼ぶと来る ----
do {
    // 範囲 100...900、キャラの幅 120
    check("18 マウスの真下：中心がマウスに来る", SummonLogic.targetX(mouseX: 500, petWidth: 120, minX: 100, maxX: 900) == 440)
    check("18 左の端は越えない", SummonLogic.targetX(mouseX: 110, petWidth: 120, minX: 100, maxX: 900) == 100)
    check("18 右の端は越えない", SummonLogic.targetX(mouseX: 2000, petWidth: 120, minX: 100, maxX: 900) == 900)
    check("18 範囲が狭すぎても落ちない", SummonLogic.targetX(mouseX: 500, petWidth: 120, minX: 100, maxX: 50) == 100)
    check("18 遠いなら歩く", SummonLogic.plan(petX: 100, mouseX: 500, petWidth: 120, minX: 100, maxX: 900) == .walk(to: 440))
    check("18 左へも歩く", SummonLogic.plan(petX: 800, mouseX: 300, petWidth: 120, minX: 100, maxX: 900) == .walk(to: 240))
    check("18 すぐそばなら着いた扱い", SummonLogic.plan(petX: 430, mouseX: 500, petWidth: 120, minX: 100, maxX: 900) == .arrived)
    check("18 ちょうど 30 は着いた扱い・31 は歩く", SummonLogic.plan(petX: 410, mouseX: 500, petWidth: 120, minX: 100, maxX: 900) == .arrived
          && SummonLogic.plan(petX: 409, mouseX: 500, petWidth: 120, minX: 100, maxX: 900) == .walk(to: 440))
    check("18 端のマウスでも端に寄るだけ", SummonLogic.plan(petX: 600, mouseX: 5, petWidth: 120, minX: 100, maxX: 900) == .walk(to: 100))
    check("18 ショートカットの数", SummonLogic.requiredChords == 3 && SummonLogic.totalChords == 4)
}


// ---- 案 17 よく使うもの ----
func ljson(_ items: [[String: Any]]) -> Data { try! JSONSerialization.data(withJSONObject: items) }
do {
    let good: [[String: Any]] = [
        ["name": "計算機", "kind": "app", "target": "/System/Applications/Calculator.app"],
        ["name": "ダウンロード", "kind": "folder", "target": "~/Downloads"],
        ["name": "Apple", "kind": "url", "target": "https://www.apple.com/jp/"],
        ["name": "日付", "kind": "script", "target": "date +%Y-%m-%d | pbcopy"]]
    var l = LauncherLogic.load(ljson(good))
    check("17 正しい 4 件を読む", l.entries.count == 4 && l.invalid == 0 && l.overflow == 0 && !l.unreadable, "\(l)")
    check("17 ファイルが無ければ空", LauncherLogic.load(nil) == LauncherLogic.Loaded(entries: [], invalid: 0, overflow: 0, unreadable: false))
    check("17 配列でなければ読めない扱い", LauncherLogic.load(Data("{\"a\":1}".utf8)).unreadable && LauncherLogic.load(Data("{ broken".utf8)).unreadable)
    // 危ない URL
    for bad in ["javascript:alert(1)", "file:///etc/passwd", "myapp://open", "ftp://example.com/a", "data:text/html,hi", "https:///nohost",
                "https://user:pw@example.com/", "https://exa mple.com/", "https://example.com/\n", "//example.com", "example.com", ""] {
        let r = LauncherLogic.load(ljson([["name": "x", "kind": "url", "target": bad]]))
        check("17 危ない URL を断る: \(bad.replacingOccurrences(of: "\n", with: "\\n"))", r.entries.isEmpty && r.invalid == 1, "\(r)")
    }
    for okurl in ["http://localhost:8080/", "HTTPS://Example.com/a?b=c", "https://www.apple.com/jp/"] {
        check("17 http/https は通る: \(okurl)", LauncherLogic.load(ljson([["name": "x", "kind": "url", "target": okurl]])).entries.count == 1)
    }
    // 名前
    check("17 空の名前は飛ばす", LauncherLogic.load(ljson([["name": "", "kind": "folder", "target": "/tmp"]])).invalid == 1
          && LauncherLogic.load(ljson([["name": "  \n ", "kind": "folder", "target": "/tmp"]])).invalid == 1)
    check("17 長すぎる名前は飛ばす（切って黙って通さない）", LauncherLogic.load(ljson([["name": String(repeating: "あ", count: 31), "kind": "folder", "target": "/tmp"]])).invalid == 1
          && LauncherLogic.load(ljson([["name": String(repeating: "あ", count: 30), "kind": "folder", "target": "/tmp"]])).entries.count == 1)
    check("17 名前の制御文字は除く", LauncherLogic.load(ljson([["name": "メ\u{202E}モ\n", "kind": "folder", "target": "/tmp"]])).entries.first?.name == "メモ")
    // 種類・型
    check("17 知らない種類は飛ばす", LauncherLogic.load(ljson([["name": "x", "kind": "exec", "target": "/bin/ls"]])).invalid == 1)
    check("17 型が違う・欠けている件は飛ばす", LauncherLogic.load(Data("[{\"name\":1,\"kind\":\"app\",\"target\":\"/a.app\"},{\"name\":\"x\"},5,null,\"s\"]".utf8)).invalid == 5)
    check("17 app は .app だけ", LauncherLogic.load(ljson([["name": "a", "kind": "app", "target": "/tmp/run.command"]])).invalid == 1
          && LauncherLogic.load(ljson([["name": "a", "kind": "app", "target": "~/Applications/X.app"]])).entries.count == 1)
    check("17 相対パスは飛ばす", LauncherLogic.load(ljson([["name": "a", "kind": "folder", "target": "Downloads"]])).invalid == 1)
    check("17 パスの制御文字は飛ばす", LauncherLogic.load(ljson([["name": "a", "kind": "folder", "target": "/tmp/a\u{0}b"]])).invalid == 1)
    check("17 script は改行を許すが NUL は飛ばす", LauncherLogic.load(ljson([["name": "a", "kind": "script", "target": "echo a\necho b"]])).entries.count == 1
          && LauncherLogic.load(ljson([["name": "a", "kind": "script", "target": "echo \u{0}"]])).invalid == 1)
    check("17 空の target は飛ばす", LauncherLogic.load(ljson([["name": "a", "kind": "script", "target": "  "]])).invalid == 1)
    // 壊れた件は飛ばして数える。ほかの件は残る
    let mixed = good + [["name": "", "kind": "app", "target": "/a.app"], ["name": "b", "kind": "url", "target": "javascript:1"]]
    l = LauncherLogic.load(ljson(mixed))
    check("17 壊れた 2 件を飛ばして数える", l.entries.count == 4 && l.invalid == 2, "\(l.entries.count) \(l.invalid)")
    // 30 件まで。31 件目は読み込まず「超えた」と数える（ファイルは書き換えない）
    let many = (1...31).map { ["name": "f\($0)", "kind": "folder", "target": "/tmp/f\($0)"] as [String: Any] }
    l = LauncherLogic.load(ljson(many))
    check("17 30 件まで・31 件目は超過として数える", l.entries.count == 30 && l.overflow == 1 && l.invalid == 0 && l.entries.last?.name == "f30", "\(l.entries.count) \(l.overflow)")
    l = LauncherLogic.load(ljson(Array(many.prefix(30))))
    check("17 ちょうど 30 件は超過なし", l.entries.count == 30 && l.overflow == 0)
    // 注意書き
    check("17 注意書き", LauncherLogic.notices(LauncherLogic.Loaded(entries: [], invalid: 2, overflow: 3, unreadable: false)).count == 2
          && LauncherLogic.notices(LauncherLogic.Loaded(entries: [], invalid: 0, overflow: 0, unreadable: true)).count == 1
          && LauncherLogic.notices(LauncherLogic.Loaded(entries: [], invalid: 0, overflow: 0, unreadable: false)).isEmpty)
    // ハッシュと確認
    let h1 = LauncherLogic.sha256Hex(Data("abc".utf8))
    check("17 SHA-256 abc", h1 == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", h1)
    check("17 確認：未確認・中身が変わった→要確認", LauncherLogic.needsApproval(hash: h1, approved: nil) && LauncherLogic.needsApproval(hash: h1, approved: "") && LauncherLogic.needsApproval(hash: h1, approved: LauncherLogic.sha256Hex(Data("abd".utf8))))
    check("17 確認：同じ中身なら不要", !LauncherLogic.needsApproval(hash: h1, approved: h1))
    let ap = LauncherLogic.approvalText(picked: LauncherEntry(name: "日付", kind: "script", target: "date"), all: [LauncherEntry(name: "日付", kind: "script", target: "date"), LauncherEntry(name: "別", kind: "script", target: "ls")])
    check("17 確認文に名前とコマンドが出る", ap.contains("日付") && ap.contains("date") && ap.contains("別") && ap.contains("ls"))
    check("17 見本は読める（4 件・うち script は 1 件）", { let r = LauncherLogic.load(Data(LauncherLogic.sampleJSON.utf8)); return r.invalid == 0 && r.entries.count >= 3 && r.entries.filter { $0.kind == "script" }.count == 1 }())
    check("17 ~ の展開", LauncherLogic.expand("~/Downloads", home: "/Users/x") == "/Users/x/Downloads" && LauncherLogic.expand("~", home: "/Users/x") == "/Users/x" && LauncherLogic.expand("/a/b", home: "/Users/x") == "/a/b")
}


// ---- 案 15 吹き出しにボタン ----
do {
    let m: BubbleNotice = .memo(id: "abc"), c: BubbleNotice = .calendar(title: "打ち合わせ")
    check("15 メモの知らせ：「5 分後」「済んだ」", BubbleActionLogic.buttons(for: m) == [.snooze5, .done])
    check("15 予定の知らせ：「5 分後にもう一度」だけ", BubbleActionLogic.buttons(for: c) == [.again5])
    check("15 ボタンの文字", BubbleActionLogic.title(.snooze5) == "5 分後" && BubbleActionLogic.title(.done) == "済んだ" && BubbleActionLogic.title(.again5) == "5 分後にもう一度")
    check("15 5 分後はメニューの「5 分」と同じ秒数", BubbleActionLogic.snoozeSeconds == MemoLogic.presets[0].seconds && MemoLogic.presets[0].title == "5 分後")
    check("15 メモ 5 分後 → 再通知", BubbleActionLogic.effect(button: .snooze5, notice: m) == .postponeMemo(id: "abc", seconds: 300))
    check("15 メモ 済んだ → 完了", BubbleActionLogic.effect(button: .done, notice: m) == .completeMemo(id: "abc"))
    check("15 予定 もう一度 → 新しいメモ", BubbleActionLogic.effect(button: .again5, notice: c) == .newMemo(text: "予定「打ち合わせ」", after: 300))
    check("15 知らせと合わないボタンは何もしない", BubbleActionLogic.effect(button: .done, notice: c) == nil && BubbleActionLogic.effect(button: .again5, notice: m) == nil && BubbleActionLogic.effect(button: .snooze5, notice: c) == nil)
    check("15 ボタンを出す条件：邪魔しない・隠れている・出ていないときは出さない",
          BubbleActionLogic.canShow(concealed: false, quiet: false, bubbleShowing: true)
          && !BubbleActionLogic.canShow(concealed: true, quiet: false, bubbleShowing: true)
          && !BubbleActionLogic.canShow(concealed: false, quiet: true, bubbleShowing: true)
          && !BubbleActionLogic.canShow(concealed: false, quiet: false, bubbleShowing: false))
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let memo = BubbleActionLogic.followUp(title: "打ち合わせ", now: now, id: "n1")
    check("15 予定のメモ：5 分後・まだ知らせていない・文言", memo.due == now.addingTimeInterval(300) && memo.fired == nil && memo.id == "n1" && memo.text == "予定「打ち合わせ」")
    check("15 予定が空の題名でも作れる", BubbleActionLogic.followUp(title: "", now: now, id: "n2").text == "予定")
    check("15 長い題名は 80 文字以内（メモの上限）", BubbleActionLogic.followUp(title: String(repeating: "あ", count: 200), now: now, id: "n3").text.count <= MemoLogic.textLimit)
    // 上限：知らせ待ちが 100 件なら作らない
    check("15 上限 100 件で作らない", BubbleActionLogic.canCreateFollowUp(pendingCount: 99) && !BubbleActionLogic.canCreateFollowUp(pendingCount: 100))
    // 実際に Memo の処理へ通して確かめる（既存の純粋関数と同じ結果）
    let base = Memo(id: "abc", text: "提出", due: now.addingTimeInterval(-5), fired: now.addingTimeInterval(-5))
    var list = [base, Memo(id: "z", text: "別", due: now.addingTimeInterval(3600))]
    if case .postponeMemo(let id, let sec)? = BubbleActionLogic.effect(button: .snooze5, notice: m) {
        let p = MemoLogic.postponed(list.first { $0.id == id }!, by: sec, now: now)
        check("15 再通知：5 分後に直り、知らせ済みの印が消える", p.due == now.addingTimeInterval(300) && p.fired == nil)
        list = MemoLogic.replacing(list, with: p)
    }
    if case .completeMemo(let id)? = BubbleActionLogic.effect(button: .done, notice: m) {
        list = MemoLogic.completed(list, id: id)
        check("15 済んだ：その 1 件だけ消える", list.count == 1 && list[0].id == "z")
    }
}

// ---- 末尾：結果 ----
print("\(ok) 件 OK / \(ng) 件 NG")
exit(ng == 0 ? 0 : 1)
