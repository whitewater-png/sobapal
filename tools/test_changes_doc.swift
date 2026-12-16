// docs/CHANGES_30.md の確認。引数: 1=文書のパス 2=Sources フォルダ
// 表の「既定」が設定画面（StudioPrefs.specs）の値と同じか（文書の表を手で写さず、見張る）／30 案が 1 つずつ書かれているか／
// 切り替える場所に書いた名前が、画面の文字（ソース）に実在するか／新しい設定キーが全部書かれているか
import Foundation

var ok = 0, ng = 0
func check(_ name: String, _ cond: Bool, _ detail: String = "") {
    if cond { ok += 1; print("OK", name) } else { ng += 1; print("NG", name, detail) }
}

let docPath = CommandLine.arguments[1], srcDir = CommandLine.arguments[2]
guard let doc = try? String(contentsOfFile: docPath, encoding: .utf8) else { print("NG 文書を読めない", docPath); exit(1) }
let sources: String = {
    let fm = FileManager.default
    let names = ((try? fm.contentsOfDirectory(atPath: srcDir)) ?? []).filter { $0.hasSuffix(".swift") }.sorted()
    return names.compactMap { try? String(contentsOfFile: srcDir + "/" + $0, encoding: .utf8) }.joined(separator: "\n")
}()
check("ソースを読めた", sources.count > 100_000, "\(sources.count) 文字")

// ---- 表の行：先頭のセルが 1〜30 の番号 ----
let rows: [(n: Int, cells: [String])] = doc.components(separatedBy: "\n").compactMap { line in
    guard line.hasPrefix("|") else { return nil }
    let cells = line.split(separator: "|", omittingEmptySubsequences: false).dropFirst().dropLast().map { $0.trimmingCharacters(in: .whitespaces) }
    guard cells.count == 4, let n = Int(cells[0]) else { return nil }
    return (n, Array(cells))
}
for n in 1...30 { check("案 \(n) が表に 1 回だけある", rows.filter { $0.n == n }.count == 1, "\(rows.filter { $0.n == n }.count) 回") }

// ---- 「既定」：<!--spec:KEY=VALUE--> の値が StudioPrefs の既定値と同じ。bool は、同じセルの「オン／オフ」とも合う ----
let defaults = StudioPrefs.defaultValues
let marker = try! NSRegularExpression(pattern: "<!--spec:([A-Za-z0-9]+)=([^>]*?)-->")
var documented = Set<String>()
for row in rows {
    for (i, cell) in row.cells.enumerated() {
        let ns = cell as NSString
        let ms = marker.matches(in: cell, range: NSRange(location: 0, length: ns.length))
        guard !ms.isEmpty else { continue }
        let visible = marker.stringByReplacingMatches(in: cell, range: NSRange(location: 0, length: ns.length), withTemplate: "")
        for m in ms {
            let key = ns.substring(with: m.range(at: 1)), value = ns.substring(with: m.range(at: 2))
            documented.insert(key)
            guard let actual = defaults[key] else { check("案 \(row.n) の \(key) は設定の一覧（specs）にある", false); continue }
            switch actual {
            case let b as Bool:
                check("案 \(row.n) \(key) の既定は \(b)（文書: \(value)）", value == (b ? "true" : "false"))
                let said = b ? (visible.contains("オン") && !visible.contains("オフ")) : (visible.contains("オフ") && !visible.contains("オン"))
                check("案 \(row.n) \(key) の「既定」の言葉が \(b ? "オン" : "オフ") と合う（セル \(i + 1)：\(visible)）", said)
            case let n as Int:
                check("案 \(row.n) \(key) の既定は \(n)（文書: \(value)）", value == String(n) && visible.contains(String(n)), visible)
            case let s as String:
                check("案 \(row.n) \(key) の既定は「\(s)」（文書: 「\(value)」）", value == s && (s.isEmpty ? visible.contains("空") : visible.contains(s)), visible)
            default:
                check("案 \(row.n) \(key) の型を扱える", false)
            }
        }
    }
}
// 30 案で増えた設定キー（元からのキーを除く全部）が、文書のどこかに書かれている
let base: Set<String> = ["petScale", "petOpacity", "petPass", "petFade", "petDodge", "petStill", "petTop", "petShareHide", "walkSpeed", "walkRate", "chatRate",
                         "bubbleSeconds", "bubbleFont", "petName", "petMood", "workMinutes", "restMinutes", "petChime"]
let added = Set(StudioPrefs.specs.map { $0.key }).subtracting(base)
check("新しい設定キー（\(added.count) 個）が全部、表に書かれている", added.isSubset(of: documented), "書かれていない: \(added.subtracting(documented).sorted())")
check("新しい設定キーが 19 個以上ある（30 案の追加分）", added.count >= 19, "\(added.count)")

// ---- 「切り替える場所」：先頭が設定のページ（またはメニュー・Hermes・なし）で、「」の中の名前が画面の文字にある ----
let pages = ["キャラ", "動き・おしゃべり", "表示", "見守り・時間", "AI との会話", "一般"]
for page in pages { check("設定のページ「\(page)」がソースにある", sources.contains("\"\(page)\"")) }
for row in rows {
    let place = row.cells[2]
    let head = place.components(separatedBy: "→").first!.trimmingCharacters(in: .whitespaces)
    let known = pages.contains(head) || ["なし", "メニュー", "Hermes", "キャラ →"].contains { head.hasPrefix($0) } || head.hasPrefix("見守り・時間")
    check("案 \(row.n) 切り替える場所の書き出しが、設定のページ・メニュー・なし のどれか（\(head.prefix(14))）", known)
    let names = place.components(separatedBy: "「").dropFirst().map { $0.components(separatedBy: "」").first! }
    for name in names where !name.isEmpty {
        check("案 \(row.n) 「\(name)」は画面の文字にある", sources.contains(name))
    }
}

// ---- P2・P6：許可・通信・機器・コマンドの主張が、ソースの実際と食い違わない（ソースにあれば、文書にも書く） ----
// 許可を言い切る行は 2 か所（冒頭の箇条書きと、機器の節の頭）。両方を見る（L3）
let docLines = doc.components(separatedBy: "\n")
let permLines: [(label: String, text: String, needs: [(trigger: String, say: String, why: String)])] = [
    ("冒頭", docLines.first { $0.contains("の許可は、どの機能も求めません") } ?? "", [
        ("確認することがあります", "ダウンロード", "ダウンロードフォルダの確認（画面の説明にある）"),
        ("EKEventStore", "カレンダー", "カレンダーの許可（元からの機能）")]),
    ("機器の節", docLines.first { $0.contains("の許可は、どれも求めません") } ?? "", [
        ("確認することがあります", "ダウンロード", "ダウンロードフォルダの確認（画面の説明にある）")]),
]
check("P2 「どれも macOS の許可は求めません」という言い切りが残っていない", !doc.contains("どれも macOS の許可は求めません"))
for pl in permLines {
    check("P2 許可の行（\(pl.label)）が見つかる", !pl.text.isEmpty)
    check("P2 許可の行（\(pl.label)）：入力・画面・カメラなどは求めない、と書いてある", pl.text.contains("マイク・カメラ・画面収録・入力監視・アクセシビリティ"))
    for n in pl.needs where sources.contains(n.trigger) {
        check("P2 許可の行（\(pl.label)）に「\(n.say)」の例外が書かれている（\(n.why)）", pl.text.contains(n.say))
    }
}
// 機器を読むもの（P6）：ソースにある読み取りは、機器の表に行がある
for (trigger, say, why) in [
    ("volumeAvailableCapacityForImportantUsageKey", "ディスクの空き容量", "DiskGuard の空き容量"),
    ("CGEventSource.counterForEventType", "キーを押した回数", "KeyCount"),
    ("kAudioDevicePropertyTransportType", "機器の名前と種類", "Call の機器の名前・種類"),
    ("NSWorkspace.shared.open", "既定のブラウザで開くだけ", "Launcher の url（ネットの節）"),
    ("p.arguments = [\"-lc\", a.command", "ファイルをキャラに落としたときの動作", "Drop の動作（コマンドの節）"),
] as [(String, String, String)] where sources.contains(trigger) {
    check("P6 ソースの読み取り・実行が文書に書かれている：\(why)", doc.contains(say))
}
if sources.contains("--run") { check("P6 `--run` は打ったコマンドをそのまま起動する、と書かれている", doc.contains("`--run` は、利用者が打ったコマンドをそのまま起動します")) }
check("P6 「Deskpet がコマンドを実行する機能ではありません」という言い切りが残っていない", !doc.contains("Deskpet がコマンドを実行する機能ではありません"))
// ネットに出る道（URLSession）は、Weather（新しい）のほかは元からの AIClient だけ
let netFiles = ((try? FileManager.default.contentsOfDirectory(atPath: srcDir)) ?? []).filter { $0.hasSuffix(".swift") }
    .filter { (try? String(contentsOfFile: srcDir + "/" + $0, encoding: .utf8))?.contains("URLSession") == true }.sorted()
check("ネットに出る道は Weather と AIClient だけ（\(netFiles)）。増えたら文書の「ネットに出るもの」も見直す", Set(netFiles).isSubset(of: ["Weather.swift", "AIClient.swift", "AIModels.swift"]))

// ---- L5：案 14 の「出さない」条件が、実装（預かりの確かめ直し）と同じ数だけ書かれている ----
let row14 = rows.first { $0.n == 14 }?.cells[1] ?? ""
if sources.contains("idle > 600") { check("L5 案 14：席を離れる条件は「10 分以上席を離れて、作業の時間が 0 から数え直されたとき」（実装 idle > 600）", row14.contains("10 分以上席を離れて、作業の時間が 0 から数え直されたとき")) }
check("L5 案 14：出さない条件 4 つ（今日は言わない・目の休憩を切る・日が変わる・席を離れる）が書かれている", ["今日はもう休憩を言わない」を選んだとき", "目の休憩を切ったとき", "日が変わったとき", "席を離れて"].allSatisfy { row14.contains($0) })

// ---- P8：利用者向けの文に、内部の言い方を残さない（X5 で画面から消した「描く」と同じ） ----
for w in ["タイマー", "コマにして", "判定用", "描くたび", "キャッシュ", "プロセス", "ダイジェスト"] {
    check("P8 文書に内部の言い方「\(w)」が無い", !doc.contains(w))
}

print("ok=\(ok) ng=\(ng)")
exit(ng == 0 ? 0 : 1)
