// クロックアクションの設定ページ：ClockEditor（方向を選ぶ → 入力 → 設定 → ファイルへ書く → 読み戻す）と、実際の画面の描画
import AppKit
import SwiftUI

var ok = 0, ng = 0
func check(_ name: String, _ cond: Bool, _ detail: String = "") {
    if cond { ok += 1; print("OK", name) } else { ng += 1; print("NG", name, detail) }
}

let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("clockeditor-\(getpid())-\(UUID().uuidString)", isDirectory: true)
try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tmp) }
setenv("DESKPET_SUPPORT_DIR", tmp.path, 1)         // 本物の clock.json には触れない
let url = tmp.appendingPathComponent("clock.json")
func bytes() -> Data? { try? Data(contentsOf: url) }
func broken() -> [String] { ((try? FileManager.default.contentsOfDirectory(atPath: tmp.path)) ?? []).filter { $0.hasPrefix("clock.broken-") }.sorted() }

let e = ClockEditor()
check("保存先は一時フォルダ（DESKPET_SUPPORT_DIR）", e.fileURL.path == url.path, e.fileURL.path)
check("初めは全部空・注意なし・入力欄も空・未反映でない", e.allEmpty && e.notices.isEmpty && e.selected == 0 && e.isBlank && !e.dirty)
check("方向の見出しに時計の読み方が付く（上（12 時）・右下（4 時半））", e.dirTitle == "上（12 時）" && { e.select(3); return e.dirTitle == "右下（4 時半）" }())
e.select(0)

// ---- 見本 ----
e.loadSample()
check("見本：8 個がファイルに入り、読み戻して同じ。成功の知らせが出る", ClockStore.read(url).slots == ClockLogic.sample && e.message?.ok == true && !e.allEmpty)
let sampleBytes = bytes()
e.loadSample()
check("見本は空のときだけ入る（2 回目は何も書かない）", bytes() == sampleBytes)
// 空でなくなった一覧に、見本を入れ直しても、利用者が書き換えた内容を上書きしない（同じ見本を書き直すだけでは、確かめたことにならない）
e.select(2); e.name = "自分用"; e.kind = "key"; e.target = "cmd+d"; e.apply()
let editedBytes = bytes()
check("（前提）右を書き換えて、ファイルが見本から変わった", editedBytes != sampleBytes && ClockStore.read(url).slots[2]?.name == "自分用")
e.loadSample()
check("書き換えたあとに見本を入れ直しても、書き換えた内容は消えず、ファイルも変わらない", bytes() == editedBytes && ClockStore.read(url).slots[2]?.name == "自分用")
// 画面を開いたあとに、外から手でファイルへ足された内容を、「見本を入れる」で消さない（保存の直前に読み直す）
_ = ClockStore.write(Array(repeating: nil, count: 8), to: url); e.reload()
check("（前提）全部空にして読み直した → 見本を入れられる状態", e.allEmpty)
var extSlots = [LauncherEntry?](repeating: nil, count: 8); extSlots[7] = LauncherEntry(name: "外から", kind: "key", target: "cmd+s")
_ = ClockStore.write(extSlots, to: url)               // 画面は、まだ知らない
check("（前提）画面は外の変更をまだ知らない（全部空のまま）", e.allEmpty)
let extBytes = bytes()
e.loadSample()
check("画面が古くても、「見本を入れる」は、外から足された内容を消さない（ファイルは変わらず、読み直して画面にも出て、断りが出る）",
      bytes() == extBytes && ClockStore.read(url).slots[7]?.name == "外から" && e.slots[7]?.name == "外から" && e.message?.ok == false)
// コマンドを書く欄は、引用符・ダッシュ・文字の置き換えを、勝手にしない（SwiftUI の TextEditor は、既定で " を “ ” に、-- を — に変えてしまう）
let tv = CommandTextField.makeTextView()
check("コマンド欄：引用符・ダッシュ・文字の置き換え・つづりの自動修正・リンクの自動検出が、すべて切れている",
      !tv.isAutomaticQuoteSubstitutionEnabled && !tv.isAutomaticDashSubstitutionEnabled && !tv.isAutomaticTextReplacementEnabled
      && !tv.isAutomaticSpellingCorrectionEnabled && !tv.isAutomaticLinkDetectionEnabled && !tv.isAutomaticDataDetectionEnabled && !tv.isRichText)
tv.insertText("echo \"x\" --color", replacementRange: NSRange(location: 0, length: 0))
check("コマンド欄：打った文字が、そのまま入る（\" が “ ” に、-- が — に変わらない）", tv.string == "echo \"x\" --color", tv.string)
_ = ClockStore.write(ClockLogic.sample, to: url); e.reload()   // 以降の確認のために、見本の状態へ戻す
e.select(0)

// ---- 方向を選ぶ・書き換える・反映する ----
e.select(4)
check("方向を選ぶと入力欄に出る（下＝貼り付け）", e.name == "貼り付け" && e.kind == "key" && e.target == "cmd+v" && !e.dirty && e.message == nil)
e.target = "cmd+c"
check("書き換えると「まだ反映していない」になる", e.dirty && e.check.entry != nil)
e.target = "c"
check("文字だけのキーは断られ、理由が付く", e.check.entry == nil && e.check.problem?.contains("⌘") == true)
e.apply()
check("断られた入力を反映しようとしても、ファイルは変わらず、失敗の知らせが出る", bytes() == sampleBytes && e.message?.ok == false)
e.target = "cmd+shift+v"; e.apply()
check("反映：ファイルに書かれ、読み戻して合い、未反映でなくなり、成功の知らせが出る",
      ClockStore.read(url).slots[4]?.target == "cmd+shift+v" && e.slots[4]?.target == "cmd+shift+v" && !e.dirty && e.message?.ok == true && e.message?.text.contains("下（6 時）") == true)
check("ほかの 7 方向は変わらない", (0..<8).filter { $0 != 4 }.allSatisfy { ClockStore.read(url).slots[$0] == ClockLogic.sample[$0] })
check("ファイルは、方向の名前をキーにした形で書かれている（down に貼り付け）", String(decoding: bytes() ?? Data(), as: UTF8.self).contains("\"down\""))
check("前の版が clock.json.bak に残る", (try? Data(contentsOf: url.appendingPathExtension("bak"))) == sampleBytes)
e.clear()
check("空にする：その方向だけが消える。入力欄も空", ClockStore.read(url).slots[4] == nil && e.slots[4] == nil && e.isBlank && (0..<8).filter { $0 != 4 }.allSatisfy { ClockStore.read(url).slots[$0] != nil })

// ---- 読み直し（ページを開き直す・スイッチを切り替える）では、入力途中の内容を消さない ----
e.select(0); e.name = "入力途中"
e.reload()
check("読み直しても、ファイルの中身が同じなら、入力途中の内容は消えない", e.name == "入力途中" && e.dirty)
var ext = ClockStore.read(url).slots; ext[0] = LauncherEntry(name: "外から", kind: "key", target: "cmd+x")
_ = ClockStore.write(ext, to: url)
e.reload()
check("外からファイルが書き換わったら、入力欄も入れ替わる", e.name == "外から" && e.target == "cmd+x" && !e.dirty)

// ---- よく使う組み合わせ ----
e.select(4)
e.usePreset(("コピー", "cmd+c"))
check("プリセット：空の名前なら名前も入る", e.kind == "key" && e.target == "cmd+c" && e.name == "コピー")
e.name = "私の名前"; e.usePreset(("貼り付け", "cmd+v"))
check("プリセット：自分で付けた名前は上書きしない", e.name == "私の名前" && e.target == "cmd+v")
e.name = "貼り付け"; e.usePreset(("コピー", "cmd+c"))
check("プリセット：前のプリセットの名前のままなら、新しい名前に替わる", e.name == "コピー")

// ---- 開いたあとに外から書き換えられた内容を、保存で消さない（保存の直前に読み直す） ----
e.select(0); e.reload()
let fileNow = ClockStore.read(url).slots
var outside = fileNow; outside[7] = LauncherEntry(name: "外の変更", kind: "key", target: "cmd+s")
_ = ClockStore.write(outside, to: url)               // 画面は読み直していない（e.slots[7] は古いまま）
check("（前提）画面はまだ外の変更を知らない", e.slots[7] != outside[7])
e.name = "画面から"; e.kind = "key"; e.target = "cmd+c"; e.apply()
check("画面から別の方向を保存しても、開いたあとに外から書かれた方向（左上）は消えない", ClockStore.read(url).slots[7] == outside[7] && ClockStore.read(url).slots[0]?.name == "画面から")
var outside2 = ClockStore.read(url).slots; outside2[6] = LauncherEntry(name: "外の二つ目", kind: "key", target: "cmd+f")
_ = ClockStore.write(outside2, to: url)
e.select(0); e.clear()
check("空にするときも、外から書かれた別の方向は消えない", ClockStore.read(url).slots[6] == outside2[6] && ClockStore.read(url).slots[0] == nil)

// ---- 時計の読み方（8 つ全部）・危ない注意・画面とのつながり（U06） ----
let faces = ["上（12 時）", "右上（1 時半）", "右（3 時）", "右下（4 時半）", "下（6 時）", "左下（7 時半）", "左（9 時）", "左上（10 時半）"]
var got8: [String] = []
for i in 0..<8 { e.select(i); got8.append(e.dirTitle) }
check("方向の見出し：8 つとも、独立に書いた時計の読み方と同じ", got8 == faces, "\(got8)")
e.select(4)
e.kind = "key"; e.target = "cmd+q"
check("危ない注意：キーが ⌘Q のとき、注意が出る（アプリを終了する、の意味が読める）", e.dangerNote?.contains("終了") == true, "\(String(describing: e.dangerNote))")
e.target = "cmd+c"
check("危ない注意：⌘C は注意なし", e.dangerNote == nil)
e.kind = "app"; e.target = "cmd+q"
check("危ない注意：キー操作でない種類では、注意を出さない", e.dangerNote == nil)
e.kind = "key"; e.target = "cmd+v"
let pageSrc = (try? String(contentsOfFile: "Sources/StudioClock.swift", encoding: .utf8)) ?? ""
check("画面のつながり：注意は dangerNote を表示する・ダイヤルのクリックは dialPick に渡す・ページにダイヤルと入力欄が載っている",
      pageSrc.contains("if let d = e.dangerNote { Text(\"注意：\\(d)\")") && pageSrc.contains("ClockLogic.dialPick(x: v.location.x, y: v.location.y, size: Self.size)")
      && pageSrc.contains("ClockDialPicker(") && pageSrc.contains("ClockSlotForm(e: e)") && !pageSrc.contains("ClockLogic.danger(e.target)"))
e.select(4)

// ---- 範囲外 ----
e.select(4)
e.select(99); e.select(-1)
check("範囲外の方向は選べない（選んでいるのは 4 のまま）", e.selected == 4)

// ---- 種類ごとの入力の確かめ（画面と読み込みで同じ判定） ----
e.select(5)
for (k, t, good) in [("url", "https://example.com/", true), ("url", "javascript:alert(1)", false), ("app", "/Applications/Safari.app", true), ("app", "/tmp/x.command", false),
                     ("folder", "~/Downloads", true), ("folder", "Downloads", false), ("script", "date | pbcopy", true), ("script", "  ", false)] {
    e.name = "試し"; e.kind = k; e.target = t
    check("入力の確かめ \(k) \(t.prefix(20))：\(good ? "通る" : "断る")", (e.check.entry != nil) == good && (good || e.check.problem != nil))
}
e.name = String(repeating: "あ", count: 13); e.kind = "key"; e.target = "cmd+c"
check("名前が 13 文字だと断る（12 文字まで）", e.check.entry == nil && e.check.problem?.contains("12") == true)

// ---- 読めない・壊れたファイル ----
let junk = Data("{ これは JSON ではない".utf8)
try! junk.write(to: url)
e.reload()
check("読めないファイルを読むと、注意が出て、枠は全部空", e.notices.count == 1 && e.notices[0].contains("読めませんでした") && e.allEmpty)
check("読んだだけではファイルは書き換わらない", bytes() == junk && broken().isEmpty)
e.select(2); e.name = "全選択"; e.kind = "key"; e.target = "cmd+a"; e.apply()
check("読めないファイルへ保存すると、元は clock.broken-… に残る（バイトまで同じ）", broken().count == 1 && (try? Data(contentsOf: tmp.appendingPathComponent(broken()[0]))) == junk)
check("保存の知らせに、退避したことが書かれる", e.message?.ok == true && e.message?.text.contains("clock.broken-") == true, e.message?.text ?? "")
check("保存したものは読み戻せて、注意は消える", ClockStore.read(url).slots[2]?.name == "全選択" && e.notices.isEmpty)
let mixed = Data("{\"up\":{\"name\":\"x\",\"kind\":\"exec\",\"target\":\"/bin/ls\"},\"down\":{\"name\":\"貼り付け\",\"kind\":\"key\",\"target\":\"cmd+v\"}}".utf8)
try! mixed.write(to: url)
e.reload()
check("読めない項目が混ざっているとき、読める分は出て、件数の注意が出る", e.slots[4]?.name == "貼り付け" && e.notices.contains { $0.contains("1 件") })
e.select(0); e.name = "コピー"; e.kind = "key"; e.target = "cmd+c"; e.apply()
check("そのまま保存しても、読めなかった項目を含む元のファイルは、別名で残る", broken().count == 2 && broken().contains { (try? Data(contentsOf: tmp.appendingPathComponent($0))) == mixed })

// ---- 実際の画面 ----
ClockEditor.shared.fileURL = url
_ = ClockStore.write(ClockLogic.sample, to: url)
ClockEditor.shared.reload()
ClockEditor.shared.select(0)
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : NSTemporaryDirectory()
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
if CommandLine.arguments.count > 2 { Studio.sheetOverride = URL(fileURLWithPath: CommandLine.arguments[2]) }
func spread(_ img: NSImage) -> Double {
    guard let t = img.tiffRepresentation, let r = NSBitmapImageRep(data: t) else { return 0 }
    var sum = 0.0, sq = 0.0, n = 0.0
    for y in stride(from: 0, to: r.pixelsHigh, by: 9) { for x in stride(from: 0, to: r.pixelsWide, by: 9) {
        guard let c = r.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
        let l = Double(c.redComponent + c.greenComponent + c.blueComponent) / 3; sum += l; sq += l * l; n += 1 } }
    let m = sum / n; return (sq / n - m * m).squareRoot()
}
for dark in [false, true] {
    guard let img = Studio.render(page: .clock, dark: dark, size: CGSize(width: 780, height: 1300)) else { check("画面の描画 \(dark ? "ダーク" : "ライト")", false); continue }
    let path = URL(fileURLWithPath: out).appendingPathComponent("clock_tall_\(dark ? "dark" : "light").png")
    check("画面の描画（\(dark ? "ダーク" : "ライト")）：描けて、単色でなく、PNG に書ける", img.size.width == 780 && spread(img) > 0.03 && Studio.writePNG(img, to: path))
}

print("ok=\(ok) ng=\(ng)")
exit(ng == 0 ? 0 : 1)
