import Foundation
var ok = 0, ng = 0
func check(_ t: String, _ c: Bool) { if c { ok += 1; print("OK \(t)") } else { ng += 1; print("NG \(t)") } }
let now = Date(timeIntervalSince1970: 1_800_000_000)

// 件数の上限
var list: [Keep] = []
for i in 1...7 {
    guard let n = KeepLogic.added(list, text: "メモ\(i)", id: "id\(i)", now: now.addingTimeInterval(Double(i))) else { check("\(i)個目は追加できる", false); continue }
    list = n
}
check("7個まで追加できる", list.count == 7)
check("8個目は canAdd == false", !KeepLogic.canAdd(count: 7))
check("8個目の追加は nil（何も消えない）", KeepLogic.added(list, text: "8", id: "id8", now: now) == nil)
check("6個ならまだ追加できる", KeepLogic.canAdd(count: 6))
check("追加順（新しいものが下）", list.map(\.id) == (1...7).map { "id\($0)" })

// 整形
check("改行は残る", KeepLogic.clean("a\nb") == "a\nb")
check("CRLF は LF にそろう", KeepLogic.clean("a\r\nb\rc") == "a\nb\nc")
check("タブは残る", KeepLogic.clean("a\tb") == "a\tb")
check("NUL は除く", KeepLogic.clean("a\u{0}b") == "ab")
check("文字の向きの制御は除く", KeepLogic.clean("a\u{202E}b") == "ab")
check("ゼロ幅スペースは除く", KeepLogic.clean("a\u{200B}b") == "ab")
check("ZWJ 絵文字は保つ", KeepLogic.clean("👨‍👩‍👧") == "👨‍👩‍👧")
check("U+2028 は改行になる", KeepLogic.clean("a\u{2028}b") == "a\nb")
check("前後の空白・改行は除く", KeepLogic.clean("  \n a \n ") == "a")
check("500字で切れる", KeepLogic.clean(String(repeating: "あ", count: 600)).count == 500)
check("500字ちょうどは残る", KeepLogic.clean(String(repeating: "あ", count: 500)).count == 500)
check("空・空白のみは拒否", KeepLogic.added([], text: " \n\t ", id: "x", now: now) == nil)
check("501字は長すぎ", KeepLogic.isTooLong(String(repeating: "あ", count: 501)))
check("500字は長すぎではない", !KeepLogic.isTooLong(String(repeating: "あ", count: 500)))
check("結合文字の大量重ねは4つまで", KeepLogic.clean("a" + String(repeating: "\u{0301}", count: 20) + "b") == "a" + String(repeating: "\u{0301}", count: 4) + "b")
check("ZWNJ は前の文字を巻き込まない", KeepLogic.clean("a\u{200C}b") == "a\u{200C}b")
check("ペルシア語の ZWNJ が保たれる", KeepLogic.clean("می‌خواهم") == "می‌خواهم")
check("肌色の家族絵文字（長い ZWJ 列）が保たれる", KeepLogic.clean("👨🏽‍❤️‍💋‍👨🏻") == "👨🏽‍❤️‍💋‍👨🏻")
check("タグ旗が保たれる", KeepLogic.clean("🏴󠁧󠁢󠁥󠁮󠁧󠁿") == "🏴󠁧󠁢󠁥󠁮󠁧󠁿")
check("ZWSP は除く", KeepLogic.clean("a\u{200B}b") == "ab")
check("改行のみ・NBSPのみは拒否", KeepLogic.added([], text: "\n\u{00A0}\n", id: "x", now: now) == nil)
check("読み込みで800字を切らない", KeepLogic.decode(KeepLogic.encode([Keep(id: "L", text: String(repeating: "あ", count: 800), created: now)])).keeps.first?.text.count == 800)
let sameSec = [Keep(id: "z", text: "先", created: now), Keep(id: "a", text: "後", created: now)]
check("同じ秒の追加でも保存順（追加順）を保つ", KeepLogic.decode(KeepLogic.encode(sameSec)).keeps.map(\.id) == ["z", "a"])

// 保存・読込
let rt = KeepLogic.decode(KeepLogic.encode(list))
check("encode→decode で一致", rt.keeps == list && !rt.broken)
let mixed = #"[{"id":"a","text":"ok","created":"2026-12-12T00:00:00Z"},{"id":"b"},{"id":"a","text":"dup","created":"2026-12-12T00:00:00Z"},{"id":"c","text":"  ","created":"2026-12-12T00:00:00Z"}]"#.data(using: .utf8)
let mr = KeepLogic.decode(mixed)
check("壊れた要素だけ捨て、他は残す", mr.keeps.map(\.id) == ["a"] && mr.broken)
check("全部壊れていれば broken", KeepLogic.decode(Data("xx".utf8)).broken)
check("データなしは空で broken ではない", KeepLogic.decode(nil).keeps.isEmpty && !KeepLogic.decode(nil).broken)
let many = (1...9).map { Keep(id: "k\($0)", text: "m", created: now.addingTimeInterval(Double($0))) }
check("9個あっても読み込みで切り捨てない", KeepLogic.decode(KeepLogic.encode(many)).keeps.count == 9)
check("9個のときは追加できない", KeepLogic.added(many, text: "x", id: "new", now: now) == nil)
check("改行入りが保存で保たれる", KeepLogic.decode(KeepLogic.encode([Keep(id: "n", text: "a\nb", created: now)])).keeps.first?.text == "a\nb")

// 編集・削除
let ed = KeepLogic.updated(list, id: "id3", text: " 新しい\n本文 ")
check("編集で本文だけ変わる", ed?.first { $0.id == "id3" }?.text == "新しい\n本文")
check("編集で id・作成時刻・順序は変わらない", ed?.map(\.id) == list.map(\.id) && ed?.first { $0.id == "id3" }?.created == list[2].created)
check("編集で他のメモは変わらない", ed?.filter { $0.id != "id3" } == list.filter { $0.id != "id3" })
check("編集を空にはできない", KeepLogic.updated(list, id: "id3", text: " ") == nil)
check("存在しない id の編集は nil", KeepLogic.updated(list, id: "zz", text: "a") == nil)
let rm = KeepLogic.removed(list, id: "id4")
check("削除で1減り、他は不変", rm.count == 6 && rm == list.filter { $0.id != "id4" })
check("削除後はまた追加できる", KeepLogic.added(rm, text: "新", id: "n1", now: now.addingTimeInterval(99))?.count == 7)
check("存在しない id の削除は何も変えない", KeepLogic.removed(list, id: "zz") == list)
check("id 重複の追加は拒否", KeepLogic.added(Array(list.prefix(3)), text: "x", id: "id1", now: now) == nil)

// 表示
check("メニュー名：短い1行はそのまま", KeepLogic.menuTitle(Keep(id: "a", text: "牛乳を買う", created: now)) == "牛乳を買う")
check("メニュー名：20字で切って …", KeepLogic.menuTitle(Keep(id: "a", text: String(repeating: "あ", count: 30), created: now)) == String(repeating: "あ", count: 20) + "…")
check("メニュー名：複数行は先頭行＋…", KeepLogic.menuTitle(Keep(id: "a", text: "一行目\n二行目", created: now)) == "一行目…")
check("サブメニュー名", KeepLogic.submenuTitle(count: 3) == "キープ中のメモ（3/7）")
check("上限は 7、字数は 500", KeepLogic.maxCount == 7 && KeepLogic.textLimit == 500)

let abuse1 = "a" + String(repeating: "\u{0301}\u{200D}", count: 10)
check("ZWJ をはさんでも結合文字は4つまで", KeepLogic.clean(abuse1).unicodeScalars.filter { $0.value == 0x301 }.count == 4)
check("タグ文字の長い連なりは8つまで", KeepLogic.clean("x" + String(repeating: "\u{E0061}", count: 3000)).unicodeScalars.count == 9)
check("scalar 総数に上限（500×8）", KeepLogic.clean("👩" + String(repeating: "\u{200D}👩", count: 2000), limit: Int.max).unicodeScalars.count <= KeepLogic.scalarCap)
check("長い ZWJ 列でも通常の本文は影響なし", KeepLogic.clean(String(repeating: "あ", count: 800), limit: Int.max).count == 800)

// latest
check("latest：空なら nil", KeepLogic.latest([]) == nil)
check("latest：1件ならその1件", KeepLogic.latest([Keep(id: "only", text: "ひとつ", created: now)])?.id == "only")
check("latest：複数件なら末尾（最新追加）を返す", KeepLogic.latest(list)?.id == "id7")
check("latest：同じ秒でも末尾を返す", KeepLogic.latest(sameSec)?.id == "a")

// validateAdd
check("validateAdd：空は .empty", KeepLogic.validateAdd(" \n\t ", existingCount: 0) == .empty)
check("validateAdd：501字は .tooLong", KeepLogic.validateAdd(String(repeating: "あ", count: 501), existingCount: 0) == .tooLong)
check("validateAdd：500字ちょうどは .ok", KeepLogic.validateAdd(String(repeating: "あ", count: 500), existingCount: 0) == .ok(String(repeating: "あ", count: 500)))
check("validateAdd：7件到達時は .full", KeepLogic.validateAdd("あたらしい", existingCount: 7) == .full)
check("validateAdd：6件なら .ok（前後の空白を除く）", KeepLogic.validateAdd("  メモ  ", existingCount: 6) == .ok("メモ"))
check("validateAdd：長すぎは満杯より先に .tooLong", KeepLogic.validateAdd(String(repeating: "あ", count: 501), existingCount: 7) == .tooLong)

// quickPastePlan
check("quickPastePlan：許可あり＆他アプリ前面 → .paste", KeepLogic.quickPastePlan(trusted: true, selfIsFront: false) == .paste)
check("quickPastePlan：許可なし＆他アプリ前面 → .copyOnly", KeepLogic.quickPastePlan(trusted: false, selfIsFront: false) == .copyOnly)
check("quickPastePlan：許可あり＆Deskpet 前面 → .copyOnly", KeepLogic.quickPastePlan(trusted: true, selfIsFront: true) == .copyOnly)
check("quickPastePlan：許可なし＆Deskpet 前面 → .copyOnly", KeepLogic.quickPastePlan(trusted: false, selfIsFront: true) == .copyOnly)

print("\(ok) OK / \(ng) NG")
exit(ng == 0 ? 0 : 1)
