// bond レーン（案 11・13・28）の純粋部分の試験。tools/test_bond.sh が PURE 部分と一緒にビルドする
import Foundation
var ok = 0, ng = 0
func check(_ t: String, _ c: Bool) { if c { ok += 1; print("OK \(t)") } else { ng += 1; print("NG \(t)") } }
func json(_ s: String) -> [String: Any] { (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] ?? [:] }

// ===== 案 13 打った回数 =====
check("初回は 0（基準を覚えるだけ）", KeyCountLogic.delta(prev: nil, now: 5000) == 0)
check("差を返す", KeyCountLogic.delta(prev: 100, now: 160) == 60)
check("変わらない", KeyCountLogic.delta(prev: 100, now: 100) == 0)
check("負（ログアウトで 0 に戻った）は 0", KeyCountLogic.delta(prev: 5000, now: 20) == 0)
check("2 万ちょうどは数える", KeyCountLogic.delta(prev: 0, now: 20_000) == 20_000)
check("2 万を超えたら異常として捨てる", KeyCountLogic.delta(prev: 0, now: 20_001) == 0)
check("UInt32 の端でも落ちない", KeyCountLogic.delta(prev: UInt32.max - 10, now: 5) == 0)
check("150 回ちょうどは静かにしない", !KeyCountLogic.isBusy(recent: 150))
check("151 回で静かにする", KeyCountLogic.isBusy(recent: 151))
let amounts: [(Int, String)] = [(0, "0 回"), (7, "7 回"), (999, "999 回"), (3456, "3,456 回"), (9999, "9,999 回"),
    (10_000, "1 万回"), (12_345, "1.2 万回"), (19_999, "1.9 万回"), (100_000, "10 万回"), (123_456, "12.3 万回"), (-5, "0 回")]
for (n, s) in amounts { check("書式 \(n) → \(s)", KeyCountLogic.amount(n) == s) }

// 日ごとの合計（Stats）：古い JSON は keys 無しでも読める・日付が変われば新しい日・14 日まで
let old = #"[{"date":"2026-12-15","pomodoro":2,"task":1,"auto":0,"workSec":600}]"#.data(using: .utf8)
let oldDays = StatsText.decode(old)
check("keys の無い旧記録も読める", oldDays.count == 1 && oldDays[0].keys == 0 && oldDays[0].pomodoro == 2)
var days = oldDays
let i1 = StatsText.index(of: "2026-12-16", in: &days)
days[i1].keys += 100
let i2 = StatsText.index(of: "2026-12-16", in: &days)
check("同じ日は同じ添字（足し込める）", i1 == i2 && days[i2].keys == 100 && days.count == 2)
let i3 = StatsText.index(of: "2026-12-17", in: &days)
check("日付が変わると新しい日（前の日は動かない）", days.count == 3 && days[i3].keys == 0 && days[0].date == "2026-12-15" && days[1].keys == 100)
var many: [StatsDay] = []
for d in 1...20 { _ = StatsText.index(of: String(format: "2026-11-%02d", d), in: &many) }
check("直近 14 日だけ残る", many.count == 14 && many.first?.date == "2026-11-07" && many.last?.date == "2026-11-20")
let rt = StatsText.decode(try! JSONEncoder().encode(days))
check("keys が保存で保たれる", rt.contains { $0.date == "2026-12-16" && $0.keys == 100 })
let big = StatsDay(date: "2026-12-16", pomodoro: 1, task: 0, auto: 0, workSec: 3600, keys: 12_345)
check("まとめに「キーを打った回数」が入る", StatsText.summary(big, tail: "おつかれさまです。")?.contains("キーを打った回数 1.2 万回") == true)
check("メニューの 1 行に「キーを打った回数」が入る", StatsText.menuLine(big)?.hasSuffix("キーを打った回数 1.2 万回") == true)
let small = StatsDay(date: "2026-12-16", pomodoro: 0, task: 0, auto: 0, workSec: 0, keys: 3456)
check("キーの回数だけでメニューに出る（3,456 回）", StatsText.menuLine(small) == "今日：キーを打った回数 3,456 回")
check("キーの回数だけで少ない日はまとめを出さない", StatsText.summary(StatsDay(date: "x", keys: 499), tail: "t") == nil)
check("キーの回数だけでも 500 回以上ならまとめる", StatsText.summary(StatsDay(date: "x", keys: 500), tail: "t")?.contains("キーを打った回数 500 回") == true)
check("keys 0 は今までと同じ文", StatsText.summary(StatsDay(date: "x", pomodoro: 2), tail: "t") == "今日はポモドーロ 2 回でした。t")

// ===== 案 28 なかよし度 =====
let t0 = "2026-12-16"
let stageTable: [(Int, Int)] = [(0, 0), (29, 0), (30, 1), (99, 1), (100, 2), (299, 2), (300, 3), (999, 3), (1000, 4), (99_999, 4), (-3, 0)]
for (p, s) in stageTable { check("段階 \(p) 点 → \(s)", BondLogic.stage(p) == s) }
check("星（段階 1）", BondLogic.stars(1) == "★★☆☆☆")
check("星（段階 0・4・範囲外）", BondLogic.stars(0) == "★☆☆☆☆" && BondLogic.stars(4) == "★★★★★" && BondLogic.stars(9) == "★★★★★" && BondLogic.stars(-1) == "★☆☆☆☆")
var b = BondData(first: t0)
var gained = 0
for _ in 0..<25 { gained += BondLogic.award(&b, .stroke, today: t0).gained }
check("なでるは 1 日 20 点で止まる", gained == 20 && b.points == 20)
gained = 0
for _ in 0..<15 { gained += BondLogic.award(&b, .chat, today: t0).gained }
check("会話は +2・1 日 20 点で止まる", gained == 20 && b.points == 40)
check("ポモドーロは +3（上限なし）", (0..<5).reduce(0) { s, _ in s + BondLogic.award(&b, .pomodoro, today: t0).gained } == 15 && b.points == 55)
check("その日はじめては +1・2 回目は 0", BondLogic.award(&b, .daily, today: t0).gained == 1 && BondLogic.award(&b, .daily, today: t0).gained == 0)
let before = b.points
check("日が変わると上限が戻る", BondLogic.award(&b, .stroke, today: "2026-12-17").gained == 1 && b.stroke == 1)
check("ポイントは下がらない", b.points >= before)
var c = BondData(first: t0, points: 29)
let up = BondLogic.award(&c, .stroke, today: t0)
check("30 点をまたぐと段階が上がる", up.levelUp && BondLogic.stage(c.points) == 1)
let nup = BondLogic.award(&c, .stroke, today: t0)
check("同じ段階では上がらない", !nup.levelUp)
var c2 = BondData(first: t0, points: 98)
check("ポモドーロで 98 → 101 をまたぐ", BondLogic.award(&c2, .pomodoro, today: t0).levelUp && c2.points == 101)

// 日数
check("会った日が 1 日目", BondLogic.days(first: "2026-12-16", today: "2026-12-16") == 1)
check("翌日は 2 日目", BondLogic.days(first: "2026-12-16", today: "2026-12-17") == 2)
check("月をまたぐ（12/16 → 1/15 は 31 日目）", BondLogic.days(first: "2026-12-16", today: "2027-01-15") == 31)
check("365 日目は翌年の 12/15", BondLogic.days(first: "2026-12-16", today: "2027-12-15") == 365)
check("うるう年をまたぐ（2027-12-16 → 2028-12-16 は 367 日目）", BondLogic.days(first: "2027-12-16", today: "2028-12-16") == 367)
check("時計が戻っても 1 日目以上", BondLogic.days(first: "2027-01-01", today: "2026-12-01") == 1)
check("壊れた日付は 1 日目", BondLogic.days(first: "xx", today: t0) == 1)
for n in [7, 30, 100, 200, 365, 730, 1095, 1460] { check("記念日 \(n)", BondLogic.isMilestone(n)) }
for n in [0, 1, 6, 8, 99, 101, 364, 366, 400, 731, -7] { check("記念日ではない \(n)", !BondLogic.isMilestone(n)) }
var m = BondData(first: "2026-09-07")           // 2026-12-15 が 100 日目
check("100 日目に出る", BondLogic.due(m, today: "2026-12-15") == ["d100"])
check("99 日目・101 日目には出ない", BondLogic.due(m, today: "2026-12-14").isEmpty && BondLogic.due(m, today: "2026-12-16").isEmpty)
BondLogic.markSaid(&m, "d100")
check("言ったあとは出ない（その日のうちに 2 回目も）", BondLogic.due(m, today: "2026-12-15").isEmpty)
BondLogic.markSaid(&m, "d100")
check("言った印は重ならない", m.said == ["d100"])
// 誕生日
check("誕生日の検査", BondLogic.validBirthday("12-25") == "12-25" && BondLogic.validBirthday("02-29") == "02-29" && BondLogic.validBirthday("01-01") == "01-01")
check("誕生日が不正なら nil", BondLogic.validBirthday("02-30") == nil && BondLogic.validBirthday("13-01") == nil && BondLogic.validBirthday("1-5") == nil
    && BondLogic.validBirthday("") == nil && BondLogic.validBirthday("12/25") == nil && BondLogic.validBirthday("00-10") == nil && BondLogic.validBirthday("04-31") == nil)
var bd = BondData(first: "2026-01-01", birthday: "12-16")
check("誕生日に出る", BondLogic.due(bd, today: "2026-12-16") == ["b2026"])
check("誕生日でない日は出ない", BondLogic.due(bd, today: "2026-12-17").isEmpty)
BondLogic.markSaid(&bd, "b2026")
check("言ったあとは今年は出ない・来年は出る", BondLogic.due(bd, today: "2026-12-16").isEmpty && BondLogic.due(bd, today: "2027-12-16") == ["b2027"])
let leap = BondData(first: "2026-01-01", birthday: "02-29")
check("2/29 生まれはうるう年に 2/29、ほかの年は 2/28", BondLogic.due(leap, today: "2028-02-29") == ["b2028"] && BondLogic.due(leap, today: "2027-02-28") == ["b2027"] && BondLogic.due(leap, today: "2027-03-01").isEmpty && BondLogic.due(leap, today: "2028-02-28").isEmpty)
check("記念日と誕生日が同じ日なら両方", BondLogic.due(BondData(first: "2026-09-07", birthday: "12-15"), today: "2026-12-15") == ["d100", "b2026"])
// 保存と壊れた JSON
let fresh = BondLogic.decode(nil, today: t0)
check("データが無ければ今日が最初の日", fresh.data.first == t0 && fresh.data.points == 0 && !fresh.broken)
var full = BondData(first: "2026-10-01", points: 123, said: ["d7", "d30", "b2025"], birthday: "05-05", checkin: "2026-12-15", day: "2026-12-15", stroke: 4, chat: 6)
let back = BondLogic.decode(BondLogic.encode(full), today: t0)
check("保存して読み直すと同じ", back.data == full && !back.broken)
let junk = BondLogic.decode(Data("これはJSONではない".utf8), today: t0)
check("壊れたデータは初期値で始め、broken を立てる", junk.broken && junk.data.first == t0 && junk.data.points == 0)
let arr = BondLogic.decode(Data("[1,2,3]".utf8), today: t0)
check("配列でも落ちずに broken", arr.broken && arr.data.points == 0)
let part = BondLogic.decode(Data(#"{"first":"2026-01-01","points":"abc","said":[1,"d7",null,"zzz","b2026"],"birthday":"99-99","stroke":-5,"chat":"x"}"#.utf8), today: t0)
check("1 項目が壊れても他は残る（最初の日・言った記念日）", part.data.first == "2026-01-01" && part.data.said == ["d7", "b2026"] && !part.broken)
check("壊れた項目は初期値（点 0・誕生日なし・回数 0）", part.data.points == 0 && part.data.birthday == nil && part.data.stroke == 0 && part.data.chat == 0)
let neg = BondLogic.decode(Data(#"{"first":"2026-13-45","points":-10}"#.utf8), today: t0)
check("負の点は 0・ありえない日付は今日", neg.data.points == 0 && neg.data.first == t0)
let hugeSaid = BondLogic.decode(Data(("{\"said\":[" + (0..<500).map { "\"d\($0)\"" }.joined(separator: ",") + "]}").utf8), today: t0)
check("読むときに切り詰めない（言った印 500 件がそのまま）", hugeSaid.data.said.count == 500)
check("メニューの 1 行", BondLogic.menuLine(BondData(first: "2026-11-24", points: 40), today: "2026-12-16") == "なかよし ★★☆☆☆・いっしょに 23 日目")
check("台詞の既定は段階 1〜4 に各 2〜3 個", (1...4).allSatisfy { (2...3).contains(BondLogic.defaultLines(stage: $0).count) } && BondLogic.defaultLines(stage: 0).isEmpty)
check("台詞は 60 文字以内で改行なし", (1...4).flatMap { BondLogic.defaultLines(stage: $0) }.allSatisfy { $0.count <= 60 && !$0.contains("\n") })
// X1・X2：既存の lines.json と同じく呼びかけ・自分の呼び方を使わない／音を聞くとは言わない（打った回数しか数えない・マイクは使わない）
let bondAll = (1...4).flatMap { BondLogic.defaultLines(stage: $0) }
check("X2 台詞に呼びかけ・自分の呼び方（あなた・きみ・わたし・ぼく）を使わない", !bondAll.contains { l in ["あなた", "きみ", "わたし", "ぼく", "私", "僕", "君"].contains { l.contains($0) } })
check("X1 台詞に「音」「聞」を使わない（音は聞かない）", !bondAll.contains { $0.contains("音") || $0.contains("聞") })
check("記念日の台詞（100 日目）", BondLogic.anniversaryText(days: 100, template: "いっしょに {n} 日目です。いつもありがとうございます。") == "いっしょに 100 日目です。いつもありがとうございます。")
check("記念日の台詞（365 日目は 1 年と添える）", BondLogic.anniversaryText(days: 365, template: "いっしょに {n} 日目です。").contains("1 年"))
check("確率は段階が上がるほど増えるが 0.5 未満", (1...4).map { BondLogic.murmurChance(stage: $0) } == (1...4).map { BondLogic.murmurChance(stage: $0) }.sorted() && BondLogic.murmurChance(stage: 0) == 0 && BondLogic.murmurChance(stage: 4) < 0.5)

// ===== 案 11 Hermes のフック =====
let tool = json(#"{"hook_event_name":"post_tool_call","tool_name":"terminal","tool_input":{"command":"ls"},"session_id":"sess_abc123","cwd":"/tmp","profile":"default","extra":{"task_id":"t1","tool_call_id":"c1","duration_ms":12}}"#)
let endOK = json(#"{"hook_event_name":"on_session_end","tool_name":null,"tool_input":null,"session_id":"sess_abc123","cwd":"/tmp","profile":"default","extra":{"completed":true,"failed":false,"interrupted":false,"turn_exit_reason":"text_response","model":"m","platform":"cli"}}"#)
var tb: [String: HermesTimes] = [:]
let w1 = HermesHookLogic.decide(tool, table: &tb, now: 1000)
check("post_tool_call → 作業中（名前は hermes:プロファイル:ID）", w1 == .work(session: "hermes:default:sess_abc123"))
check("最初の作業中の時刻を覚える", tb["hermes:default:sess_abc123"] == HermesTimes(first: 1000, last: 1000))
_ = HermesHookLogic.decide(tool, table: &tb, now: 1020)
check("2 回目は最後だけ更新・最初は動かない", tb["hermes:default:sess_abc123"] == HermesTimes(first: 1000, last: 1020))
var tb29 = tb
check("29 秒の作業は完了にしない（解除）", HermesHookLogic.decide(endOK, table: &tb29, now: 1029) == .idle(session: "hermes:default:sess_abc123"))
check("終わったら覚えを消す", tb29.isEmpty)
var tb30 = tb
let d30 = HermesHookLogic.decide(endOK, table: &tb30, now: 1030)
check("30 秒ちょうどは完了", d30 == .done(session: "hermes:default:sess_abc123", text: "Hermes の作業が終わりました。おつかれさまです。") && tb30.isEmpty)
var tb300 = tb
check("5 分の作業は完了", { if case .done = HermesHookLogic.decide(endOK, table: &tb300, now: 1300) { return true }; return false }())
var empty: [String: HermesTimes] = [:]
check("作業中を見ていなければ解除", HermesHookLogic.decide(endOK, table: &empty, now: 5000) == .idle(session: "hermes:default:sess_abc123"))
for (label, extra) in [("失敗", #"{"completed":false,"failed":true,"interrupted":false}"#), ("中断", #"{"completed":false,"failed":false,"interrupted":true}"#),
                       ("失敗と完了が両方", #"{"completed":true,"failed":true,"interrupted":false}"#), ("完了していない", #"{"completed":false}"#),
                       ("印が無い", #"{}"#), ("extra が文字列", #""oops""#)] {
    var t = tb
    let e = json(#"{"hook_event_name":"on_session_end","session_id":"sess_abc123","profile":"default","extra":"#  + extra + "}")
    check("on_session_end \(label) は失敗にせず解除", HermesHookLogic.decide(e, table: &t, now: 2000) == .idle(session: "hermes:default:sess_abc123") && t.isEmpty)
}
var tbNamed = HermesTimes(first: 0, last: 0)
var tn: [String: HermesTimes] = ["hermes:henrietta:s1": tbNamed]
let endNamed = json(#"{"hook_event_name":"on_session_end","session_id":"s1","profile":"henrietta","extra":{"completed":true}}"#)
check("default 以外のプロファイルは文に添える", HermesHookLogic.decide(endNamed, table: &tn, now: 100) == .done(session: "hermes:henrietta:s1", text: "Hermes（henrietta）の作業が終わりました。おつかれさまです。"))
tbNamed.last = 1
for name in ["pre_tool_call", "pre_llm_call", "post_llm_call", "on_session_start", "subagent_stop", "on_tool_start", "", "Post_Tool_Call"] {
    var t: [String: HermesTimes] = [:]
    let e = json(#"{"hook_event_name":""# + name + #"","session_id":"s","profile":"default"}"#)
    check("対象外の場面 '\(name)' は何もしない", HermesHookLogic.decide(e, table: &t, now: 1) == .none && t.isEmpty)
}
var tx: [String: HermesTimes] = [:]
check("hook_event_name が無い・文字列でない", HermesHookLogic.decide(json("{}"), table: &tx, now: 1) == .none
    && HermesHookLogic.decide(json(#"{"hook_event_name":123}"#), table: &tx, now: 1) == .none
    && HermesHookLogic.decide(json(#"{"hook_event_name":["post_tool_call"]}"#), table: &tx, now: 1) == .none)
// 名前の整え方
check("安全な文字だけ", HermesHookLogic.safe("sess/../x y\n\u{202E}あ", limit: 60) == "sess_.._x_y___")
check("空は _", HermesHookLogic.safe("", limit: 10) == "_")
check("名前は 100 文字以内", HermesHookLogic.sessionName(profile: String(repeating: "p", count: 500), sessionID: String(repeating: "s", count: 500)).count <= 100)
check("プロファイル無しは default・ID 無しは unknown", HermesHookLogic.sessionName(profile: nil, sessionID: nil) == "hermes:default:unknown" && HermesHookLogic.sessionName(profile: "", sessionID: "") == "hermes:default:unknown")
let weird = HermesHookLogic.decide(json(#"{"hook_event_name":"post_tool_call","session_id":"../../etc\nx","profile":"a b"}"#), table: &tx, now: 1)
let fpP = HermesHookLogic.fingerprint("a b"), fpS = HermesHookLogic.fingerprint("../../etc\nx")
check("変な ID でも作業中の合図になる（変えた名前には元の指紋が付く）", weird == .work(session: "hermes:a_b-\(fpP):.._.._etc_x-\(fpS)"))
check("指紋は FNV-1a（既知の値）", HermesHookLogic.fingerprint("a") == "e40c292c" && HermesHookLogic.fingerprint("foobar") == "bf9cf968" && HermesHookLogic.fingerprint("") == "811c9dc5")
let nA = HermesHookLogic.sessionName(profile: "default", sessionID: "a b"), nB = HermesHookLogic.sessionName(profile: "default", sessionID: "a/b")
let nC = HermesHookLogic.sessionName(profile: "default", sessionID: "a_b")
check("a b・a/b・a_b は別のセッション名（整形で同じにならない）", Set([nA, nB, nC]).count == 3 && nC == "hermes:default:a_b")
let long1 = String(repeating: "x", count: 100) + "1", long2 = String(repeating: "x", count: 100) + "2"
let nL1 = HermesHookLogic.sessionName(profile: "default", sessionID: long1), nL2 = HermesHookLogic.sessionName(profile: "default", sessionID: long2)
check("長くて切れる ID も先頭が同じだけでは混ざらない・100 文字以内", nL1 != nL2 && nL1.count <= 100 && nL2.count <= 100)
check("きれいな ID・ちょうど 60 文字の ID はそのまま", HermesHookLogic.sessionName(profile: "p", sessionID: String(repeating: "s", count: 60)) == "hermes:p:" + String(repeating: "s", count: 60))
check("2 つのプロファイルは別のセッション", { var t: [String: HermesTimes] = [:]
    _ = HermesHookLogic.decide(json(#"{"hook_event_name":"post_tool_call","session_id":"s","profile":"a"}"#), table: &t, now: 1)
    _ = HermesHookLogic.decide(json(#"{"hook_event_name":"post_tool_call","session_id":"s","profile":"b"}"#), table: &t, now: 1)
    return t.count == 2 }())
// 古い覚え・間があいたら別の作業
var gap: [String: HermesTimes] = ["hermes:default:sess_abc123": HermesTimes(first: 1000, last: 1100)]
_ = HermesHookLogic.decide(tool, table: &gap, now: 1100 + 30 * 60 + 1)
check("30 分以上あいたら最初の時刻を取り直す", gap["hermes:default:sess_abc123"]?.first == 1100 + 30 * 60 + 1)
var gap2: [String: HermesTimes] = ["hermes:default:sess_abc123": HermesTimes(first: 1000, last: 1100)]
_ = HermesHookLogic.decide(tool, table: &gap2, now: 1100 + 30 * 60)
check("ちょうど 30 分は同じ作業", gap2["hermes:default:sess_abc123"]?.first == 1000)
var old1: [String: HermesTimes] = ["a": HermesTimes(first: 0, last: 0), "b": HermesTimes(first: 90_000, last: 90_000)]
HermesHookLogic.prune(&old1, now: 90_010)
check("1 日たったものは消える", old1.keys.sorted() == ["b"])
var fut: [String: HermesTimes] = ["future": HermesTimes(first: 5000, last: 5000 + 61), "near": HermesTimes(first: 5000, last: 5000 + 60), "now": HermesTimes(first: 4000, last: 4000)]
HermesHookLogic.prune(&fut, now: 5000)
check("未来の時刻の覚えは消える（1 分までの誤差は残す）", fut.keys.sorted() == ["near", "now"])
// 30 分以上とだえた覚えで返事が終わっても、長い作業とは数えない
var stale: [String: HermesTimes] = ["hermes:default:sess_abc123": HermesTimes(first: 1000, last: 1100)]
check("30 分以上とだえた覚えは完了にしない（解除）", HermesHookLogic.decide(endOK, table: &stale, now: 1100 + 30 * 60 + 1) == .idle(session: "hermes:default:sess_abc123") && stale.isEmpty)
var notStale: [String: HermesTimes] = ["hermes:default:sess_abc123": HermesTimes(first: 1000, last: 1100)]
check("ちょうど 30 分なら完了", { if case .done = HermesHookLogic.decide(endOK, table: &notStale, now: 1100 + 30 * 60) { return true }; return false }())
var capped: [String: HermesTimes] = [:]
for k in 0..<300 { capped["s\(k)"] = HermesTimes(first: Double(k), last: Double(k)) }
HermesHookLogic.prune(&capped, now: 400)
check("覚えは 200 件まで（新しい方を残す）", capped.count == 200 && capped["s299"] != nil && capped["s100"] != nil && capped["s99"] == nil)
let tt = HermesHookLogic.decodeTable(HermesHookLogic.encodeTable(["x": HermesTimes(first: 1, last: 2)]))
check("覚えの保存と読み直し", tt.table == ["x": HermesTimes(first: 1, last: 2)] && !tt.broken)
check("覚えが無い・空は空", HermesHookLogic.decodeTable(nil).table.isEmpty && !HermesHookLogic.decodeTable(nil).broken && HermesHookLogic.decodeTable(Data()).table.isEmpty)
let brk = HermesHookLogic.decodeTable(Data("{{{".utf8))
check("壊れた覚えは空で broken", brk.table.isEmpty && brk.broken)
let mixed = HermesHookLogic.decodeTable(Data(#"{"v":1,"sessions":{"good":{"first":1,"last":2},"bad":{"first":"x"},"bad2":5}}"#.utf8))
check("1 件が壊れても他は残る", mixed.table.keys.sorted() == ["good"] && !mixed.broken)

print("ok=\(ok) ng=\(ng)"); exit(ng == 0 ? 0 : 1)
