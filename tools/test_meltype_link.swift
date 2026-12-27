// MeltypeLinkLogic（Meltype と一緒に動く）の純粋部分のテストと、文書の確認
var ok = 0, ng = 0
func check(_ name: String, _ c: Bool) { if c { ok += 1 } else { ng += 1; print("NG", name) } }
let t0 = Date(timeIntervalSince1970: 1_000_000)
let g = MeltypeLinkLogic.graceSeconds
let id = "io.github.yksr-melt.inputmethod.Meltype"

check("オフなら隠れない（Meltype がいなくても）", !MeltypeLinkLogic.away(enabled: false, running: false, lastSeen: nil, now: t0, override: false))
check("オフで呼び戻しが立っていても隠れない", !MeltypeLinkLogic.away(enabled: false, running: false, lastSeen: nil, now: t0, override: true))
check("動いていれば隠れない", !MeltypeLinkLogic.away(enabled: true, running: true, lastSeen: t0, now: t0, override: false))
check("起動してから一度も見ていなければすぐ隠れる", MeltypeLinkLogic.away(enabled: true, running: false, lastSeen: nil, now: t0, override: false))
check("見えなくなって猶予の前は隠れない", !MeltypeLinkLogic.away(enabled: true, running: false, lastSeen: t0, now: t0.addingTimeInterval(g - 1), override: false))
check("猶予ちょうどで隠れる", MeltypeLinkLogic.away(enabled: true, running: false, lastSeen: t0, now: t0.addingTimeInterval(g), override: false))
check("手で呼び戻したら隠れない", !MeltypeLinkLogic.away(enabled: true, running: false, lastSeen: nil, now: t0, override: true))
check("猶予は 15 秒", g == 15)
check("見張りは 3 秒おき", MeltypeLinkLogic.tickSeconds == 3)
check("設定キーは withMeltype", MeltypeLinkLogic.key == "withMeltype")
check("Meltype の識別名だけを Meltype とみなす", MeltypeLinkLogic.isMeltype(id))
check("辞書アプリは Meltype とみなさない", !MeltypeLinkLogic.isMeltype("io.github.yksr-melt.Meltype.Dictionary"))
check("識別名なしは Meltype でない", !MeltypeLinkLogic.isMeltype(nil))
check("大文字小文字が違えば別物", !MeltypeLinkLogic.isMeltype("io.github.yksr-melt.inputmethod.meltype"))
check("一覧に Meltype があれば見つかる（識別名なしが混ざっていても）", MeltypeLinkLogic.containsMeltype([nil, "com.apple.finder", id]))
check("一覧に無ければ見つからない", !MeltypeLinkLogic.containsMeltype([nil, "com.apple.finder", "io.github.yksr-melt.Meltype.Dictionary"]))
check("空の一覧では見つからない", !MeltypeLinkLogic.containsMeltype([]))

// 文書：設定キーと既定・猶予・見るもの・Meltype 側に何もしないことが書いてある
let doc = (try? String(contentsOfFile: "docs/WITH_MELTYPE.md", encoding: .utf8)) ?? ""
check("文書がある", !doc.isEmpty)
check("文書に設定キーと既定オフ", doc.contains("`withMeltype`、既定オフ"))
check("文書に設定の場所（画面の文字と同じ名前）", doc.contains("「Meltype と一緒に動く」"))
check("文書に猶予 15 秒", doc.contains("15 秒"))
check("文書に見る識別名", doc.contains("`\(id)`"))
check("文書に起動しない・送らない", doc.contains("Meltype には何も送らず") && doc.contains("起動する仕組みはありません"))
let studio = (try? String(contentsOfFile: "Sources/Studio.swift", encoding: .utf8)) ?? ""
check("設定画面に行がある", studio.contains("KeyToggleRow(m: m, key: \"withMeltype\", title: \"Meltype と一緒に動く\""))
check("設定画面の説明が、ショートカット既定オフと食い違わない", !studio.contains("⌃⌥⌘P で呼び戻せます"))

print("meltype_link: ok=\(ok) ng=\(ng)")
exit(ng == 0 ? 0 : 1)
