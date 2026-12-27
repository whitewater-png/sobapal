// docs/CHANGES_30.md の確認。引数: 1=文書のパス 2=Sources フォルダ
// 表の「既定」が設定画面（StudioPrefs.specs）の値と同じか（文書の表を手で写さず、見張る）／30 案が 1 つずつ書かれているか／
// 切り替える場所に書いた名前が、画面の文字（ソース）に実在するか／新しい設定キーが全部書かれているか
// 引数: 3=docs/CLOCK_ACTION.md（必須。無いと NG にする）。クロックアクションの文書の主張を、ソースの実際と突き合わせる（T08〜T12）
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

// ---- 道具：正規表現（取り出した文字の組を返す）・ソースの 1 ファイル・2 つの印のあいだ・`…` の中身 ----
func rx(_ pattern: String, _ text: String) -> [[String]] {
    guard let re = try? NSRegularExpression(pattern: pattern) else { print("NG 正規表現が不正", pattern); exit(1) }
    let ns = text as NSString
    return re.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { m in
        (0..<m.numberOfRanges).map { i in m.range(at: i).location == NSNotFound ? "" : ns.substring(with: m.range(at: i)) }
    }
}
func srcFile(_ name: String) -> String { (try? String(contentsOfFile: srcDir + "/" + name, encoding: .utf8)) ?? "" }
func between(_ text: String, _ a: String, _ b: String) -> String {
    guard let r1 = text.range(of: a), let r2 = text.range(of: b, range: r1.upperBound..<text.endIndex) else { return "" }
    return String(text[r1.lowerBound..<r2.lowerBound])
}
func ticks(_ s: String) -> [String] { rx("`([^`]+)`", s).map { $0[1] } }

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
// 30 案の文書でなく、別の文書（docs/CLOCK_ACTION.md）に書く設定キー。表の突き合わせは、その文書の節で別に行う
let otherDocKeys: Set<String> = ["clockOn", "clockInvertY"]
// 入力欄のそばへ行く・カーソルについていく（docs/TYPE_FOLLOW.md）に書く設定キー。表の突き合わせは、下の「入力欄のそばへ行く」の節で行う
let typeDocKeys: Set<String> = ["typeFollow", "typeFollowBack", "cursorFollow"]
check("入力欄のそばへ行くの設定キーが、実際に設定の一覧（specs）にある", typeDocKeys.isSubset(of: added), "\(typeDocKeys.subtracting(added))")
check("別の文書に書く設定キーが、実際に設定の一覧（specs）にある（古い例外を残さない）", otherDocKeys.isSubset(of: added), "\(otherDocKeys.subtracting(added))")
// Meltype と一緒に動く（docs/WITH_MELTYPE.md）に書く設定キー。文書の中身は tools/test_meltype_link.swift で見る
let meltypeDocKeys: Set<String> = ["withMeltype"]
check("Meltype と一緒に動くの設定キーが、実際に設定の一覧（specs）にある", meltypeDocKeys.isSubset(of: added), "\(meltypeDocKeys.subtracting(added))")
// 自動アップデート（docs/AUTO_UPDATE.md）に書く設定キー。表の突き合わせは下の節で行う
let updateDocKeys: Set<String> = ["autoUpdate"]
check("自動アップデートの設定キーが、実際に設定の一覧（specs）にある", updateDocKeys.isSubset(of: added), "\(updateDocKeys.subtracting(added))")
let mine = added.subtracting(otherDocKeys).subtracting(typeDocKeys).subtracting(meltypeDocKeys).subtracting(updateDocKeys)
check("新しい設定キー（\(mine.count) 個。別の文書の分を除く）が全部、表に書かれている", mine.isSubset(of: documented), "書かれていない: \(mine.subtracting(documented).sorted())")
check("新しい設定キーが 19 個以上ある（30 案の追加分）", mine.count >= 19, "\(mine.count)")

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
check("P2 文書全体に、「入力監視・アクセシビリティの許可は…求めません」という言い切りが残っていない", !doc.contains("入力監視・アクセシビリティの許可は"))
for pl in permLines {
    check("P2 許可の行（\(pl.label)）が見つかる", !pl.text.isEmpty)
    check("P2 許可の行（\(pl.label)）：マイク・カメラ・画面収録・入力監視は求めない、と書いてある", pl.text.contains("マイク・カメラ・画面収録・入力監視"))
    check("P2 許可の行（\(pl.label)）：「アクセシビリティも求めない」という言い切りが残っていない", !pl.text.contains("入力監視・アクセシビリティの許可は"))
    if sources.contains("AXIsProcessTrustedWithOptions") {      // ソースにアクセシビリティの許可を求める所があれば、文書にも書く（クロックアクションのキー操作）
        check("P2 許可の行（\(pl.label)）：アクセシビリティはクロックアクションの「キー操作」だけで求める、と書いてある", pl.text.contains("アクセシビリティ") && pl.text.contains("クロックアクション") && pl.text.contains("キー操作"))
    }
    for n in pl.needs where sources.contains(n.trigger) {
        check("P2 許可の行（\(pl.label)）に「\(n.say)」の例外が書かれている（\(n.why)）", pl.text.contains(n.say))
    }
}
// T08：言い換えで元の言い切りを戻さない（「アクセシビリティも、どの機能も求めません」と読める文を、形で見張る）
// ／アクセシビリティの許可を調べる・求める所が ClockLogic.swift 以外に増えたら、文書の「だけ」を見直す
let axPatterns = ["アクセシビリティ[^。]{0,16}(どの|どれ|いずれ|すべて|全部)[^。]{0,8}求めません", "(どの|どれ|いずれ|すべて|全部)[^。]{0,8}アクセシビリティ[^。]{0,16}求めません"]
for (i, pat) in axPatterns.enumerated() {
    check("T08 CHANGES_30 に、アクセシビリティも「どの機能も求めません」と読める文が無い（言い換えも含む。形 \(i + 1)）", rx(pat, doc).isEmpty, rx(pat, doc).first?.first ?? "")
}
let axFiles = ((try? FileManager.default.contentsOfDirectory(atPath: srcDir)) ?? []).filter { $0.hasSuffix(".swift") }.sorted().filter { srcFile($0).contains("AXIsProcessTrusted") }
check("T08 アクセシビリティの許可を調べる・求める所（AXIsProcessTrusted）は ClockLogic.swift だけ（いま \(axFiles)）。増えたら、文書の「だけ」を見直す", axFiles == ["ClockLogic.swift"])
check("T08 ソースに、アクセシビリティの案内（AXIsProcessTrustedWithOptions）がある。無くなったら、文書の例外の書き方を見直す（上の「ソースにあれば書く」確認を、静かに飛ばさない）", sources.contains("AXIsProcessTrustedWithOptions"))
// 機器を読むもの（P6）：ソースにある読み取りは、機器の表に行がある
for (trigger, say, why) in [
    ("volumeAvailableCapacityForImportantUsageKey", "ディスクの空き容量", "DiskGuard の空き容量"),
    ("CGEventSource.counterForEventType", "キーを押した回数", "KeyCount"),
    ("kAudioDevicePropertyTransportType", "機器の名前と種類", "Call の機器の名前・種類"),
    ("TISCopyCurrentKeyboardLayoutInputSource", "| キーボードの配列 | クロックアクションの「キー操作」（英字・数字のキーを送るとき。`docs/CLOCK_ACTION.md`） | いま使っている入力の配列の表だけ（どのキーを送るか決めるため。打った内容は読みません） |", "クロックアクションのキー配列の読み取り（機器の表）"),
    ("NSWorkspace.shared.open", "既定のブラウザで開くだけ", "Launcher の url（ネットの節）"),
    ("AXUIElementCreateSystemWide", "| 入力欄の位置と種類 | 入力欄のそばへ行く（既定オフ。`docs/TYPE_FOLLOW.md`） | フォーカスのある欄の位置・大きさ・種類と、文字を打つ位置の四角だけ（欄の中の文字は読みません。すでに許可してあるときだけ） |", "入力欄のそばへ行くの、入力欄の位置と種類の読み取り（機器の表）"),
    ("p.arguments = [\"-lc\", a.command", "ファイルをキャラに落としたときの動作", "Drop の動作（コマンドの節）"),
] as [(String, String, String)] where sources.contains(trigger) {
    check("P6 ソースの読み取り・実行が文書に書かれている：\(why)", doc.contains(say))
}
if sources.contains("--run") { check("P6 `--run` は打ったコマンドをそのまま起動する、と書かれている", doc.contains("`--run` は、利用者が打ったコマンドをそのまま起動します")) }
check("P6 「Deskpet がコマンドを実行する機能ではありません」という言い切りが残っていない", !doc.contains("Deskpet がコマンドを実行する機能ではありません"))
// ネットに出る道（URLSession）は、Weather・AIClient・Updater だけ
let netFiles = ((try? FileManager.default.contentsOfDirectory(atPath: srcDir)) ?? []).filter { $0.hasSuffix(".swift") }
    .filter { (try? String(contentsOfFile: srcDir + "/" + $0, encoding: .utf8))?.contains("URLSession") == true }.sorted()
check("ネットに出る道は Weather・AIClient・Updater だけ（\(netFiles)）。増えたら文書の「ネットに出るもの」も見直す", Set(netFiles).isSubset(of: ["Weather.swift", "AIClient.swift", "AIModels.swift", "Updater.swift"]))
check("CHANGES_30 のネットの節に自動アップデート（docs/AUTO_UPDATE.md）が書かれている", doc.contains("docs/AUTO_UPDATE.md") && doc.contains("SHA256SUMS.txt"))

// ---- T11・K06・K09・W08・S-15：あとから足したクロックアクションと、この文書の言い切りの境目 ----
// クロックアクションのコマンドは、Launcher と同じ道（launcher.run）を通る。通るかぎり、コマンド節の追記（同じ確認・同じ許可の記録）が要る
check("T11 Clock.swift に、コマンドを Launcher と同じ道で動かす所（launcher.run(）がある。無くなったら、コマンド節の追記を見直す", srcFile("Clock.swift").contains("launcher.run("))
check("T11 コマンド節：クロックアクションの「コマンドを実行」も、同じ確認を通り、許可の記録は別、と完全な 1 文で書いてある（消す・「確認なしで実行」に書き換えると赤）",
      doc.contains("- あとから足したクロックアクションに置いた「コマンドを実行」も、同じ確認（全文を見せて 1 本ずつ）を通ります。許可の記録は「よく使うもの」とは別です（`docs/CLOCK_ACTION.md`）。"))
check("S-15 コマンド節：許可の記録は別で、「よく使うもの」で許可したコマンドも、クロックアクションの一振りでは初めに 1 度確認する、と書いてある。実装も、クロック用の記録（clockApproved）を、クロックから渡している",
      doc.contains("- 許可の記録は別なので、「よく使うもの」で許可したコマンドも、クロックアクションの一振りでは、初めに 1 度確認します。クロックアクションで許可したコマンドも、「よく使うもの」のメニューからは、また確認します。") && !doc.contains("確認なしで実行されます") && srcFile("ClockLogic.swift").contains("static let approvedKey = \"clockApproved\"")
      && srcFile("Clock.swift").contains("app?.launcher.run(e, approvalKey: ClockLogic.approvedKey, confirm: confirmScript)") && srcFile("Launcher.swift").contains("static let approvedKey = \"launcherApproved\"")
      && srcFile("Studio.swift").contains("static let alsoReset = [\"launcherApproved\", \"launcherApprovedHash\", \"clockApproved\"]"))
let scriptLimitV = rx("scriptLimit = (\\d+)", srcFile("Launcher.swift")).first?[1] ?? "?"
check("T10 コマンドの文字数の上限（Launcher.scriptLimit = \(scriptLimitV)）が、コマンド節の「内容は \(scriptLimitV) 文字までです」と同じ", scriptLimitV != "?" && doc.contains("内容は \(scriptLimitV) 文字までです"))
// K09(a)：設定のページ数。30 の変更の表（上の pages）は 6 つのまま。クロックアクションが増えた 7 つ目は、一言だけ添える
let pageCases = rx("case ([A-Za-z, ]+)\\n", between(srcFile("Studio.swift"), "enum StudioPage", "var id:")).first.map { $0[1].split(separator: ",").count } ?? 0
check("K09 設定のページ数（ソース \(pageCases)）は、30 の変更のページ（\(pages.count)）＋ クロックアクション 1 つ", pageCases == pages.count + 1)
// U14：数（7 つ目）と並び（「見守り・時間」の次）を分けて書く。並びは、ソースの case の順（clock の前のページ）と、そのページの名前から決める
let pageOrder = rx("case ([A-Za-z, ]+)\\n", between(srcFile("Studio.swift"), "enum StudioPage", "var id:")).first.map { $0[1].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } } ?? []
let clockIdx = pageOrder.firstIndex(of: "clock") ?? 0
let prevCase = clockIdx > 0 ? pageOrder[clockIdx - 1] : "?"
let prevTitle = rx("case \\.\(prevCase): return \"([^\"]+)\"", between(srcFile("Studio.swift"), "var title: String", "var subtitle")).first?[1] ?? "?"
check("U14 ページの並び：「クロックアクション」の前のページ（ソースの case の順）は「見守り・時間」", prevTitle == "見守り・時間", "前は \(prevCase)（\(prevTitle)）")
check("K09・U14 ページの一言：あとから足した「クロックアクション」は、ページの数では \(pageCases) つ目、並びでは「\(prevTitle)」の次、と書いてある（30 の変更の表には入れない）", doc.contains("このあと足した「クロックアクション」が、ページの数では \(pageCases) つ目、並びでは「\(prevTitle)」の次です"))
check("U14 「\(pageCases) つ目のページです」（並びの 7 番目と読める言い方）が残っていない", !doc.contains("つ目のページです"))
// K09(b)：「1 つだけ」「script のものだけ」は、30 の変更で増えたものに限った言い方
check("K09 コマンド節：「1 つだけ」は、30 の変更で増えたものに限っている", doc.contains("この 30 の変更で増えた、新しくコマンドを実行する機能は、**「よく使うもの」のスクリプト（案 17）の 1 つだけ**です"))
check("K09 コマンド節：「script のものだけ」は、30 の変更で増えたものに限っている", doc.contains("- 30 の変更で増えたのは、右クリック →「よく使うもの」に並べた項目のうち、種類が `script` のものだけです。"))
check("K06 CHANGES_30：アクセシビリティを求めるのは、キー操作を使うとき（または設定ページの「許可を求める…」を押したとき）だけ、と 2 か所（冒頭・機器の節）に書いてある",
      doc.components(separatedBy: "（または設定ページの「許可を求める…」を押したとき）だけ求めます").count == 3)
check("W08 CHANGES_30：macOS のアクセシビリティの許可は、設定のリセットでは変わらない、と書いてある", doc.contains("macOS のアクセシビリティの許可は、設定のリセットでは変わりません"))
// U04（D08・D09）：CHANGES_30 の「アクセシビリティ」は、固定した 3 つの文の中にしか出てこない。固定した文を取り除いた残りに「アクセシビリティ」が 1 つでも残れば、
// 言い換えの偽の文（「アクセシビリティを求める機能は無い」・「30 の変更の機能も求める」など）が足されている。固定した文の書き換えも赤になる
let axSentences = [
    "アクセシビリティの許可は、あとから足した「クロックアクション」の「キー操作」を使うとき（または設定ページの「許可を求める…」を押したとき）だけ求めます（`docs/CLOCK_ACTION.md`。この 30 の変更の機能は求めません）。",
    "macOS のアクセシビリティの許可は、設定のリセットでは変わりません。",
    "アクセシビリティの許可は、クロックアクションの「キー操作」でキーを送るとき（または設定ページの「許可を求める…」を押したとき）だけ求めます（キーは送るだけで、打った内容は読みません。`docs/CLOCK_ACTION.md`）。",
]
check("U04 CHANGES_30：冒頭に、入力欄のそばへ行くは許可を新しく求めず、すでに許可してあるときだけ位置と種類を読む、と書いてある", doc.contains("あとから足した「入力欄のそばへ行く」（既定オフ）は、許可を新しく求めず、すでに許可してあるときだけ、同じ許可で入力欄の位置と種類を読みます（欄の中の文字は読みません。`docs/TYPE_FOLLOW.md`）。"))
check("U04 CHANGES_30：機器の節に、同じ許可で読むのは入力欄の位置と種類だけ、と書いてある", doc.contains("同じ許可で読むのは、「入力欄のそばへ行く」をオンにしたときの、入力欄の位置と種類だけです（`docs/TYPE_FOLLOW.md`）。"))
check("U04 CHANGES_30：「送るだけで、読みません」（読み取りが増えたので事実と違う言い方）が残っていない", !doc.contains("送るだけで、読みません"))
for (i, s) in axSentences.enumerated() { check("U04 CHANGES_30 のアクセシビリティの文 \(i + 1)（冒頭・リセット・機器の節）が、完全な 1 文で書いてある", doc.contains(s), "「\(s.prefix(40))…」が無い") }
var docWithoutAx = doc; for s in axSentences { docWithoutAx = docWithoutAx.replacingOccurrences(of: s, with: "") }
check("U04 CHANGES_30 に、固定した 3 つの文のほかに「アクセシビリティ」を書いた文が無い（言い換えの偽の一文を足せない）", !docWithoutAx.contains("アクセシビリティ"), rx("[^。\\n]*アクセシビリティ[^。\\n]*", docWithoutAx).first?.first ?? "")
// U04：コマンドの確認・ページの送信（CHANGES_30 側）
check("U04 CHANGES_30 コマンド節：押したあとは、名前も内容も変えないかぎり確認しない（1 文字でも変えると、また確認する。内容が呼ぶほかのファイルの中身は確かめない）",
      doc.contains("押したあとは、名前も内容も変えないかぎり、次から確認しません（名前と内容を合わせた印で見分けます。1 文字でも変えると、また確認します）。内容が呼ぶほかのファイルの中身は、確かめません。"))
check("U04 CHANGES_30 コマンド節：「設定を初期値に戻す」と、許可の記録も消える", doc.contains("「設定を初期値に戻す」と、許可の記録も消えます（また 1 本ずつ確認します）。"))
check("U04 CHANGES_30 ネットの節：ページの住所は、ブラウザで開くだけ。通信するのはブラウザで、Deskpet は何も送らない", doc.contains("「よく使うもの」のページの住所（url）は、既定のブラウザで開くだけです。通信するのはブラウザで、Deskpet は何も送りません。"))

// ---- L5：案 14 の「出さない」条件が、実装（預かりの確かめ直し）と同じ数だけ書かれている ----
let row14 = rows.first { $0.n == 14 }?.cells[1] ?? ""
if sources.contains("idle > 600") { check("L5 案 14：席を離れる条件は「10 分以上席を離れて、作業の時間が 0 から数え直されたとき」（実装 idle > 600）", row14.contains("10 分以上席を離れて、作業の時間が 0 から数え直されたとき")) }
check("L5 案 14：出さない条件 4 つ（今日は言わない・目の休憩を切る・日が変わる・席を離れる）が書かれている", ["今日はもう休憩を言わない」を選んだとき", "目の休憩を切ったとき", "日が変わったとき", "席を離れて"].allSatisfy { row14.contains($0) })

// ---- P8：利用者向けの文に、内部の言い方を残さない（X5 で画面から消した「描く」と同じ） ----
for w in ["タイマー", "コマにして", "判定用", "描くたび", "キャッシュ", "プロセス", "ダイジェスト"] {
    check("P8 文書に内部の言い方「\(w)」が無い", !doc.contains(w))
}

// ---- 入力欄のそばへ行く（docs/TYPE_FOLLOW.md）：既定・切り替える場所・読むものの言い方 ----
do {
    let tfURL = URL(fileURLWithPath: "docs/TYPE_FOLLOW.md")
    let tfDoc = (try? String(contentsOf: tfURL, encoding: .utf8)) ?? ""
    check("入力欄のそばへ行くの文書（docs/TYPE_FOLLOW.md）を読めた", !tfDoc.isEmpty)
    let trows: [[String]] = tfDoc.components(separatedBy: "\n").compactMap { line in
        guard line.hasPrefix("|") else { return nil }
        let cells = line.split(separator: "|", omittingEmptySubsequences: false).dropFirst().dropLast().map { $0.trimmingCharacters(in: .whitespaces) }
        return cells.count == 4 && cells.contains { $0.contains("<!--spec:") } ? Array(cells) : nil
    }
    for key in typeDocKeys.sorted() {
        let hits = trows.filter { $0.contains { $0.contains("<!--spec:\(key)=") } }
        check("入力欄の文書：設定 \(key) が表に 1 行ある", hits.count == 1)
        guard let hit = hits.first, let actual = defaults[key] as? Bool else { check("入力欄の文書：\(key) は真偽の設定", false); continue }
        let cell = hit[3], value = actual ? "true" : "false"
        let visible = marker.stringByReplacingMatches(in: cell, range: NSRange(location: 0, length: (cell as NSString).length), withTemplate: "")
        check("入力欄の文書：\(key) の既定は \(value)（設定の一覧と同じ）", cell.contains("<!--spec:\(key)=\(value)-->"))
        check("入力欄の文書：\(key) の「既定」の言葉が \(actual ? "オン" : "オフ") と合う（\(visible)）", actual ? (visible.contains("オン") && !visible.contains("オフ")) : (visible.contains("オフ") && !visible.contains("オン")))
        let place = hit[2]
        check("入力欄の文書：\(key) の切り替える場所が、設定のページ名「動き・おしゃべり」で始まる", place.hasPrefix("動き・おしゃべり"))
        for name in place.components(separatedBy: "「").dropFirst().map({ $0.components(separatedBy: "」").first! }) where !name.isEmpty {
            check("入力欄の文書：「\(name)」は、画面の文字（引用符で囲んだ文字列）としてソースにある", sources.contains("\"\(name)\""))
        }
    }
    check("入力欄の文書：欄の中の文字は読まない・この機能では許可を求めない・パスワードの欄では読まない、と書いてある",
          tfDoc.contains("欄の中の文字や、選んでいる文字は読みません") && tfDoc.contains("許可は、この機能では求めません") && tfDoc.contains("パスワードの欄にいるとき"))
}

// ---- 自動アップデート（docs/AUTO_UPDATE.md）：既定・切り替える場所・SHA-256 検証・通信先 ----
do {
    let upURL = URL(fileURLWithPath: "docs/AUTO_UPDATE.md")
    let upDoc = (try? String(contentsOf: upURL, encoding: .utf8)) ?? ""
    check("自動アップデートの文書（docs/AUTO_UPDATE.md）を読めた", !upDoc.isEmpty)
    let urows: [[String]] = upDoc.components(separatedBy: "\n").compactMap { line in
        guard line.hasPrefix("|") else { return nil }
        let cells = line.split(separator: "|", omittingEmptySubsequences: false).dropFirst().dropLast().map { $0.trimmingCharacters(in: .whitespaces) }
        return cells.count == 4 && cells.contains { $0.contains("<!--spec:") } ? Array(cells) : nil
    }
    for key in updateDocKeys.sorted() {
        let hits = urows.filter { $0.contains { $0.contains("<!--spec:\(key)=") } }
        check("自動アップデート文書：設定 \(key) が表に 1 行ある", hits.count == 1)
        guard let hit = hits.first, let actual = defaults[key] as? Bool else { check("自動アップデート文書：\(key) は真偽の設定", false); continue }
        let cell = hit[3], value = actual ? "true" : "false"
        let visible = marker.stringByReplacingMatches(in: cell, range: NSRange(location: 0, length: (cell as NSString).length), withTemplate: "")
        check("自動アップデート文書：\(key) の既定は \(value)（設定の一覧と同じ）", cell.contains("<!--spec:\(key)=\(value)-->"))
        check("自動アップデート文書：\(key) の「既定」の言葉が \(actual ? "オン" : "オフ") と合う（\(visible)）", actual ? (visible.contains("オン") && !visible.contains("オフ")) : (visible.contains("オフ") && !visible.contains("オン")))
        let place = hit[2]
        check("自動アップデート文書：\(key) の切り替える場所が、設定のページ名「一般」で始まる", place.hasPrefix("一般"))
        for name in place.components(separatedBy: "「").dropFirst().map({ $0.components(separatedBy: "」").first! }) where !name.isEmpty {
            check("自動アップデート文書：「\(name)」は画面の文字としてソースにある", sources.contains("\"\(name)\""))
        }
    }
    check("自動アップデート文書：SHA-256 検証・https 限定・個人情報不送信が書かれている",
          upDoc.contains("SHA256SUMS.txt") && upDoc.contains("https") && upDoc.contains("個人情報は送りません"))
}

// ---- クロックアクション（docs/CLOCK_ACTION.md）：既定・切り替える場所・許可の言い方 ----
if CommandLine.arguments.count > 3 {
    guard let clock = try? String(contentsOfFile: CommandLine.arguments[3], encoding: .utf8) else { print("NG クロックアクションの文書を読めない", CommandLine.arguments[3]); exit(1) }
    let crow: [[String]] = clock.components(separatedBy: "\n").compactMap { line in
        guard line.hasPrefix("|") else { return nil }
        let cells = line.split(separator: "|", omittingEmptySubsequences: false).dropFirst().dropLast().map { $0.trimmingCharacters(in: .whitespaces) }
        return cells.count == 4 && cells.contains { $0.contains("<!--spec:") } ? Array(cells) : nil
    }
    for key in otherDocKeys.sorted() {
        let hit = crow.first { $0.contains { $0.contains("<!--spec:\(key)=") } }
        check("クロック文書：設定 \(key) が表に 1 行ある", hit != nil && crow.filter { $0.contains { $0.contains("<!--spec:\(key)=") } }.count == 1)
        guard let hit, let actual = defaults[key] as? Bool else { check("クロック文書：\(key) は真偽の設定", false); continue }
        let cell = hit[3], value = actual ? "true" : "false"
        let visible = marker.stringByReplacingMatches(in: cell, range: NSRange(location: 0, length: (cell as NSString).length), withTemplate: "")
        check("クロック文書：\(key) の既定は \(value)（設定の一覧と同じ）", cell.contains("<!--spec:\(key)=\(value)-->"))
        check("クロック文書：\(key) の「既定」の言葉が \(actual ? "オン" : "オフ") と合う（\(visible)）", actual ? (visible.contains("オン") && !visible.contains("オフ")) : (visible.contains("オフ") && !visible.contains("オン")))
        let place = hit[2]
        check("クロック文書：\(key) の切り替える場所が、設定のページ名で始まる", place.hasPrefix("クロックアクション"))
        for name in place.components(separatedBy: "「").dropFirst().map({ $0.components(separatedBy: "」").first! }) where !name.isEmpty {
            check("クロック文書：「\(name)」は、画面の文字（引用符で囲んだ文字列）としてソースにある（コメントだけでは通さない）", sources.contains("\"\(name)\""))
        }
    }
    check("クロック文書：設定画面のページ名「クロックアクション」がソースにある", sources.contains("\"クロックアクション\""))
    let cl = clock.components(separatedBy: "\n")
    let logic = srcFile("ClockLogic.swift"), clockSrc = srcFile("Clock.swift"), studioClockSrc = srcFile("StudioClock.swift")
    check("T10 突き合わせるソース（ClockLogic.swift・Clock.swift・StudioClock.swift）を読めた", !logic.isEmpty && !clockSrc.isEmpty && !studioClockSrc.isEmpty)
    // 完全な 1 文で固定する（部分の語だけでは、書き換えがすり抜ける）
    var pinnedSentences: [String] = []      // 固定した文の一覧（下の「安全の語を含む行は、固定した文の中にある」確認で使う）
    func pinned(_ name: String, _ sentence: String) { pinnedSentences.append(sentence); check("クロック文書（1 文で固定）：\(name)", clock.contains(sentence), "「\(sentence.prefix(46))…」が文書に無い") }

    // ---- 許可の言い方 ----
    check("クロック文書：アクセシビリティの許可を求めること・キーを送るだけで読まないこと・キー操作だけであることが書かれている",
          clock.contains("アクセシビリティ") && clock.contains("キーを送るだけ") && clock.contains("読みません") && cl.contains { $0.contains("キー操作") && $0.contains("を使うとき（または設定ページで「許可を求める…」を押したとき）だけです") })
    pinned("新しい許可を求めるのは、キー操作を使うとき（または設定ページで「許可を求める…」を押したとき）だけ（K06）", "新しい許可を求めるのは、キー操作（コピー・貼り付けなど）を使うとき（または設定ページで「許可を求める…」を押したとき）だけです。")
    check("クロック文書：「初めて使うとき」と書かない（説明は起動のたびの最初の 1 回。K06）", !clock.contains("初めて使うとき"))
    pinned("説明は、起動してから最初の 1 回だけ。その回は、キーは送られない", "説明は、起動してから最初の 1 回だけです。**その回は、キーは送られません**")
    check("T10 「起動してから最初の 1 回」は、実装（メモリ上の explained。ファイルや設定に残さない）と合う", clockSrc.contains("private var explained = false") && clockSrc.contains("if !explained {") && !sources.contains("\"explained\""))
    check("クロック文書：アクセシビリティは強い許可であること・許可しなくても、ほかの種類は使えることが書かれている", clock.contains("この許可は強いものです") && clock.contains("乗っ取られた") && clock.contains("ほかの種類（アプリ・フォルダ・ページ・コマンド）だけをお使いください"))
    check("U15 助言の言い方：文書は、画面（許可の説明）と同じ「ほかの種類（アプリ・フォルダ・ページ・コマンド）だけをお使いください」。「ほかの 4 種類」と言わない", clockSrc.contains("許可せずに、ほかの種類（アプリ・フォルダ・ページ・コマンド）だけをお使いください") && !clock.contains("ほかの 4 種類"))
    check("クロック文書：許可を求めない種類（アプリ・フォルダ・ページ）と、コマンドの確認が書かれている", clock.contains("許可は要りません") && clock.contains("実行の前に") && clock.contains("全文"))
    check("クロック文書：マイク・カメラ・画面収録・入力監視は求めない、と書かれている", clock.contains("マイク・カメラ・画面収録・入力監視の許可は、求めません"))
    check("クロック文書：メニューが「離したとき」に出ること・Control クリックのことが書かれている", clock.contains("離したとき") && clock.contains("Control を押しながらクリック"))
    check("クロック文書：ネットは、Deskpet 自身は通信しない・ブラウザとコマンドは別、と範囲つきで書かれている（K03）", clock.contains("Deskpet 自身は通信しません（ページを開くときはブラウザが、コマンドは中身しだいで通信します）"))
    check("クロック文書：実機で確かめていないことを「未確認」と書いている", clock.contains("未確認") && clock.contains("実機での確認はまだです"))
    // 内部の言い方・開発の言い方・やさしくない言い方を残さない（W07）
    for w in ["タイマー", "コマにして", "判定用", "描くたび", "キャッシュ", "プロセス", "ダイジェスト", "あなた", "描画", "描く", "fps", "hook", "ポイント", "ラベル", "走ります", "走る", "走り", "取りこぼし", "物理キー", "シェル"] {
        check("クロック文書：内部の言い方・やさしくない言い方「\(w)」が無い", !clock.contains(w))
    }
    // ソースの実際と食い違わない：実行する・キーを送る・読む道が文書に書かれている
    if sources.contains("CGEvent(keyboardEventSource") { check("クロック文書：ソースにキーを送る所がある → 文書に「キー操作」の節がある", clock.contains("## キー操作とアクセシビリティの許可")) }

    // ---- T12：Control クリックは「押した瞬間」。文書の 1 文と、実装の形（rightMouseDown で、すぐメニュー）に結ぶ ----
    pinned("Control を押しながらクリックしたときは、これまでどおり押した瞬間に出る（T12）", "**Control を押しながらクリックしたときは、これまでどおり押した瞬間に出ます。**")
    pinned("オンにしている間、メニューが出るのは「離したとき」", "オンにしている間は、メニューが出るのは「離したとき」です。")
    check("T12 実装：Control を押しているときは、右ボタンを押した瞬間（rightMouseDown）にメニューを出す", rx("guard clockEnabled\\?\\(\\) == true, !e\\.modifierFlags\\.contains\\(\\.control\\)[^\\n]*else \\{\\s*\\n\\s*if let m = menuProvider\\?\\(\\) \\{ NSMenu\\.popUpContextMenu", sources).count == 1)
    check("T12 実装：クロックがオンのときのメニューは、離したとき（rightMouseUp で onClockUp が .menu を返したとき）に出す", rx("if onClockUp\\?\\(clockPointer\\(e\\)\\) == \\.menu, let m = menuProvider\\?\\(\\) \\{ m\\.popUp\\(", sources).count == 1)

    // ---- T10：キーの書き方を、実装（ClockLogic.swift の表・別名・修飾キー名）と突き合わせる ----
    func names(_ s: String) -> [String] { rx("\\(\"([a-z0-9]+)\"", s).map { $0[1] } }
    let tableText = between(logic, "private static let table", "private static let alias")
    let letterNames = names(between(tableText, "let letters", "let digits")), digitNames = names(between(tableText, "let digits", "for (k, c) in letters"))
    let editingNames = rx("for \\(k, c\\) in \\[([^\\]]*)\\] as \\[\\(String, UInt16\\)\\] \\{ t\\[k\\] = \\(c, \\.editing\\) \\}", tableText).first.map { names($0[1]) } ?? []
    let plainNames = rx("for \\(k, c\\) in \\[([^\\]]*)\\] as \\[\\(String, UInt16\\)\\] \\{ t\\[k\\] = \\(c, \\.plain\\) \\}", tableText).first.map { names($0[1]) } ?? []
    let fCount = rx("let fkeys: \\[UInt16\\] = \\[([^\\]]*)\\]", tableText).first.map { rx("\\d+", $0[1]).count } ?? 0
    let srcAlias: [String: String] = {
        var d: [String: String] = [:]
        for m in rx("private static let alias: \\[String: String\\] = \\[([^\\]]*)\\]", logic) { for p in rx("\"([a-z]+)\": \"([a-z]+)\"", m[1]) { d[p[1]] = p[2] } }
        return d
    }()
    var modOf: [String: String] = [:]      // 修飾キーの名前（cmd・command…）→ cmd・ctrl・opt・shift
    for m in rx("case ((?:\"[a-z]+\"(?:, )?)+): guard !(cmd|ctrl|opt|shift)", logic) { for n in rx("\"([a-z]+)\"", m[1]) { modOf[n[1]] = m[2] } }
    check("T10 実装のキー表を読めた（英字 26・数字 10・Return 系 4・操作キー 9・F キー 20・別名 7・修飾キーの名前 8）",
          letterNames.count == 26 && digitNames.count == 10 && editingNames.count == 4 && plainNames.count == 9 && fCount == 20 && srcAlias.count == 7 && modOf.count == 8,
          "\(letterNames.count)/\(digitNames.count)/\(editingNames.count)/\(plainNames.count)/\(fCount)/\(srcAlias.count)/\(modOf.count)")
    check("T10 実装：Space は英字・数字と同じ扱い（⌘ か ⌃ が要る）", logic.contains("t[\"space\"] = (49, .printable)"))
    check("T10 実装の規則：英字・数字・Space は ⌘ か ⌃ が要る／Return 系は ⌘⌃⌥ のどれかが要る／操作キーは単独でもよい",
          logic.contains("case .printable: if !(cmd || ctrl) {") && logic.contains("case .editing: if !(cmd || ctrl || opt) {") && logic.contains("case .plain: break"))
    func docKind(_ key: String) -> String? {
        if letterNames.contains(key) || digitNames.contains(key) || key == "space" { return "printable" }
        if editingNames.contains(key) { return "editing" }
        if plainNames.contains(key) || (key.hasPrefix("f") && Int(key.dropFirst()).map { (1...max(fCount, 1)).contains($0) } == true) { return "plain" }
        return nil
    }
    func accepts(_ s: String) -> Bool {      // 実装の ClockKey.analyze と同じ決まりを、ソースから読んだ表で引き直したもの
        let parts = s.split(separator: "+", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        guard !parts.isEmpty, !parts.contains(where: { $0.isEmpty }) else { return false }
        var mods = Set<String>(); var key: String?
        for p in parts {
            if let m = modOf[p] { guard !mods.contains(m) else { return false }; mods.insert(m) }
            else { let n = srcAlias[p] ?? p; guard key == nil, docKind(n) != nil else { return false }; key = n }
        }
        guard let key, let kind = docKind(key) else { return false }
        switch kind {
        case "printable": return mods.contains("cmd") || mods.contains("ctrl")
        case "editing": return mods.contains("cmd") || mods.contains("ctrl") || mods.contains("opt")
        default: return true
        }
    }
    check("T10 引き直しの道具が働く（cmd+c・shift+cmd+z・left は通り、opt+c・shift+return・return・cmd+cmd+c は通らない）",
          accepts("cmd+c") && accepts("shift+cmd+z") && accepts("left") && !accepts("opt+c") && !accepts("shift+return") && !accepts("return") && !accepts("cmd+cmd+c"))
    // 文書の例：種類ごとの箇条書きにある `…` が、書き方として成り立ち、その種類のキーである
    var allExamples: [String] = []
    for (prefix, kind) in [("  - 英字・数字・Space：", "printable"), ("  - Return・Tab・", "editing"), ("  - 矢印・Home/End", "plain")] {
        let line = cl.first { $0.hasPrefix(prefix) } ?? ""
        let ex = ticks(line)
        allExamples += ex
        check("T10 文書の例（\(kind)）が 1 つ以上あり、全部が書き方として成り立つ：\(ex)", !ex.isEmpty && ex.allSatisfy { accepts($0) }, "\(ex.filter { !accepts($0) })")
        check("T10 文書の例（\(kind)）が、その種類のキーである", ex.allSatisfy { e in e.split(separator: "+").last.map { docKind(srcAlias[String($0)] ?? String($0)) == kind } ?? false })
    }
    check("T10 文書のキーの例が 8 個以上ある（cmd+c・shift+cmd+z・ctrl+a・cmd+return・opt+delete・left・shift+right・f5 など）", allExamples.count >= 8, "\(allExamples)")
    // 書き方の一覧（「書き方は、…」の行）が、実装の修飾キー名・キー名と同じ
    let writeTokens = Set(ticks(cl.first { $0.hasPrefix("- 書き方は、") } ?? ""))
    let docKeyNames = writeTokens.subtracting(Set(modOf.keys)).subtracting(["+", "f1", "f\(fCount)"])
    check("T10 文書の修飾キーの名前（cmd command ctrl control opt option alt shift）が、実装と同じ", Set(modOf.keys).isSubset(of: writeTokens), "足りない: \(Set(modOf.keys).subtracting(writeTokens).sorted())")
    check("T10 文書のキー名の一覧が、実装の表（Return 系・操作キー・space）と同じ、f1〜f\(fCount) も書いてある", docKeyNames == Set(editingNames + plainNames + ["space"]) && writeTokens.contains("f1") && writeTokens.contains("f\(fCount)"),
          "文書だけ: \(docKeyNames.subtracting(Set(editingNames + plainNames + ["space"])).sorted()) ／ 実装だけ: \(Set(editingNames + plainNames + ["space"]).subtracting(docKeyNames).sorted())")
    // 別名の表（K02）：実装の alias と同じ組
    var docAlias: [String: String] = [:]; var docAliasRows = 0
    for l in cl { let t = l.trimmingCharacters(in: .whitespaces); guard t.hasPrefix("|") else { continue }
        let cells = t.split(separator: "|", omittingEmptySubsequences: true).map { $0.trimmingCharacters(in: .whitespaces) }
        guard cells.count == 2, cells[0].hasPrefix("`"), cells[1].hasPrefix("`") else { continue }
        docAlias[cells[0].replacingOccurrences(of: "`", with: "")] = cells[1].replacingOccurrences(of: "`", with: ""); docAliasRows += 1 }
    check("T10 別名の表（escape・backspace・del・fdelete・pgup・pgdn・pgdown）が、実装の別名と同じ組", docAlias == srcAlias && docAliasRows == srcAlias.count, "文書 \(docAlias) ／ 実装 \(srcAlias)")
    // キー操作の 3 通り：完全な 1 文で固定（T10）
    pinned("キー操作の 3 通り（1）英字・数字・Space は ⌘（cmd）か ⌃（ctrl）を含む組み合わせだけ", "英字・数字・Space：⌘（cmd）か ⌃（ctrl）を含む組み合わせだけ。")
    pinned("キー操作の 3 通り（2）Return・Tab・Delete・ForwardDelete は ⌘（cmd）・⌃（ctrl）・⌥（opt）のどれか 1 つを含む組み合わせだけ", "Return・Tab・Delete・ForwardDelete：⌘（cmd）・⌃（ctrl）・⌥（opt）のどれか 1 つを含む組み合わせだけ。")
    pinned("キー操作の 3 通り（3）操作キーは単独でも送れる（F1〜F\(fCount)）", "矢印・Home/End・PageUp/PageDown・Esc・F1〜F\(fCount) の操作キー：単独でも、Shift などを付けても送れます。")
    pinned("⌥ や Shift だけを付けたものは送れない（英字・数字・Space）", "⌥ や Shift だけを付けたものは、記号や大文字が入力されてしまうので、送れません。")
    pinned("Return などの単独や Shift だけは送れない", "単独や Shift だけは送れません。")
    pinned("ターミナルでは ⌃M・⌃J・⌃I・⌃H が単独のキーと同じ働きをすることがある（R01）", "ターミナルでは、⌃M・⌃J（Return と同じ働き）・⌃I（Tab）・⌃H（Delete）が、単独のキーと同じ働きをすることがあります")
    // 英字・数字のキー配列（S-01）：文書の文と、送れなかったときの吹き出しの文字が、実装と同じ
    pinned("キー配列：見つからなければ送らず、吹き出しで知らせる（S-01）", "探しても見つからなければ、キーは送らず、吹き出しで「キーを送れませんでした（いまのキー配列で、そのキーが見つからないことがあります）」と知らせます。")
    pinned("キー配列：矢印・Space・Return・Esc・F キーは配列に関係なく同じキーの位置", "矢印・Space・Return・Esc・F キーは、配列に関係なく、同じキーの位置を送ります。")
    pinned("U13 キー配列：QWERTY・ABC は表の番号のまま（ABC は機械の試験で確認済み。JIS のキーボードの ABC は未確認）", "QWERTY・ABC では、これまでどおり、QWERTY と同じ位置のキーを送ります（ABC は機械の試験で確かめました。JIS のキーボードの ABC は、**未確認**です）。")
    pinned("D02 キー配列：英字・数字は、いま使っている英字入力のキー配列で、その文字が出るキーを探して送る（どの配列でも QWERTY の位置、ではない）", "英字・数字のキーは、いま使っている英字入力のキー配列で、その文字が出るキーを探して送ります。")
    pinned("D11 キー配列：機械の試験で確かめた配列の範囲（すべての配列、ではない）と、実機は未確認", "英字・数字のキーの探し方は、US・Dvorak・French・German・Colemak・Dvorak-QWERTY ⌘・ABC の配列のデータを使った機械の試験で確かめました。実機で本物のキーを Dvorak・AZERTY で送って確かめたことはありません（**未確認**）。")
    pinned("今回の変更 1 キー配列：前に出ているアプリが別の配列のとき、その配列の ⌘ の表でも同じ文字になることを確かめ、食い違えば送らない", "前に出ているアプリが、ロシア語などの別の配列を使っているときは、その配列の ⌘ の表でも同じ文字になることを確かめます。食い違うときは、別のキーを送ってしまうおそれがあるので、キーは送らず、同じ吹き出しで知らせます。")
    pinned("今回の変更 1 制限：ロシア語などと両方入れたとき、食い違うキーは送らない（フランス語なら A・Z・Q・W・M）。実機は未確認", "前に出ているアプリが、ロシア語などの別の配列を使っていて、いま使っている英字入力の配列と、その文字の出るキーが食い違うときは、キーを送らず、吹き出しで「キーを送れませんでした」と知らせます。たとえば、フランス語（AZERTY）とロシア語を両方入れていると、A・Z・Q・W・M は送れないことがあります。実機で本物のキーを送って確かめたことはありません（**未確認**）。")
    pinned("今回の変更 1 制限：フランス語の配列などでは、数字（⇧ を押さずに出ないもの）は送れない", "フランス語の配列などでは、数字（⇧ を押さずに出ないもの）は送れません。")
    // 文書の配列の言い切りは、機械の試験（tools/test_clock.swift）が実際に使っている配列と同じ（試験より広く言わない）
    let layoutTest = (try? String(contentsOf: URL(fileURLWithPath: docPath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("tools/test_clock.swift"), encoding: .utf8)) ?? ""
    check("U13 機械の試験（tools/test_clock.swift）を読めた", !layoutTest.isEmpty)
    for (doc2, id) in [("US", "US"), ("Dvorak", "Dvorak"), ("French", "French"), ("German", "German"), ("Colemak", "Colemak"), ("Dvorak-QWERTY ⌘", "DVORAK-QWERTYCMD"), ("ABC", "ABC")] {
        check("U13 文書が「機械の試験で確かめた」と書く配列「\(doc2)」を、機械の試験（test_clock.swift）が実際に使っている", clock.contains(doc2) && layoutTest.contains("com.apple.keylayout.\(id)\""))
    }
    check("今回の変更 1 実装：前に出ているアプリの配列（currentLayoutData）が ASCII の配列と違うとき、その配列の ⌘ の表で同じ文字になるか確かめ、違えば nil（送らない）",
          logic.contains("if let cur = currentLayoutData(), cur != data {") && logic.contains("guard character(code: code, layoutData: cur, keyboardType: keyboardType, command: true) == c.key else { return nil }")
          && logic.contains("static func frontLayoutData() -> Data?") && logic.contains("TISCopyCurrentKeyboardLayoutInputSource()"))
    check("T10 実装：送れなかったときの吹き出しの文字が、文書の「」の中と同じ", clockSrc.contains("キーを送れませんでした（いまのキー配列で、そのキーが見つからないことがあります）"))
    check("T10 実装：英字・数字（1 文字）だけ配列から引き、それ以外は表の番号のまま、見つからなければ送らない（guard c.key.count == 1 else { return c.code }／resolve が nil なら nil）",
          logic.contains("guard c.key.count == 1 else { return c.code }") && logic.contains("let code = resolve(defaultCode: c.code, key: c.key, command: c.cmd, layoutData: data, keyboardType: keyboardType),")
          && logic.contains("confirms(code, c, in: data, keyboardType: keyboardType) else { return nil }"))
    pinned("R3-01 制限：⌃ だけの英字は、いま使っている配列の ⌃ の表でも同じ制御文字になるときだけ送る。⌃ の表を読む向きは未確認", "⌃ だけ（⌘ なし）の英字は、いま使っている英字入力の配列の ⌃ の表でも、同じ制御文字（⌃A〜⌃Z）になるときだけ送ります。")
    pinned("R4-02 制限：前に出ているアプリが別の配列のときは、その配列の ⌃ の表でも確かめ、キーを何も押さずに打って別の英字（a〜z）になる番号は送らない", "その配列で、キーを何も押さずに打つと別の英字（a〜z）になる番号は送りません。")
    pinned("Y05 制限：⇧・⌥ が付いていても、⌃ だけのときと同じ ⌃ の表で確かめる", "⇧ や ⌥ が付いていても、同じ ⌃ の表で確かめます。")
    check("R4-02 実装：前にいる配列の修飾なしの表で別の英小文字になる番号は送らない（plain != c.key・0x61〜0x7A）", logic.contains("plain != c.key, plain.unicodeScalars.count == 1, let u = plain.unicodeScalars.first, u.value >= 0x61, u.value <= 0x7A { return nil }"))
    check("R4-01 実装：「ふつうのファイルか」「ファイルの大きさ」は、URL の値の resourceValues（答えを使い回す）でなく、attributesOfItem（呼ぶたびに調べる）で見る",
          logic.contains("attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType == .typeRegular") && logic.contains("attributesOfItem(atPath: url.path))?[.size] as? NSNumber")
          && !logic.contains("resourceValues(forKeys: [.isRegularFileKey])") && !logic.contains("resourceValues(forKeys: [.fileSizeKey])"))
    pinned("R3-01 制限：⌃ の表の並びが違う配列（Dvorak - QWERTY ⌘ など）では、⌃ だけの英字は送れない。⌘ と一緒・⌃ と数字は、これまでどおり", "⌘ と一緒の組み合わせ（⌃⌘C など）と、⌃ と数字の組み合わせは、これまでどおりです。macOS が実際にどちらの表を読むかは、実機で確かめていません（**未確認**）。")
    pinned("R3-05 制限：前に出ているアプリの配列が取れないときは、確かめを足さず、ASCII の配列だけで送る", "前に出ているアプリの配列が取れないときは、この確かめはせず、いま使っている英字入力の配列だけで送ります。")
    check("R3-01 実装：⌃ だけの英字は、制御文字（controlLetter）を、⌃ の表（control: true）で確かめる。前にいる配列も、⌃ だけの英字は ⌃ の表で確かめる",
          logic.contains("static func controlLetter(_ c: ClockChord) -> String?") && logic.contains("command: false, control: true) == cc")
          && logic.contains("guard confirms(code, c, in: cur, keyboardType: keyboardType) else { return nil }") && logic.contains("UInt32(controlKey >> 8) & 0xFF"))
    check("R3-05 実装：sendCode・events の currentLayoutData は必須の引数（既定値で黙って確かめが外れない）", !logic.contains("currentLayoutData: () -> Data? = {"))
    // 前にいるのが Deskpet 自身のとき（S-04）／コマンドの確認のあと
    pinned("前にいるのが Deskpet 自身なら、キーは送らず吹き出しで知らせる（S-04）", "吹き出しで「Deskpet が前に出ているので送りませんでした」と知らせます。")
    check("T10 実装：キーを送る直前に、前にいるのが自分なら送らない（selfIsFront）。文書の「」の中と同じ文字（「前に出ている」「前に出して」にそろえた）", clockSrc.contains("if self.selfIsFront() { self.notice(\"「\\(e.name)」のキーは、Deskpet が前に出ているので送りませんでした。ほかのアプリを前に出して、もう一度どうぞ。"))
    check("T10 実装：確認の画面・許可の説明のあとで、前に使っていたアプリへ戻す（restoreApp(front)）。コマンドの経路と許可の説明の 2 か所", clockSrc.components(separatedBy: "restoreApp(front)").count - 1 >= 2 && between(clockSrc, "case \"script\":", "default: app?.launcher.run(e)").contains("restoreApp(front)"))
    pinned("コマンドの確認のあと、前に使っていたアプリへ戻す（未確認）", "確認の画面を閉じたら、前に使っていたアプリへ戻します（この戻る動きは、実機では未確認）")

    // ---- T10：数字（文書の数字を、ソースの定数から読んで比べる） ----
    let scriptLimitV = rx("scriptLimit = (\\d+)", srcFile("Launcher.swift")).first?[1] ?? "?"
    check("T10 コマンドの文字数の上限（Launcher.scriptLimit = \(scriptLimitV)）が、文書の「（\(scriptLimitV) 文字まで）」と同じ", scriptLimitV != "?" && clock.contains("（\(scriptLimitV) 文字まで）"))
    check("T10 実装：クロックのコマンドの上限も、同じ scriptLimit（検証は LauncherLogic を通す）", logic.contains("t.count > LauncherLogic.scriptLimit"))
    let noticeSecs = rx("static let noticeInterval: TimeInterval = (\\d+)", logic).first.flatMap { Int($0[1]) } ?? 0
    check("T10 吹き出しの間隔：実装（ClockLogic.noticeInterval）は \(noticeSecs) 秒（\(noticeSecs / 60) 分）。文書の「\(noticeSecs / 60) 分に 1 回まで」と同じ", noticeSecs > 0 && noticeSecs % 60 == 0 && clock.contains("\(noticeSecs / 60) 分に 1 回まで"))
    check("T10 実装：許可のお知らせも、壊れた一覧のお知らせも、同じ間隔の判定（ClockLogic.noticeDue）を通り、吹き出しを出せたときだけ枠を使う",
          clockSrc.contains("guard ClockLogic.noticeDue(last: lastPermissionNoticeAt, now: now()) else { return }") && clockSrc.contains("lastPermissionNoticeAt = now() }")
          && clockSrc.contains("ClockLogic.noticeDue(last: lastBrokenNoticeAt, now: now()), notice(msg) { lastBrokenNoticeAt = now() }"))
    check("T10 吹き出しは、邪魔しないモード中と、ほかの知らせが上書き禁止で出ている間は出さず、10 分の枠も使わない（実装）／文書は「邪魔しないモード中は出ません」「ほかの知らせが出ている間も出ません」", clockSrc.contains("guard let app, ClockLogic.canNotice(quiet: app.quiet.holding, locked: app.bubble.locked) else { return false }") && clock.contains("邪魔しないモード中は出ません")
          && clock.contains("予定やメモなど、ほかの知らせが出ている間も出ません") && logic.contains("static func canNotice(quiet: Bool, locked: Bool) -> Bool { !quiet && !locked }"))
    let dirList = rx("static let dirIDs = \\[([^\\]]*)\\]", logic).first.map { rx("\"([A-Za-z]+)\"", $0[1]).map { $0[1] } } ?? []
    check("T10 方向の数：実装は \(dirList.count) つ。文書の「\(dirList.count) 個まで置けます」「\(dirList.count) 方向」と同じ", !dirList.isEmpty && clock.contains("\(dirList.count) 個まで置けます") && clock.contains("\(dirList.count) 方向"))
    check("T10 方向の名前（`up` `upRight` …）が、実装の並び（真上から時計回り）と同じ", ticks(cl.first { $0.hasPrefix("- 方向の名前は") } ?? "") == dirList, "\(dirList)")
    let graceV = rx("releaseGrace: TimeInterval = ([0-9.]+)", logic).first?[1] ?? "?"
    check("T10 取りこぼしの待ち：実装は \(graceV) 秒（releaseGrace）。文書の「\(graceV) 秒たっても」「\(graceV) 秒の内に」と同じ", graceV != "?" && clock.contains("\(graceV) 秒たっても") && clock.contains("\(graceV) 秒の内に"))
    pinned("離す合図が届かなかったときは、何も実行しない（実行もメニューも出さない）", "離した合図が \(graceV) 秒たっても届かないときは、届かなかったものとして、ダイヤルを閉じて、何も実行しません。")
    check("T10 退避の名前：実装は clock.broken-日時.json と clock.json.bak。文書にも同じ名前で書いてある", logic.contains("\"clock.broken-") && logic.contains("appendingPathExtension(\"bak\")") && clock.contains("clock.broken-日時.json") && clock.contains("clock.json.bak"))
    check("T10 一覧を消す手順に、clock.json.bak と clock.broken-…（コマンドの中身を含みうる）も消す、と書いてある（K08）", cl.contains { $0.hasPrefix("- 一覧を消すには") && $0.contains("clock.json.bak") && $0.contains("clock.broken-…") && $0.contains("コマンドの中身を含む") })
    check("T10 表示名の上限 12 文字が、実装（ClockLogic.nameLimit）と同じ", clock.contains("12 文字") && sources.contains("static let nameLimit = 12"))
    check("T10 大きさの上限 256 KB が、実装（maxFileSize 256_000）と同じ", clock.contains("256 KB") && sources.contains("static let maxFileSize = 256_000"))
    check("T10 動き出し「10 ほど」が、実装（moveStart 10）と同じ", clock.contains("画面上の長さで 10 ほど") && sources.contains("static let moveStart: CGFloat = 10 "))

    // ---- T10：危険な主張を、完全な 1 文で固定する ----
    pinned("コマンドの行：実行の前に、名前と内容の全文を見せて確認する", "コマンドは、実行の前に、名前と内容の全文（文字数・行数つき）を見せて確認します。")
    pinned("コマンドの節：実行の前に、全文を見せて確認する", "コマンドは、実行の前に、全文を見せて確認します。")
    pinned("許可の記録は「よく使うもの」とは別（S-15。表）", "許可の記録は「よく使うもの」とは別なので、「よく使うもの」で許可したコマンドも、クロックアクションでは、初めに 1 度確認します（クロックアクションで許可したコマンドも、「よく使うもの」のメニューからは、また確認します）。")
    pinned("許可の記録は「よく使うもの」とは別（S-15。節）", "許可の記録は「よく使うもの」とは別なので、「よく使うもの」で許可したコマンドも、クロックアクションでは、初めに 1 度確認します。")
    pinned("中央の小さな円の中で離すと、何も起きない", "**中央の小さな円の中で離すと、何も起きません**（取り消し）。")
    pinned("既定はオフ", "- **既定はオフ**です。オンにしない間は、右クリックはこれまでと変わりません。")
    pinned("設定のリセットでは、macOS のアクセシビリティの許可は変わらない（W08）", "**macOS のアクセシビリティの許可は、設定のリセットでは変わりません**")
    pinned("危ない組み合わせは、例示（止めはしない）", "次のような組み合わせは、保存していない内容を失ったり、ログアウトしたりするおそれがあります。登録はできますが、設定画面に注意が出ます（止めはしません）。")
    pinned("ほかにも危ないものがある", "**ほかにも危ないものがあります。**")
    let dangerPairs: [(doc: String, src: [String])] = [
        ("⌘Q・⌥⌘Q（アプリの終了）", ["case (\"q\", true, _, _, _)"]),
        ("⌘W・⇧⌘W・⌥⌘W（ウィンドウやタブを閉じる）", ["case (\"w\", true, _, _, _)"]),
        ("⌘⌫・⌥⌘⌫（Finder でファイルを削除。", ["case (\"delete\", true, _, _, _)", "case (\"delete\", true, _, true, _)"]),
        ("⇧⌘⌫・⌥⇧⌘⌫（ゴミ箱を空にする。⌥ つきは確認なし）", ["case (\"delete\", true, _, _, true)", "case (\"delete\", true, _, true, true)"]),
        ("⇧⌘Q・⌥⇧⌘Q（ログアウト）", ["case (\"q\", true, _, _, true)"]),
        ("⌃⌘Q（画面ロック）", ["case (\"q\", true, true, _, _)"]),
        ("⌥⌘Esc（強制終了の画面）", ["case (\"esc\", true, _, true, _)"]),
        ("⌃C・⌃D（ターミナルで、処理の中断・入力の終わり。⌃D は、ターミナルの中の画面が閉じることがあります）", ["case (\"c\", false, true, false, _)", "case (\"d\", false, true, false, _)"]),
        ("⌘Return（メールなどで、送信）", ["case (\"return\", true, false, false, false)"]),
    ]
    for pair in dangerPairs {
        pinnedSentences.append(pair.doc)
        check("T10 危ない組み合わせ「\(pair.doc.prefix(14))…」が、文書にあり、実装の danger の形（\(pair.src.count) 個）と対応している（実装を変えたら、文書の例も見直す）",
              clock.contains(pair.doc) && pair.src.allSatisfy { logic.contains($0) }, "文書: \(clock.contains(pair.doc)) ／ 実装の形が無い: \(pair.src.filter { !logic.contains($0) })")
    }
    check("クロック文書：「保存していない内容を失ったり…するものは、登録はできますが、設定画面に注意が出ます」と全部に出るような言い切りが残っていない（K01）", !clock.contains("ログアウトしたりするものは、登録はできますが"))

    // ---- T10：画面の名前が、文書と画面（ソースの文字）で同じ ----
    for name in ["定番のキー", "許可を求める…", "見本を入れる", "この方向に設定", "キー操作の許可", "クロックアクションを設定…", "右ボタンを押したまま 8 方向"] {
        check("T10 画面の名前「\(name)」が、文書にも、画面の文字（引用符で囲んだ文字列）としてソースにもある", clock.contains("「\(name)」") && sources.contains("\"\(name)\""))
    }
    check("W06 メニュー「クロックアクションを設定…」は、押すと設定が開くだけ（✓ を付けない）。文書も「オン・オフは切り替わりません」", !between(clockSrc, "func fillMenu", "@objc func openSettings").contains(".state") && clock.contains("オン・オフは切り替わりません"))
    check("B01 「見本を入れる」は、入れる直前にファイルを読み直し、すでに設定があれば入れない（実装）。文書も同じ", between(studioClockSrc, "func loadSample()", "/// 書いて、読み戻して").contains("ClockStore.read(fileURL)") && between(studioClockSrc, "func loadSample()", "/// 書いて、読み戻して").contains("allSatisfy") && clock.contains("入れる直前に一覧のファイルを読み直し、すでに設定が 1 つでもあれば、何も入れません"))
    check("S-06 clock.json がシンボリックリンクのときは、リンク先に書く（実装 realURL）。文書も同じ", between(logic, "static func write(", "static func realURL").contains("realURL(target)") && clock.contains("リンクごと置き換えず、リンク先に書きます"))
    check("S-12 手で足したメモの欄・同じ方向を 2 回書いた内容は、保存すると消える、と書いてある（書き出しは 名前・種類・中身 の 3 つだけ）", clock.contains("手で足したメモの欄（`note` など）と、同じ方向を 2 回書いた内容は、設定画面で保存すると消えます。") && logic.contains("[\"name\": s.name, \"kind\": s.kind, \"target\": s.target]"))
    check("S-03 コマンド欄は、引用符・ダッシュを自動で曲げない（実装 CommandTextField）。文書も同じ", between(studioClockSrc, "struct CommandTextField", "final class").contains("isAutomaticQuoteSubstitutionEnabled = false") && between(studioClockSrc, "struct CommandTextField", "final class").contains("isAutomaticDashSubstitutionEnabled = false") && clock.contains("自動で別の文字に曲げません"))
    check("K07 向いている方向は、macOS の強調色で光る（実装 controlAccentColor）。文書も「強調色」と書き、「青く」と書かない", clockSrc.contains("NSColor.controlAccentColor") && clock.contains("macOS の強調色で光ります") && !clock.contains("青く"))
    check("K04 「読むもの」：マウスの位置とボタンの状態・一覧のファイル・前に出ていたアプリ（名前は使わない）を書き、「位置だけ」と言い切らない",
          cl.contains { $0.hasPrefix("- **読むもの**") && $0.contains("マウスの位置とボタンの状態") && $0.contains("一覧のファイル（clock.json）") && $0.contains("前に出ていたアプリ") && $0.contains("アプリの名前は使いません") && !$0.contains("位置だけ") })
    // U16：キーを送る直前にも、前に出ているのが Deskpet 自身かを調べる（名前は使わない）。文書の 1 文と、実装（runKey の中の selfIsFront）に結ぶ
    pinned("U16 読むもの：キーを送る直前にも、前に出ているのが Deskpet 自身かを調べる（アプリの名前は使わない）", "キーを送る直前にも、前に出ているのが Deskpet 自身かを調べます（アプリの名前は使いません）。")
    pinned("読むもの：キーを送るときは、キー配列のデータ（いま使っているもの・前に出ているアプリのもの）も調べる", "キーを送るときは、いま使っているキー配列と、前に出ているアプリのキー配列のデータも調べます（どのキーを送るか決めるため）。")
    check("U16 実装：キーを送る直前（runKey の asyncAfter の中）で selfIsFront を調べ、その判定はプロセスの番号の比べだけ（アプリの名前・bundleIdentifier は使わない）",
          between(clockSrc, "func runKey", "private func needPermission").contains("if self.selfIsFront() {") && clockSrc.contains("var selfIsFront: () -> Bool = { NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid() }")
          && !clockSrc.contains("localizedName") && !clockSrc.contains("bundleIdentifier"))
    // 「未確認」の印：実機で確かめていない 1 つずつが、その行に「未確認」と書かれている（外すと赤）
    for (key, label) in [("トラックパッドでは", "トラックパッド"), ("送ったキーに反応しないアプリ", "キーに反応しないアプリ"), ("Dvorak・AZERTY で送って確かめたことはありません", "Dvorak・AZERTY"),
                         ("画面を複数つないでいるとき", "複数ディスプレイ"), ("右ボタンを離したときのメニューの見え方は、実機でまだ見ていません", "メニューの見え方（K05）"),
                         ("許可の案内と、案内のあとで元のアプリへ戻る動きは、実機でまだ見ていません", "許可の案内（K05）"), ("コマンドの確認のあとで、前に使っていたアプリへ戻る動きも", "コマンド確認のあとで戻る動き"),
                         ("の働きは、macOS の一般的な知識で", "⌥⌘⌫・⌥⇧⌘⌫ の働き"), ("ターミナルでは、⌃M・⌃J", "⌃M・⌃J の働き（R01）"), ("スイッチをいったん切って、もう一度入れてください", "許可の手順"),
                         ("簡易な署名のため", "入れ直したあと許可が外れるか"),
                         ("JIS のキーボードの ABC は", "JIS のキーボード（U13）"), ("実機で本物のキーを送って確かめたことはありません", "ロシア語などの別の配列のとき（今回の変更 1）"),
                         ("この置き換えが効くことがあります", "コマンド欄以外の文字の置き換え（R2-04）")] {
        check("T10 「未確認」の印：\(label)", cl.contains { $0.contains(key) && ($0.contains("未確認") || $0.contains("実機での確認はまだです")) }, "「\(key)」の行に「未確認」が無い")
    }
    // まだ直していない・しないこと（事実 12）を、正直に書く
    pinned("制限：方向を切り替えても、入力途中の内容は、その方向の書きかけとして残る（ファイルには書かない。S-07）", "方向を切り替えても、入力の途中の内容は、その方向の書きかけとして残ります（Deskpet を動かしている間だけ。設定画面を閉じても残ります。「この方向に設定」を押すまで、ファイルには書きません。Deskpet を終了すると消えます）。その方向の保存済みの内容が外から書き換わっていたときは、古い書きかけは捨てて、新しい内容を出します。「見本を入れる」を押すと、全部の方向が見本になるので、入力の途中の内容は、どの方向のものも見本に入れ替わります（そのときは、知らせに書きます）。一覧（`clock.json`）が読めない間は、ダイヤルは空に見えますが、入力欄と書きかけは消えません。方向を切り替えても、入力欄には、最後に読めたときの内容が出ます（読めるようになったとき、中身が読めなくなる前と同じなら、そのまま残ります。起動したときから読めなかった場合は、読めるようになったとき、保存済みの内容がある方向では、入力欄が保存済みの内容に入れ替わり、その方向の書きかけは消えます。空の方向の入力は残ります）。読めない間は、入力欄を触らないかぎり「この方向に設定」は押せません（前の内容のまま、1 方向だけの一覧に書き換えてしまうのを防ぐため。その理由は、フォームの下に 1 行出ます）。入力を変えて押すと、その方向だけの一覧になります（読めなかった中身は `clock.broken-…` に残り、知らせにも出ます。保存済みの内容があった方向の書きかけは消えます。空の方向の入力は残ります）。")
    pinned("制限：左ボタンで押している間の右ボタンは、クロックを始めない。右ボタン中の左ボタンは確かめていない（S-11）", "左ボタンでキャラをつかんでいる間（押している間・ドラッグ中）に右ボタンを押したときは、クロックは始まらず、ふつうの右クリックのメニューがすぐ出ます。右ボタンを押している間に左ボタンを押したときの組み合わせは、確かめていません。")
    pinned("制限：clock.json が読めないときは、吹き出しで一言（10 分に 1 回）。ダイヤルの中には理由は出ない（S-13）", "`clock.json` が読めない・一部読めないときは、右ボタンを押した瞬間に、吹き出しで一言出ます（10 分に 1 回まで。邪魔しないモード中は出ません。予定やメモなど、ほかの知らせが出ている間も出ません。出せなかったときは、10 分の枠を使いません）。ダイヤルの中には理由は出ません（くわしくは設定画面に出ます）。")

    // ---- U04：安全に関わる文を、1 文ずつ固定する（D01〜D16。偽や正反対に書き換えると赤になる） ----
    pinned("U04 D01 コマンド：「実行する」を押すと、名前も内容も変えないかぎり、クロックアクションでは、次から確認しない（変えたら、また確認する）", "「実行する」を押すと、名前も内容も変えないかぎり、クロックアクションでは、次から確認しません。")
    pinned("U04 許可の表（アプリ）：許可は要りません", "| アプリを開く | 決めたアプリを開く（`.app`） | 許可は要りません |")
    pinned("U04 許可の表（フォルダ）：許可は要りません", "| フォルダを開く | 決めたフォルダを Finder で開く | 許可は要りません |")
    pinned("U04 D07 許可の表（ページ）：通信するのはブラウザで、Deskpet は何も送らない。許可は要りません", "| ページを開く | `https://` か `http://` で始まる住所を、既定のブラウザで開く。通信するのはブラウザで、Deskpet は何も送りません | 許可は要りません |")
    pinned("U04 許可の表（キー操作）：アクセシビリティの許可が要る", "| キー操作 | いま使っているアプリへ、⌘C などのキーを送る | macOS の「アクセシビリティ」の許可が要ります（下の節） |")
    pinned("U04 D14 許可の使い道：キーを送るだけ。打ったキーも画面の中身も読まない。ほかに使うのは、入力欄のそばへ行く（既定オフ）の、入力欄の位置と種類の読み取りだけ", "- **Deskpet はキーを送るだけです。打ったキーの内容や画面の中身は読みません。** アクセシビリティの許可は、キーを送るほかには、あとから足した「入力欄のそばへ行く」（既定オフ。`docs/TYPE_FOLLOW.md`）をオンにしたとき、フォーカスのある入力欄の位置と種類を読むことだけに使います（欄の中の文字や、ほかの画面の中身は読みません）。")
    // 入力欄のそばへ行く（TypeFollow.swift）だけが、ほかのアプリの入力欄の位置と種類を読む。読む名前の許可リストは tools/test_type_follow.swift が見張る
    let axReadFiles = ((try? FileManager.default.contentsOfDirectory(atPath: srcDir)) ?? []).filter { $0.hasSuffix(".swift") }.sorted().filter { srcFile($0).contains("AXUIElement") }
    check("U04 D14 実装：ほかのアプリを読む道（AXUIElement）は TypeFollow.swift だけ（いま \(axReadFiles)）。キーの横取り（CGEvent.tapCreate）はどこにも無い", axReadFiles == ["TypeFollow.swift"] && !sources.contains("CGEvent.tapCreate"))
    pinned("U04 許可は強い：許可すると、ほかのアプリへキーを送れる／壊れたり乗っ取られたりしたときは影響が広がる／心配なときは、ほかの種類だけ", "- **この許可は強いものです。** 許可すると、Deskpet が、ほかのアプリへキーを送れるようになります。送るのは、ここで設定した組み合わせだけですが、Deskpet が壊れたり乗っ取られたりしたときは、そのぶん影響が広がります。心配なときは、許可せずに、ほかの種類（アプリ・フォルダ・ページ・コマンド）だけをお使いください。")
    pinned("U04 D15 文字そのものは打ち込めない", "送れるのは、次の 3 通りのどれかだけです。文字そのものを打ち込むことはできません。")
    check("U04 D15 実装：文字そのものを送る道（keyboardSetUnicodeString）が、ソースのどこにも無い", !sources.contains("keyboardSetUnicodeString"))
    pinned("U04 D16 許可は、いつでも外せる。外しても、ほかの種類は動く", "許可は、システム設定の「プライバシーとセキュリティ」→「アクセシビリティ」でいつでも外せます。外しても、ほかの種類（アプリ・フォルダ・ページ・コマンド）は動きます。")
    pinned("U04 D04 リセット：スイッチはオフに戻り、「よく使うもの」とクロックアクションのコマンドの許可の記録は消える（また 1 本ずつ確認）。clock.json は消さない", "「設定を初期値に戻す」で、スイッチはオフに戻り、「よく使うもの」とクロックアクションのコマンドの許可の記録は消えます（また 1 本ずつ確認します）。操作の一覧（clock.json）は消しません。")
    pinned("U04 D03 .bak：直前の版を 1 つだけ残す（保存のたびに上書き）", "直前の版は `clock.json.bak` に残します（保存のたびに上書きされるので、残るのは直前の 1 つだけです）。")
    pinned("U04 broken：読めなかった項目が混ざっていたときは、元のファイルを clock.broken-日時.json として、そのまま残す", "読めなかった項目が混ざっていたときは、元のファイルを `clock.broken-日時.json` として、そのまま残します。")
    pinned("U04 D05 既存の動き：頭なで・長押し・左ボタンのドラッグには影響しない", "頭なで・長押し・左ボタンのドラッグ（つかんで動かす）には、影響しません。")
    pinned("U04 D06 止め方：スイッチをオフにすると、右クリックはすぐこれまでと同じになる", "止めるには、「右ボタンを押したまま 8 方向」をオフにします。右クリックは、すぐこれまでと同じになります。")
    pinned("U04 D13 画面のはし：外へ向かう方向の名前は出さない。残りは内側に寄せて出す", "画面のはしでは、はしの外へ向かう方向へはマウスを動かせないので、その方向の名前は出しません。残りの名前は、画面の内側に寄せて、重ならないように出します。キャラを少し内側へ動かすと、8 方向すべてを使えます。")
    // 今回のコードの変更 2：リンク
    pinned("今回の変更 2 リンク：リンクごと置き換えず、リンク先に書く（相対・何段か・フォルダ自身がリンクでも、macOS が指す先）", "`clock.json` が、ほかの場所を指すリンク（シンボリックリンク）のときは、リンクごと置き換えず、リンク先に書きます。リンクが `../dotfiles/clock.json` のような相対の指定でも、リンクが何段か続いていても（たどるのは 8 段までです）、`clock.json` があるフォルダ自身がリンクでも、macOS が指す先に書きます。")
    pinned("今回の変更 2 リンク：リンク先がフォルダのときは、何もせず保存できない（複製や .bak を作らない）", "リンク先がフォルダのときは、何もせず、保存できません（フォルダごとの複製や `clock.json.bak` は作りません）。")
    pinned("今回の変更 2 制限：clock.json がフォルダを指しているときは保存できない。リンクをたどるのは 8 段まで。9 段以上・輪は、リンクを壊さず保存しない", "`clock.json` がフォルダを指しているときは、保存できません。リンクをたどるのは 8 段までです。リンクが 9 段以上続くときや、輪になっているときは、リンクを壊さないよう、何もせず保存できません。")
    check("今回の変更 2 実装：リンクをたどるのは 8 段まで・フォルダ自身がリンクのときは本物の場所に直してから数える・8 段でまだリンクなら何もしない（false）・ふつうのファイルでなければ何もしない（false）",
          logic.contains("while hops < 8,") && logic.contains("u.deletingLastPathComponent().resolvingSymlinksInPath()")
          && logic.contains("if (try? fm.destinationOfSymbolicLink(atPath: url.path)) != nil { return false }") && logic.contains("if fm.fileExists(atPath: url.path), !isRegularFile(url) { return false }")
          && logic.contains("guard isRegularFile(url) else { return false }"))
    // R2-04：コマンド欄は文字の置き換えを切っている／ほかの欄は効くことがある（未確認）
    pinned("R2-04 制限：コマンド欄は文字の置き換えを切っている。ほかの入力欄では効くことがある（未確認）", "コマンドの入力欄は、macOS の文字の置き換え（登録した略語が、打っている途中で別の文字になる機能）を切っています。ほかの入力欄（表示名・キー・アプリ・フォルダ・ページ）では、この置き換えが効くことがあります（**未確認**）。")
    check("R2-04 実装：コマンド欄は、文字の置き換え（isAutomaticTextReplacementEnabled）を切っている。文書の「切っています」と合う", between(studioClockSrc, "struct CommandTextField", "final class").contains("isAutomaticTextReplacementEnabled = false") || studioClockSrc.contains("tv.isAutomaticTextReplacementEnabled = false"))
    // 今回のコードの変更 3：危ない組み合わせの文（文書と実装が同じ言い方）
    check("今回の変更 3 危ない組み合わせ：⌘⌫＝文章を書くアプリでは 1 行を消すことがある・⌃D＝ターミナルの中の画面が閉じることがある。文書と実装（danger）が同じ言い方",
          logic.contains("文章を書くアプリでは 1 行を消すことがあります") && logic.contains("（ターミナルの中の画面が閉じることがあります）")
          && clock.contains("⌘⌫ は、文章を書くアプリでは 1 行を消すことがあります") && clock.contains("⌃D は、ターミナルの中の画面が閉じることがあります"))
    // ---- U04：1 行まるごとの固定（固定した文の「あとに、偽の文を足す」書き換えも赤にする。部分の固定だけでは、足した文がすり抜ける）----
    var pinnedLines: Set<String> = []
    func pinnedLine(_ line: String) { pinnedLines.insert(line); check("クロック文書（1 行まるごとで固定）：\(line.prefix(28))…", cl.contains(line), "この行が文書に無い・書き換えられている") }
    pinnedLine("- **既定はオフ**です。オンにしない間は、右クリックはこれまでと変わりません。")
    pinnedLine("- 新しい許可を求めるのは、キー操作（コピー・貼り付けなど）を使うとき（または設定ページで「許可を求める…」を押したとき）だけです。それ以外の操作は、許可なしで動きます。")
    pinnedLine("- 画面のはしでは、はしの外へ向かう方向へはマウスを動かせないので、その方向の名前は出しません。残りの名前は、画面の内側に寄せて、重ならないように出します。キャラを少し内側へ動かすと、8 方向すべてを使えます。")
    pinnedLine("- 頭なで・長押し・左ボタンのドラッグ（つかんで動かす）には、影響しません。")
    pinnedLine("| コマンドを実行 | 決めたコマンドを実行する（2000 文字まで）。入力欄は、引用符（`'` `\"`）やダッシュ（`-`）を、自動で別の文字に曲げません | コマンドは、実行の前に、名前と内容の全文（文字数・行数つき）を見せて確認します。「実行する」を押すと、名前も内容も変えないかぎり、クロックアクションでは、次から確認しません。許可の記録は「よく使うもの」とは別なので、「よく使うもの」で許可したコマンドも、クロックアクションでは、初めに 1 度確認します（クロックアクションで許可したコマンドも、「よく使うもの」のメニューからは、また確認します）。確認の画面を閉じたら、前に使っていたアプリへ戻します（この戻る動きは、実機では未確認） |")
    pinnedLine("| アプリを開く | 決めたアプリを開く（`.app`） | 許可は要りません |")
    pinnedLine("| フォルダを開く | 決めたフォルダを Finder で開く | 許可は要りません |")
    pinnedLine("| ページを開く | `https://` か `http://` で始まる住所を、既定のブラウザで開く。通信するのはブラウザで、Deskpet は何も送りません | 許可は要りません |")
    pinnedLine("| キー操作 | いま使っているアプリへ、⌘C などのキーを送る | macOS の「アクセシビリティ」の許可が要ります（下の節） |")
    pinnedLine("- 「キー操作」を使うとき、許可がなければ、何を許すのかを説明して、macOS の許可の案内を出します。説明は、起動してから最初の 1 回だけです。**その回は、キーは送られません**（許可したあと、もう一度操作してください）。そのあとは、吹き出しで一言（10 分に 1 回まで。邪魔しないモード中は出ません）か、設定画面の「キー操作の許可」で状態を見られます。")
    pinnedLine("- **Deskpet はキーを送るだけです。打ったキーの内容や画面の中身は読みません。** アクセシビリティの許可は、キーを送るほかには、あとから足した「入力欄のそばへ行く」（既定オフ。`docs/TYPE_FOLLOW.md`）をオンにしたとき、フォーカスのある入力欄の位置と種類を読むことだけに使います（欄の中の文字や、ほかの画面の中身は読みません）。")
    pinnedLine("- **この許可は強いものです。** 許可すると、Deskpet が、ほかのアプリへキーを送れるようになります。送るのは、ここで設定した組み合わせだけですが、Deskpet が壊れたり乗っ取られたりしたときは、そのぶん影響が広がります。心配なときは、許可せずに、ほかの種類（アプリ・フォルダ・ページ・コマンド）だけをお使いください。")
    pinnedLine("- 送れるのは、次の 3 通りのどれかだけです。文字そのものを打ち込むことはできません。")
    pinnedLine("- 英字・数字のキーは、いま使っている英字入力のキー配列で、その文字が出るキーを探して送ります。QWERTY・ABC では、これまでどおり、QWERTY と同じ位置のキーを送ります（ABC は機械の試験で確かめました。JIS のキーボードの ABC は、**未確認**です）。探しても見つからなければ、キーは送らず、吹き出しで「キーを送れませんでした（いまのキー配列で、そのキーが見つからないことがあります）」と知らせます。矢印・Space・Return・Esc・F キーは、配列に関係なく、同じキーの位置を送ります。")
    pinnedLine("- 前に出ているアプリが、ロシア語などの別の配列を使っているときは、その配列の ⌘ の表でも同じ文字になることを確かめます。食い違うときは、別のキーを送ってしまうおそれがあるので、キーは送らず、同じ吹き出しで知らせます。前に出ているアプリの配列が取れないときは、この確かめはせず、いま使っている英字入力の配列だけで送ります。")
    pinnedLine("- ⌃ だけ（⌘ なし）の英字は、いま使っている英字入力の配列の ⌃ の表でも、同じ制御文字（⌃A〜⌃Z）になるときだけ送ります。前に出ているアプリが別の配列のときは、その配列の ⌃ の表でも確かめ、その配列で、キーを何も押さずに打つと別の英字（a〜z）になる番号は送りません。⇧ や ⌥ が付いていても、同じ ⌃ の表で確かめます。「Dvorak - QWERTY ⌘」など、⌃ の表の並びがふつうの表と違う配列では、⌃ だけの英字（⌃C など）は送れず、同じ吹き出しで知らせます。⌘ と一緒の組み合わせ（⌃⌘C など）と、⌃ と数字の組み合わせは、これまでどおりです。macOS が実際にどちらの表を読むかは、実機で確かめていません（**未確認**）。")
    pinnedLine("- 前に出ているアプリの配列が、⌃ の表で制御文字を出さない、または ⌃ を押さずに打つときと並びが違う、ごく一部の配列（Yiddish・Kildin Sami・Polish・Albanian など）のときは、⌃ だけの英字の一部が送れないことがあります。")
    pinnedLine("実機でまだ確かめていないものは、そう書きます。")
    pinnedLine("- 許可は、システム設定の「プライバシーとセキュリティ」→「アクセシビリティ」でいつでも外せます。外しても、ほかの種類（アプリ・フォルダ・ページ・コマンド）は動きます。")
    pinnedLine("- 設定画面で保存するときは、保存する前に、元のファイルを守ります。直前の版は `clock.json.bak` に残します（保存のたびに上書きされるので、残るのは直前の 1 つだけです）。読めなかった項目が混ざっていたときは、元のファイルを `clock.broken-日時.json` として、そのまま残します。")
    pinnedLine("- `clock.json` が、ほかの場所を指すリンク（シンボリックリンク）のときは、リンクごと置き換えず、リンク先に書きます。リンクが `../dotfiles/clock.json` のような相対の指定でも、リンクが何段か続いていても（たどるのは 8 段までです）、`clock.json` があるフォルダ自身がリンクでも、macOS が指す先に書きます。リンク先がフォルダのときは、何もせず、保存できません（フォルダごとの複製や `clock.json.bak` は作りません）。")
    pinnedLine("「設定を初期値に戻す」で、スイッチはオフに戻り、「よく使うもの」とクロックアクションのコマンドの許可の記録は消えます（また 1 本ずつ確認します）。操作の一覧（clock.json）は消しません。**macOS のアクセシビリティの許可は、設定のリセットでは変わりません**（macOS 側のものなので、システム設定で決めたままです）。")
    pinnedLine("- **ネット**：Deskpet 自身は通信しません（ページを開くときはブラウザが、コマンドは中身しだいで通信します）。")
    pinnedLine("- **コマンド**：種類が「コマンドを実行」のものだけが、コマンドを実行します。コマンドは、実行の前に、全文を見せて確認します。許可の記録は「よく使うもの」とは別なので、「よく使うもの」で許可したコマンドも、クロックアクションでは、初めに 1 度確認します。内容が呼ぶほかのファイルの中身は、確かめません。")
    pinnedLine("- **キー**：種類が「キー操作」のものが、いま使っているアプリへキーを送ります。そのために、アクセシビリティの許可を求めます。マイク・カメラ・画面収録・入力監視の許可は、求めません。")
    pinnedLine("- **読むもの**：右ボタンを押している間のマウスの位置とボタンの状態（キャラの上で押したときだけ。ダイヤルを出すため）、一覧のファイル（clock.json）、許可の説明やコマンドの確認を出す前に前に出ていたアプリ（そのあとで元のアプリへ戻すためだけで、アプリの名前は使いません）です。キーを送る直前にも、前に出ているのが Deskpet 自身かを調べます（アプリの名前は使いません）。キーを送るときは、いま使っているキー配列と、前に出ているアプリのキー配列のデータも調べます（どのキーを送るか決めるため）。打ったキーも、画面の中身も、読みません。")
    pinnedLine("- 止めるには、「右ボタンを押したまま 8 方向」をオフにします。右クリックは、すぐこれまでと同じになります。")
    pinnedLine("- 英字・数字のキーの探し方は、US・Dvorak・French・German・Colemak・Dvorak-QWERTY ⌘・ABC の配列のデータを使った機械の試験で確かめました。実機で本物のキーを Dvorak・AZERTY で送って確かめたことはありません（**未確認**）。")
    pinnedLine("- 前に出ているアプリが、ロシア語などの別の配列を使っていて、いま使っている英字入力の配列と、その文字の出るキーが食い違うときは、キーを送らず、吹き出しで「キーを送れませんでした」と知らせます。たとえば、フランス語（AZERTY）とロシア語を両方入れていると、A・Z・Q・W・M は送れないことがあります。実機で本物のキーを送って確かめたことはありません（**未確認**）。")
    pinnedLine("- フランス語の配列などでは、数字（⇧ を押さずに出ないもの）は送れません。")
    pinnedLine("- コマンドの入力欄は、macOS の文字の置き換え（登録した略語が、打っている途中で別の文字になる機能）を切っています。ほかの入力欄（表示名・キー・アプリ・フォルダ・ページ）では、この置き換えが効くことがあります（**未確認**）。")
    pinnedLine("- `clock.json` がフォルダを指しているときは、保存できません。リンクをたどるのは 8 段までです。リンクが 9 段以上続くときや、輪になっているときは、リンクを壊さないよう、何もせず保存できません。")
    pinnedLine("- Deskpet を入れ直したあと（`./build.sh install`）、許可が外れることがあります（簡易な署名のため。**実機での確認はまだです**）。そのときは、システム設定の「アクセシビリティ」で Deskpet のスイッチをいったん切って、もう一度入れてください（この手順も、実機では未確認です）。")
    pinnedLine("- 大きさは 256 KB までです（これより大きいと読みません）。")
    pinnedLine("- アクセシビリティの許可は、システム設定で外せます。")
    pinnedLine("- トラックパッドでは、2 本指で押し込んだまま動かす形になり、扱いにくいことがあります（**未確認**）。マウスの右ボタンを前提にしています。")
    pinnedLine("- 送ったキーに反応しないアプリがあるかもしれません（**未確認**）。⌘C・⌘V が効くふつうのアプリでの確認が必要です。")
    pinnedLine("- 画面を複数つないでいるとき、別の画面へ続く方向の名前は、いまの画面の内側に寄せて出します（**未確認**）。")
    pinnedLine("- 右ボタンを離したときのメニューの見え方は、実機でまだ見ていません（**未確認**）。")
    pinnedLine("- 許可の案内と、案内のあとで元のアプリへ戻る動きは、実機でまだ見ていません（**未確認**）。")
    pinnedLine("- コマンドの確認のあとで、前に使っていたアプリへ戻る動きも、実機でまだ見ていません（**未確認**）。")
    // 新しい箇条書きで偽の安全の文を足す書き換え（「この機能は、どの許可も要りません」など）は、固定した行に触れないので、上の固定だけでは見えない。
    // そこで、安全の語（許可・通信・確認・読みません…）を含む行は、全部が固定した文・行の中にあることを求める。新しく足した行は、ここで赤になる＝足した人が、試験に固定するかを決める
    let safetyWords = ["許可", "通信", "確認", "読みません", "送りません", "調べません", "影響", "送信", "収集", "開発元", "外部"]
    let uncovered = cl.filter { l in !l.hasPrefix("#") && !l.hasPrefix("| 種類 |") && safetyWords.contains { l.contains($0) } && !pinnedLines.contains(l) && !pinnedSentences.contains { l.contains($0) } }
    check("U04 クロック文書の、安全の語（許可・通信・確認・読みません・送信・収集・開発元・外部…）を含む行は、全部が固定した文または行の中にある（足した行は、固定するか決める）", uncovered.isEmpty, "固定されていない行 \(uncovered.count) 本：\(uncovered.map { String($0.prefix(40)) })")
    // V04：「確かめた」と言う文を、あとから足せないようにする。許してよい言い方（機械の試験での確認・実機では確かめていない、という断り）を取り除いても、
    // 「確かめました・確認済み・問題はありませんでした」などが残る行は赤にする（固定していない行の終わりに「実機で確かめて、問題はありませんでした」と足す書き換えを見逃さない）
    let allowedClaims = ["機械の試験で確かめました", "実機で本物のキーを送って確かめたことはありません", "実機で本物のキーを Dvorak・AZERTY で送って確かめたことはありません", "実機でまだ確かめていないものは", "実機で確かめていません"]
    let claimWords = ["確かめました", "確かめて、", "確認しました", "確認済み", "問題はありませんでした", "問題ありませんでした", "問題ありません", "問題はありません", "実機で確かめて", "実機で確認して", "動作を確認", "検証済み", "検証済", "検証できました",
                      "確かめてあります", "確かめ済み", "確かめられました", "確かめてみました", "たしかめ", "実機でも動", "実機で試して", "テストはすべて通", "不具合は見つかりません", "Verified"]
    // 確認を言う文は、ここにある語だけ見張る（言い換えや、安全の語に無い偽の文は、機械では見分けられない。限界）
    func claimed(_ l: String) -> [String] { var t = l; for a in allowedClaims { t = t.replacingOccurrences(of: a, with: "") }; return claimWords.filter { t.contains($0) } }
    // 固定した行（pinnedLine で、1 行まるごと見張っている行）は、確認の語を含んでもよい（案内の文「…でも問題はありません」などを、正当に書けるように。固定は、この試験の差分に残る）
    func claimLinesOf(_ ls: [String], pinned: Set<String>) -> [String] { ls.filter { !claimed($0).isEmpty && !pinned.contains($0) } }
    let claimLines = claimLinesOf(cl, pinned: pinnedLines)
    // 許した言い方は、どの文の中でもよいのではなく、固定した行の中だけ（主語を縛る）。許した言い方を使った偽の新しい文（「JIS も機械の試験で確かめました」など）を、足せないようにする
    func looseLinesOf(_ ls: [String], pinned: Set<String>) -> [String] { ls.filter { l in allowedClaims.contains { l.contains($0) } && !pinned.contains(l) } }
    let allowedLoose = looseLinesOf(cl, pinned: pinnedLines)
    check("V04 許した言い方（機械の試験での確認・実機では確かめていない、という断り）を含む行は、全部が固定した行（足した行は、固定するか決める）", allowedLoose.isEmpty, "固定されていない行：\(allowedLoose.map { String($0.prefix(50)) })")
    check("V04 クロック文書に、「確かめました」「確認済み」「問題はありませんでした」などの、確認したと言う文が、許した言い方（機械の試験・実機では確かめていない、という断り）以外で出てこない",
          claimLines.isEmpty, "\(claimLines.map { String($0.prefix(50)) })")
    check("V04（自己確認）この見張りは、「実機で確かめて、問題はありませんでした。」を足した行を見つける・許した言い方だけの行は見つけない",
          !claimed("- 何かの文です。なお、これは実機で確かめて、問題はありませんでした。").isEmpty && claimed("- ABC は機械の試験で確かめました。JIS は未確認です。").isEmpty
          && !claimed("- 動作を確認済みです。").isEmpty && claimed("- 実機でまだ確かめていないものは、そう書きます。").isEmpty
          && claimed("- どちらの表かは、実機で確かめていません（未確認）。").isEmpty && !claimed("- どちらの表かは、実機で確かめていません。なお、問題はありませんでした。").isEmpty)
    // 語のリスト自体の確認：下に文字で並べた語は、1 つずつ、本当に見つかる（リストから語を消す書き換えを見逃さない。リストの写しにならないよう、ここに別に書く）
    let mustClaim = ["確かめました", "確認しました", "確認済み", "問題はありませんでした", "問題ありません", "問題はありません", "実機で確かめて", "実機で確認して", "動作を確認", "検証済み", "検証できました", "確かめてあります", "確かめ済み", "確かめられました", "確かめてみました", "たしかめ", "実機でも動", "実機で試して", "テストはすべて通", "不具合は見つかりません", "Verified"]
    let missedClaims = mustClaim.filter { claimed("- 何かの文です。\($0)。").isEmpty }
    check("V04（自己確認）確認の語 \(mustClaim.count) 個は、1 つずつ見つかる（語を、リストから消す書き換えを見逃さない）", missedClaims.isEmpty, "\(missedClaims)")
    // 固定した行・固定していない行の扱い：固定していない行は、許した言い方も確認の語も見つける。固定した行は見つけない。許した言い方 5 つは 1 つずつ効く
    let fakeA = "- ⌃ の扱いは、オフのままでも問題はありません。", fakeB = "- JIS のキーボードの ABC も、機械の試験で確かめました。"
    check("V04（自己確認）確認の語を含む行は、固定していなければ見つける・固定していれば見つけない", claimLinesOf([fakeA], pinned: []) == [fakeA] && claimLinesOf([fakeA], pinned: [fakeA]).isEmpty)
    check("V04（自己確認）許した言い方を含む行は、固定していなければ見つける・固定していれば見つけない", looseLinesOf([fakeB], pinned: []) == [fakeB] && looseLinesOf([fakeB], pinned: [fakeB]).isEmpty)
    check("V04（自己確認）許した言い方 \(allowedClaims.count) 個は、1 つずつ、固定していない行で見つかる", allowedClaims.allSatisfy { looseLinesOf(["- 何かの文です。\($0)。"], pinned: []).count == 1 })
    check("V04（自己確認）許した言い方を含む行の固定は、行まるごと（足した字がある行・一部分だけの一致では通らない）", looseLinesOf([fakeB + "追記"], pinned: [fakeB]).count == 1 && looseLinesOf([String(fakeB.dropFirst(2))], pinned: [fakeB]).count == 1)
} else {
    // T09：第 3 引数（クロック文書）が無いと、クロック文書の確認が丸ごと飛ぶ。静かに飛ばさず、NG にする（空の合格をなくす）
    check("T09 クロック文書（第 3 引数 docs/CLOCK_ACTION.md）が渡されている。無いと、クロック文書の確認がすべて飛ぶ", false, "引数は \(CommandLine.arguments.count - 1) 個")
}

// ---- U11：README・計画書の「クロックアクションの既定はオフ」を、設定の一覧（StudioPrefs の既定）と突き合わせる。README の許可の文を固定する ----
let repoURL = URL(fileURLWithPath: docPath).deletingLastPathComponent().deletingLastPathComponent()
let readme = (try? String(contentsOf: repoURL.appendingPathComponent("README.md"), encoding: .utf8)) ?? ""
let plan = (try? String(contentsOf: repoURL.appendingPathComponent("docs/CLOCK_ACTION_PLAN.md"), encoding: .utf8)) ?? ""
check("U11 README.md を読めた（読めないまま、下の確認が静かに飛ばないように）", !readme.isEmpty, repoURL.path)
check("U11 docs/CLOCK_ACTION_PLAN.md を読めた", !plan.isEmpty, repoURL.path)
func clockOnLine(_ label: String, _ text: String) -> String? {
    let lines = text.components(separatedBy: "\n").filter { $0.contains("<!--spec:clockOn=") }
    check("U11 \(label)：クロックアクションの既定の印（<!--spec:clockOn=…-->）が、ちょうど 1 行にある", lines.count == 1, "\(lines.count) 行")
    guard let line = lines.first, let actual = defaults["clockOn"] as? Bool else { check("U11 \(label)：印の行と、設定の一覧の clockOn（真偽）がある", false); return nil }
    check("U11 \(label)：印の値が、設定の一覧（StudioPrefs）の既定と同じ（clockOn=\(actual)）", line.contains("<!--spec:clockOn=\(actual ? "true" : "false")-->"))
    return marker.stringByReplacingMatches(in: line, range: NSRange(location: 0, length: (line as NSString).length), withTemplate: "")
}
if let visible = clockOnLine("README", readme), let actual = defaults["clockOn"] as? Bool {
    let last = visible.split(separator: "|", omittingEmptySubsequences: true).map { $0.trimmingCharacters(in: .whitespaces) }.last ?? ""
    check("U11 README：クロックアクションの行の「既定」の言葉が \(actual ? "オン" : "オフ") と合う（いま「\(last)」）", last == (actual ? "オン" : "オフ"))
}
if let visible = clockOnLine("計画書", plan), let actual = defaults["clockOn"] as? Bool {
    check("U11 計画書：印のある行（R1）に「既定は\(actual ? "オン" : "オフ")」と書いてあり、反対の言い方が無い", visible.contains("**既定は\(actual ? "オン" : "オフ")**") && !visible.contains("既定は\(actual ? "オフ" : "オン")"))
    check("U11 計画書：どこにも「既定は\(actual ? "オフ" : "オン")」という言い方が無い", !plan.contains("既定は\(actual ? "オフ" : "オン")"))
}
let readmeSentence = "キー操作だけ、アクセシビリティの許可を求める（macOS 側の許可なので、設定のリセットでは変わらない）。"
check("U11 README：クロックアクションの行に、キー操作だけアクセシビリティの許可を求める・設定のリセットでは変わらない、と完全な 1 文で書いてある（消す・書き換えると赤）", readme.contains(readmeSentence))
check("U11 README：「アクセシビリティ」は、その 1 文の中にしか出てこない（言い換えの偽の文を足せない）", !readme.replacingOccurrences(of: readmeSentence, with: "").contains("アクセシビリティ"))

print("ok=\(ok) ng=\(ng)")
exit(ng == 0 ? 0 : 1)
