// companion 担当の純粋部分のテスト。 bash tools/test_companion.sh
import Foundation
var ok = 0, ng = 0
func check(_ t: String, _ c: Bool, _ d: String = "") { if c { ok += 1; print("OK \(t)") } else { ng += 1; print("NG \(t) \(d)") } }

// 性格・名前
check("mood 範囲外は 0", CompanionLogic.mood(-3) == 0 && CompanionLogic.mood(99) == 0 && CompanionLogic.mood(3) == 3)
check("名前の掃除", CompanionLogic.petName("  ポチ\n\u{202E} ") == "ポチ" && CompanionLogic.petName("") == "")
check("名前は 16 文字まで", CompanionLogic.petName(String(repeating: "あ", count: 40)).count == 16)
check("{name} 置換", CompanionLogic.fill("{name}だよ", name: "ポチ") == "ポチだよ" && CompanionLogic.fill("{name}だよ", name: "") == "わたしだよ")

// 反応：全性格×イベントに台詞（無口は少なくても 1 つ）
for m in 0..<CompanionLogic.moodNames.count {
    for e in ["stroke", "press", "play", "longwork", "start_night", "start_morning"] {
        check("反応 \(m)/\(e)", !CompanionLogic.reactions(event: e, mood: m).isEmpty)
    }
}
check("性格で台詞が違う", Set(CompanionLogic.reactions(event: "stroke", mood: 2)) != Set(CompanionLogic.reactions(event: "stroke", mood: 3)))
check("全台詞 60 文字以内", (0..<6).allSatisfy { m in ["stroke","press","play","longwork","start_night","start_morning","start_day","start_evening"].allSatisfy { e in CompanionLogic.reactions(event: e, mood: m).allSatisfy { $0.count <= 60 } } })

// 時間帯
check("時間帯 night", CompanionLogic.period(hour: 2) == "night" && CompanionLogic.period(hour: 7) == "morning" && CompanionLogic.period(hour: 13) == "day" && CompanionLogic.period(hour: 19) == "evening")

// 長時間作業：60 分ごとに 1 回
check("長時間 59 分は無し", CompanionLogic.longWorkMilestone(elapsedMin: 59, notified: 0) == nil)
check("長時間 60 分で 1", CompanionLogic.longWorkMilestone(elapsedMin: 60, notified: 0) == 1)
check("長時間 通知済みは無し", CompanionLogic.longWorkMilestone(elapsedMin: 100, notified: 1) == nil)
check("長時間 130 分で 2", CompanionLogic.longWorkMilestone(elapsedMin: 130, notified: 1) == 2)

// 自分の台詞
let dir = FileManager.default.temporaryDirectory.appendingPathComponent("comptest-\(getpid())")
try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: dir) }
let f = dir.appendingPathComponent("my.json")
var my = CustomLines(url: f)
check("無いファイルは空", my.lines(for: "click").isEmpty)
my.set("click", fromText: "やあ\n\n やあ \n" + String(repeating: "長", count: 100) + "\nこんにちは\u{0007}")
check("編集：空行・重複除去・60 字切り", my.lines(for: "click").count == 3 && my.lines(for: "click").contains { $0.count == 60 }, "\(my.lines(for: "click"))")
check("text 往復", my.text(for: "click").split(separator: "\n").count == 3)
my.set("zzz", fromText: "x")
check("未知のキーは無視", my.lines(for: "zzz").isEmpty)
my.set("idle", fromText: (0..<500).map { "文\($0)" }.joined(separator: "\n"))
check("200 件まで", my.lines(for: "idle").count == 200)
check("保存", my.save())
let my2 = CustomLines(url: f)
check("再読込", my2.lines(for: "click") == my.lines(for: "click"))
try! "{ broken".write(to: f, atomically: true, encoding: .utf8)
check("壊れたファイルは空", CustomLines(url: f).lines(for: "click").isEmpty)

// キャラ：先頭コマ
check("先頭コマ 1x 8列", CharacterNames.firstCell(width: 1536, height: 1872) == CGRect(x: 0, y: 0, width: 192, height: 208))
check("先頭コマ 2x", CharacterNames.firstCell(width: 3072, height: 3744) == CGRect(x: 0, y: 0, width: 384, height: 416))
check("先頭コマ 不正", CharacterNames.firstCell(width: 100, height: 100) == nil)
// 実在のシート（ちょうど 1 倍／2 倍でない大きさ）も読める
check("形 8列×9行 1824x2223", CharacterNames.sheetShape(width: 1824, height: 2223).map { $0.cols == 8 && $0.rows == 9 } ?? false)
check("形 16列×9行 2573x1568", CharacterNames.sheetShape(width: 2573, height: 1568).map { $0.cols == 16 && $0.rows == 9 } ?? false)
check("形 従来 1x/2x/16列/11行は変わらない",
      CharacterNames.sheetShape(width: 1536, height: 1872)?.cols == 8 && CharacterNames.sheetShape(width: 3072, height: 3744)?.rows == 9
      && CharacterNames.sheetShape(width: 6144, height: 3744)?.cols == 16 && CharacterNames.sheetShape(width: 1536, height: 2288)?.rows == 11)
check("形 コマの縦横比が違えば断る", CharacterNames.sheetShape(width: 1824, height: 2000) == nil && CharacterNames.sheetShape(width: 1000, height: 1000) == nil)
check("形 小さすぎ・大きすぎは断る", CharacterNames.sheetShape(width: 400, height: 468) == nil && CharacterNames.sheetShape(width: 6400, height: 7800) == nil)
check("先頭コマ 非整数倍", CharacterNames.firstCell(width: 1824, height: 2223) == CGRect(x: 0, y: 0, width: 228, height: 247.0))
check("取り込み名", CharacterNames.importName("a/b.png") == "b.png" && CharacterNames.importName("..") == nil && CharacterNames.importName("x.gif") == nil)
check("キャラの一覧に表情の絵（*.faces.webp / .png）は出さない（案 30）",
      CharacterNames.list(["かおり.webp", "かおり.faces.webp", "sheet.faces.png", "B.FACES.PNG", "ふぇいす.png"]) == ["かおり.webp", "ふぇいす.png"]
      && CharacterNames.importName("x/かおり.faces.webp") == nil && CharacterNames.importName("かおり.webp") == "かおり.webp")

// 会話：名前と性格
let base = ChatLogic.prompt(name:"",mood:0)
let p = ChatLogic.prompt(name:"ポチ",mood:3)
check("persona なしは従来どおり", base == ChatLogic.systemPrompt)
check("名前が入る", p.contains("ポチ") && p.hasPrefix(ChatLogic.systemPrompt))
check("性格が入る", p.contains("甘えん坊"))
check("名前なしでも壊れない", !ChatLogic.persona(name: "", mood: 0).contains("名前は"))
check("注入対策：名前の改行を除く", !ChatLogic.persona(name: "A\nB", mood: 0).contains("\n名前"))
print("ok=\(ok) ng=\(ng)"); exit(ng == 0 ? 0 : 1)
