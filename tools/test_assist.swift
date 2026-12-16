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

// ---- 末尾：結果 ----
print("\(ok) 件 OK / \(ng) 件 NG")
exit(ng == 0 ? 0 : 1)
