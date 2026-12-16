import Foundation
var ok = 0, ng = 0
func check(_ t: String, _ c: Bool) { if c { ok += 1; print("OK \(t)") } else { ng += 1; print("NG \(t)") } }
let now = Date(timeIntervalSince1970: 1_800_000_000)
// メモ
let archive = (0...100).map { Memo(id:String($0),text:"a",due:now.addingTimeInterval(Double($0)),fired:$0 < 100 ? now : nil) }
check("通知済み100件の後の未通知を保持",MemoLogic.decode(MemoLogic.encode(archive)).memos.last?.id == "100")
var m = Memo(id: "a", text: "x", due: now.addingTimeInterval(-10))
check("期限切れは nextDue", MemoLogic.nextDue([m], now: now)?.id == "a")
let f = MemoLogic.markFired(m, now: now)
check("通知済みは再度出ない", MemoLogic.nextDue([f], now: now) == nil)
let s = MemoLogic.postponed(f, by: 600, now: now)
check("再通知は今から+10分で未通知に戻る", s.due == now.addingTimeInterval(600) && s.fired == nil)
let fut = Memo(id: "b", text: "y", due: now.addingTimeInterval(3600))
check("先のメモは期限からずらす", MemoLogic.postponed(fut, by: 600, now: now).due == now.addingTimeInterval(4200))
check("日時変更で過去は直る", MemoLogic.rescheduled(f, to: now.addingTimeInterval(-99), now: now).due == now.addingTimeInterval(5))
check("完了で消える", MemoLogic.completed([m, fut], id: "a").map(\.id) == ["b"])
let rt = MemoLogic.decode(MemoLogic.encode([f, fut]))
check("fired が保存で保たれる", rt.memos.first { $0.id == "a" }?.fired != nil && !rt.broken)
let old = #"[{"id":"z","text":"旧","due":"2026-12-12T00:00:00Z"}]"#.data(using: .utf8)
check("旧データ互換", MemoLogic.decode(old).memos.count == 1 && !MemoLogic.decode(old).broken)
check("5分から1日まで", MemoLogic.presets.map { Int($0.seconds) } == [300,600,1800,3600,10800,86400])
// ポモドーロ
check("設定の範囲丸め", PomoPlan.from(workMinutes: 500, restMinutes: 0) == PomoPlan(work: 90*60, rest: 60))
check("未設定は 25/5", PomoPlan.from(workMinutes: nil, restMinutes: nil) == .standard)
check("env 互換", PomoPlan.from(env: "10") == PomoPlan(work: 10, rest: 2))
let st = PomoState(phase: .work, end: now.addingTimeInterval(300))
let p = st.pausing(at: now)
check("一時停止で残りが固定", p.remaining(at: now.addingTimeInterval(9999)) == 300)
check("停止中は進まない", !p.advanced(to: now.addingTimeInterval(9999), plan: .standard).changed)
let r = p.resuming(at: now.addingTimeInterval(1000))
check("再開で残りが続く", r.end == now.addingTimeInterval(1300) && r.paused == nil)
check("停止の二重呼びは同じ", p.pausing(at: now.addingTimeInterval(5)) == p)
check("停止タイトル", PomoText.pauseTitle(paused: true) == "ポモドーロを再開する")
// 履歴
var it: [InboxItem] = []
for i in 0..<60 { it = InboxLogic.appending(it, text: "t\(i)", now: now, nextID: i) }
check("上限 50", it.count == 50 && it[0].text == "t59")
check("空は記録しない", InboxLogic.appending(it, text: " \n ", now: now, nextID: 99).count == 50)
check("未読件数", InboxLogic.unread(it) == 50)
check("1件既読", InboxLogic.unread(InboxLogic.markRead(it, id: 59)) == 49)
check("全既読", InboxLogic.unread(InboxLogic.markAllRead(it)) == 0)
check("見出し", InboxLogic.title(unread: 2, total: 5) == "通知履歴（未読 2／5）")
print("ok=\(ok) ng=\(ng)"); exit(ng == 0 ? 0 : 1)
