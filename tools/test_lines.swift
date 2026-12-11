// Lines.swift の確認。 bash tools/test_lines.sh
import Foundation

var ok = 0, ng = 0
func check(_ title: String, _ cond: Bool, _ detail: String = "") {
    if cond { ok += 1; print("OK \(title)") } else { ng += 1; print("NG \(title) \(detail)") }
}
let dir = FileManager.default.temporaryDirectory.appendingPathComponent("linestest-\(getpid())")
try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: dir) }
func write(_ name: String, _ text: String) -> URL {
    let u = dir.appendingPathComponent(name); try! text.write(to: u, atomically: true, encoding: .utf8); return u
}

// 1. 同梱の lines.json が読めて、全部のキーに台詞がある
var real = Lines(url: URL(fileURLWithPath: CommandLine.arguments[1]))
let keys = ["hello_morning", "hello_day", "hello_evening", "hello_night", "click", "drag", "idle",
            "morning", "day", "evening", "night"]
check("同梱の台詞がそろっている", keys.allSatisfy { real.pick([$0]) != nil }, "件数 \(real.count)")

// 2. 文字列以外は無視、制御文字は除く、80 文字で切る
var l = Lines(url: write("a.json", #"{"click": ["あ\nい\u0007う", 123, null, {"x":1}, "   ", "\#(String(repeating: "長", count: 200))"], "bad": "文字列だけ"}"#))
check("文字列以外と空白だけの台詞を捨てる", l.count == 2, "件数 \(l.count)")
var seen = Set<String>(); for _ in 0..<50 { if let p = l.pick(["click"]) { seen.insert(p) } }
check("制御文字を除く", seen.contains("あいう"), "\(seen)")
check("60 文字で切る", seen.contains { $0.count == 60 })

// 3. 直前と同じ台詞は続けない
var prev = ""; var repeated = false
for _ in 0..<200 { let p = l.pick(["click"])!; if p == prev { repeated = true }; prev = p }
check("同じ台詞が続かない", !repeated)

// 3b. 同じ台詞しかない／切ると同じになる／キーをまたいで同じでも止まらない（前はここで固まった）
var dup = Lines(url: write("d.json", #"{"a": ["x", "x"], "b": ["x"], "c": ["\#(String(repeating: "y", count: 70))", "\#(String(repeating: "y", count: 90))"]}"#))
let start = Date()
for _ in 0..<100 { _ = dup.pick(["a"]); _ = dup.pick(["a", "b"]); _ = dup.pick(["c"]) }
check("重複があっても止まらない", Date().timeIntervalSince(start) < 1 && dup.count == 3, "件数 \(dup.count)")

// 3c. 文字の向きを変える記号・ゼロ幅文字は除く。絵文字の ZWJ はそのまま
var fmt = Lines(url: write("e.json", #"{"a": ["あ\u202Eい\u200Bう"], "b": ["👨\u200D👩"]}"#))
check("見えない制御記号を除く", fmt.pick(["a"]) == "あいう")
check("絵文字の ZWJ は残す", fmt.pick(["b"]) == "👨\u{200D}👩")

// 4. 壊れたファイル・大きすぎるファイル・無いファイルでも落ちない（台詞なしになるだけ）
var broken = Lines(url: write("b.json", "{ 壊れている"))
check("壊れた JSON は台詞なし", broken.pick(["click"]) == nil)
let big = "{\"click\": [\"" + String(repeating: "あ", count: 100_000) + "\"]}"
var huge = Lines(url: write("c.json", big))
check("256KB を超えるファイルは読まない", huge.count == 0)
var none = Lines(url: dir.appendingPathComponent("none.json"))
check("無いファイルは台詞なし", none.pick(["click"]) == nil)

// 5. 時間帯の切り替わり
func at(_ h: Int) -> String {
    Lines.partOfDay(Calendar.current.date(bySettingHour: h, minute: 0, second: 0, of: Date())!)
}
check("時間帯", [at(4), at(5), at(10), at(11), at(16), at(17), at(21), at(22)] ==
      ["night", "morning", "morning", "day", "day", "evening", "evening", "night"])

print("\(ok)/\(ok + ng) 件 OK")
exit(ng == 0 ? 0 : 1)
