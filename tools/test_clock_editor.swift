// クロックアクションの設定ページ：ClockEditor（方向を選ぶ → 入力 → 設定 → ファイルへ書く → 読み戻す）と、実際の画面の描画
import AppKit
import SwiftUI
import Vision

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

// ---- 方向ごとの下書き（S-07）：方向を切り替えても、書きかけの内容を捨てない。ファイルには、「この方向に設定」を押すまで書かない ----
_ = ClockStore.write(ClockLogic.sample, to: url); e.reload(); e.select(0)
let draftBase = bytes()
e.name = "書きかけ A"; e.kind = "script"; e.target = "echo a"
e.select(2)
check("下書き：別の方向へ切り替えると、入力欄は、その方向の保存済みの内容（すべて選択）になる", e.name == "すべて選択" && e.kind == "key" && e.target == "cmd+a" && !e.dirty, "\(e.name) \(e.target)")
check("下書き：切り替えても、ファイルは変わらない（書きかけは、ファイルに書かない）", bytes() == draftBase && ClockStore.read(url).slots[0] == ClockLogic.sample[0])
e.name = "書きかけ B"
e.select(0)
check("下書き：元の方向へ戻ると、書きかけの内容（表示名・種類・中身）が戻る", e.name == "書きかけ A" && e.kind == "script" && e.target == "echo a" && e.dirty, "\(e.name) \(e.kind) \(e.target)")
e.select(2)
check("下書き：もう 1 つの方向の書きかけも、残っている", e.name == "書きかけ B" && e.target == "cmd+a", "\(e.name) \(e.target)")
check("下書き：書きかけを持つ方向があっても、ファイルは、まだ変わらない", bytes() == draftBase)
e.select(0); e.apply()
check("下書き：反映すると、その方向はファイルに書かれ、書きかけは無くなる", ClockStore.read(url).slots[0]?.name == "書きかけ A" && !e.dirty)
e.select(2)
check("下書き：反映していない別の方向の書きかけは、まだ残る（反映した方向とは、混ざらない）", e.name == "書きかけ B" && ClockStore.read(url).slots[2]?.name == "すべて選択")
e.select(0)
check("下書き：反映した方向へ戻ると、書きかけでなく、反映した内容が出る", e.name == "書きかけ A" && !e.dirty)
// 保存済みと同じ内容に戻したら、書きかけが無かったことになる
e.select(2); e.name = "すべて選択"
e.select(0); e.select(2)
check("下書き：保存済みと同じ内容に戻した方向は、書きかけとして残らない（戻ってきても、変更なし）", !e.dirty && e.name == "すべて選択")
// 表示名だけ打った書きかけ（まだ内容として成り立たない）も、残る
e.select(6); e.clear()
e.name = "名前だけ"
e.select(0); e.select(6)
check("下書き：表示名だけを打った（まだ使えない）書きかけも、切り替えて戻ると残る", e.name == "名前だけ" && e.kind == "" && e.target == "", "\(e.name) \(e.kind) \(e.target)")
// 外から、その方向の内容が変わっていたら、古い書きかけは捨てて、新しい保存済みの内容を出す（選んでいる方向の規則と同じ）
e.select(2); e.name = "古い書きかけ"
e.select(0)
var extDraft = ClockStore.read(url).slots; extDraft[2] = LauncherEntry(name: "外から更新", kind: "key", target: "cmd+x")
_ = ClockStore.write(extDraft, to: url)
e.reload(); e.select(2)
check("下書き：その方向が、外から書き換えられていたら、古い書きかけは捨てて、新しい内容を出す", e.name == "外から更新" && e.target == "cmd+x" && !e.dirty, "\(e.name) \(e.target)")
// 全部空にした入力欄は、読み直し（ページを開き直すなど）で、保存済みの内容に戻されない（書きかけとして扱う）
e.select(1); e.reload()
let before1 = ClockStore.read(url).slots[1]
e.name = ""; e.kind = ""; e.target = ""
e.reload()
check("下書き：全部空にした入力欄は、読み直しても、保存済みの内容に戻らない（まだ反映していない空）", before1 != nil && e.isBlank && e.dirty == (before1 != nil), "\(e.name) \(e.dirty)")
e.select(0); e.select(1)
check("下書き：全部空にして方向を切り替えて戻っても、空のまま（反映するまでファイルは変わらない）", e.isBlank && ClockStore.read(url).slots[1] == before1)
e.name = ClockLogic.sample[1]!.name; e.kind = ClockLogic.sample[1]!.kind; e.target = ClockLogic.sample[1]!.target     // 後片づけ：空にした方向（1）を、保存済みの内容に戻す
_ = ClockStore.write(ClockLogic.sample, to: url); e.reload(); e.select(0)
// 画面に出す「ほかの方向の書きかけ」の数（otherDraftCount）と、方向ごとの hasDraft
check("書きかけの数：何も書きかけが無いときは 0", e.otherDraftCount == 0 && !e.hasDraft(0) && !e.hasDraft(5))
e.name = "A"; e.select(1); e.name = "B"; e.select(2)
check("書きかけの数：ほかの 2 方向（0・1）に書きかけがあると 2。保存済みのままの方向は書きかけではない", e.otherDraftCount == 2 && e.hasDraft(0) && e.hasDraft(1) && !e.hasDraft(3) && !e.hasDraft(2))
e.name = "C"
check("書きかけの数：選んでいる方向の書きかけ（入力欄）は、「ほかの方向」に数えず、hasDraft には出る", e.hasDraft(2) && e.otherDraftCount == 2)
var extCount = ClockStore.read(url).slots; extCount[1] = LauncherEntry(name: "外から変えた", kind: "key", target: "cmd+y")
_ = ClockStore.write(extCount, to: url); e.reload()
check("書きかけの数：保存済みの内容が外から変わった方向（1）の書きかけは、数えず、hasDraft も false", e.otherDraftCount == 1 && !e.hasDraft(1) && e.hasDraft(0))
e.name = "D"; e.select(e.selected)
check("同じ方向をもう一度選んでも（ダイヤルを同じ方向でクリックしても）、書きかけは消えない", e.name == "D" && e.hasDraft(2))
_ = ClockStore.write(ClockLogic.sample, to: url); e.reload(); e.select(0)
e.name = "リセット前"; e.select(3)
_ = ClockStore.write(ClockLogic.sample, to: url); e.reload(); e.select(0)
check("下書き：ファイルが同じ内容で書き直されただけなら、書きかけは残る（保存済みの内容が変わっていない）", e.name == "リセット前")
e.name = ClockLogic.sample[0]!.name; e.select(3); e.select(0)
// 変えた所が 1 か所だけでも（表示名・種類・中身のどれか 1 つだけ）、書きかけとして取っておく
let s0 = ClockLogic.sample[0]!
e.kind = "app"                                                      // 種類だけ変える（表示名と中身は、保存済みのまま）
e.select(1); e.select(0)
check("下書き：種類だけを変えた書きかけも、切り替えて戻ると残る", e.kind == "app" && e.name == s0.name && e.target == s0.target, "\(e.kind) \(e.name) \(e.target)")
e.kind = s0.kind; e.target = "cmd+shift+c"                          // 中身だけ変える
e.select(1); e.select(0)
check("下書き：中身だけを変えた書きかけも、切り替えて戻ると残る", e.target == "cmd+shift+c" && e.kind == s0.kind && e.name == s0.name, "\(e.kind) \(e.name) \(e.target)")
e.target = s0.target; e.select(1); e.select(0)
check("下書き：変えた所を元に戻したあとは、書きかけとして残らない（切り替えて戻っても、保存済みのまま）", !e.dirty && e.target == s0.target && !e.hasDraft(0))
// 戻した書きかけは、入力欄に移る（取っておいた分は消える）：保存済みと同じ内容へ戻して反映したとき、前の書きかけが戻ってこない
e.name = "二重確認"; e.select(1); e.select(0)
check("（前提）書きかけが入力欄へ戻った", e.name == "二重確認")
e.name = s0.name; e.apply()                                         // 保存済みと同じ内容へ戻して反映する（ファイルの内容は変わらない）
check("下書き：戻した書きかけは、入力欄に移っている（反映のあと、前の書きかけの内容が、また出てこない）", e.name == s0.name && !e.dirty && e.message?.ok == true, "\(e.name) \(e.dirty)")

// ---- 6 回目の査読の直し：読めない一覧・外から書き換え・見本（R6-02〜05・B6-06） ----
/// 取っておいた書きかけを、全部捨てる（各方向の入力欄を、保存済みの内容へ戻して、離れる）。前の試験が残した書きかけに、頼らないため
func clearDrafts() {
    for i in 0..<8 { e.select(i); e.name = e.slots[i]?.name ?? ""; e.kind = e.slots[i]?.kind ?? ""; e.target = e.slots[i]?.target ?? "" }
    e.select(0)
}
func resetFile() { _ = ClockStore.write(ClockLogic.sample, to: url); e.reload(); clearDrafts() }
func cleanBroken() { for f in broken() { try? FileManager.default.removeItem(at: tmp.appendingPathComponent(f)) } }
resetFile()
check("（前提）書きかけは無い", e.otherDraftCount == 0 && !e.fieldsChanged && e.name == ClockLogic.sample[0]!.name)

// R6-02：一覧が読めないとき、読み直しても、入力途中の内容・書きかけを消さない。読めるようになっても、内容が同じなら、そのまま残す
e.name = "読めない前の入力"; e.select(3); e.name = "方向3の書きかけ"                 // 方向 0 は書きかけとして残り、いまは方向 3 を選んでいる
try! Data("{ これは JSON ではない".utf8).write(to: url); e.reload()
check("読めない一覧：読み直しても、選んでいる方向（3）の入力途中の内容は消えない。枠は全部空に見え、注意が出る",
      e.name == "方向3の書きかけ" && e.allEmpty && e.notices.first?.contains("読めませんでした") == true, "\(e.name) \(e.allEmpty) \(e.notices)")
e.reload()
check("読めない一覧：何度読み直しても、入力途中の内容は、そのまま", e.name == "方向3の書きかけ")
_ = ClockStore.write(ClockLogic.sample, to: url); e.reload()                        // 読めるようになった（中身は、読めなくなる前と同じ。書きかけは捨てない）
check("読めるようになっても、入力途中の内容は、そのまま残る（読めなかった間に、外から変わったわけではない）", e.selected == 3 && e.name == "方向3の書きかけ" && e.hasDraft(3), "\(e.selected) \(e.name)")
e.select(0)
check("読めるようになったあと、ほかの方向の書きかけ（0）も、そのまま戻る", e.name == "読めない前の入力", e.name)
cleanBroken()
// 読めなかった間に、外から別の内容にされていたら、入力欄は新しい内容に入れ替わる
e.name = "別の入力"; e.select(1)
try! Data("{ これは JSON ではない".utf8).write(to: url); e.reload()
var ext7 = ClockLogic.sample; ext7[1] = LauncherEntry(name: "直した内容", kind: "key", target: "cmd+q")
_ = ClockStore.write(ext7, to: url); e.reload()
check("読めない間に外から別の内容に直されたら、選んでいる方向の入力欄は、新しい内容に入れ替わる", e.name == "直した内容" && !e.dirty, "\(e.name)")
resetFile(); cleanBroken()

// R6-04：ページを開いたまま、外から書き換えられた方向へ切り替えても、古い書きかけは戻らない（切り替えの前に読み直す）
e.select(1); e.name = "古い書きかけ 1"; e.select(0)
var ext8 = ClockStore.read(url).slots; ext8[1] = LauncherEntry(name: "外から 1", kind: "key", target: "cmd+y")
_ = ClockStore.write(ext8, to: url)                                                 // 画面は、まだ知らない（reload を呼ばない）
check("（前提）画面は外の変更をまだ知らず、方向 1 には書きかけがある", e.slots[1] == ClockLogic.sample[1] && e.hasDraft(1))
e.select(1)
check("方向を切り替えるとき、外から書き換えられていたら、古い書きかけでなく、新しい内容が出る", e.name == "外から 1" && e.target == "cmd+y" && !e.dirty, "\(e.name) \(e.target)")
e.apply()
check("そのまま設定しても、外からの内容は、古い書きかけで上書きされない", ClockStore.read(url).slots[1]?.name == "外から 1" && ClockStore.read(url).slots[1]?.target == "cmd+y")
resetFile()

// R6-05：外から書き換えて元に戻しても、古くなった書きかけは戻らない・数にも出ない
e.select(2); e.name = "戻る前の書きかけ"; e.select(0)
var ext9 = ClockStore.read(url).slots; ext9[2] = LauncherEntry(name: "外から 2", kind: "key", target: "cmd+x")
_ = ClockStore.write(ext9, to: url); e.reload()
check("外から書き換えられた方向の書きかけは、数えない", e.otherDraftCount == 0 && !e.hasDraft(2))
_ = ClockStore.write(ClockLogic.sample, to: url); e.reload()                        // 元に戻された
check("外から書き換えて元に戻しても、古い書きかけは、戻ってこない（数にも出ない）", e.otherDraftCount == 0 && !e.hasDraft(2), "\(e.otherDraftCount)")
e.select(2)
check("その方向へ行くと、保存済みの内容が出る（古い書きかけではない）", e.name == ClockLogic.sample[2]!.name && !e.dirty, e.name)
resetFile()

// R6-05（見本を断る道・設定の道）：外から書き換えられた方向の古い書きかけは、元に戻されても、戻ってこない
resetFile()
e.select(2); e.name = "断る道の古い書きかけ"; e.select(0)
var ext10 = ClockStore.read(url).slots; ext10[2] = LauncherEntry(name: "外から 3", kind: "key", target: "cmd+x")
_ = ClockStore.write(ext10, to: url)                                                // 画面は、まだ知らない
e.loadSample()                                                                       // 断られる。ここで、外から変わったことを知り、方向 2 の古い書きかけを捨てる
_ = ClockStore.write(ClockLogic.sample, to: url); e.reload()                        // 元に戻された
check("見本を断る道でも、外から変わった方向の古い書きかけは捨てる（元に戻されても、戻ってこない）", !e.hasDraft(2) && e.otherDraftCount == 0, "\(e.otherDraftCount)")
resetFile()
e.select(2); e.name = "設定の道の古い書きかけ"; e.select(0)
ext10 = ClockStore.read(url).slots; ext10[2] = LauncherEntry(name: "外から 4", kind: "key", target: "cmd+x")
_ = ClockStore.write(ext10, to: url)                                                // 画面は、まだ知らない
e.name = "コピー（設定）"; e.apply()                                                // 方向 0 を設定する。保存の直前に読み直すので、外からの変更（方向 2）を知る
check("（前提）設定は、外からの変更（方向 2）を消さずに書いた", ClockStore.read(url).slots[2]?.name == "外から 4" && ClockStore.read(url).slots[0]?.name == "コピー（設定）")
_ = ClockStore.write(ClockLogic.sample, to: url); e.reload()                        // 方向 2 が、元に戻された
check("設定のあとでも、外から変わった方向の古い書きかけは捨てる（元に戻されても、戻ってこない）", !e.hasDraft(2), "\(e.otherDraftCount)")
// R6-02（見本を断る道）：外から変わったと知ったあとは、そのあとに打った入力を、次の読み直しで消さない
resetFile()
var ext11 = ClockStore.read(url).slots; ext11[0] = LauncherEntry(name: "外から 5", kind: "key", target: "cmd+x")
_ = ClockStore.write(ext11, to: url)
e.loadSample()                                                                       // 断られる。方向 0 は外から変わっていたので、入力欄は新しい内容に入れ替わる
check("（前提）見本を断られたとき、外から変わった方向の入力欄は、新しい内容になる", e.name == "外から 5" && !e.dirty, e.name)
e.name = "そのあとに打った入力"
e.reload()
check("外から変わったと知ったあとに打った入力は、次の読み直しで、消えない", e.name == "そのあとに打った入力" && e.dirty, e.name)
resetFile()

// R6-03・B6-06：「見本を入れる」
e.name = "断る前の入力"; e.select(3); e.name = "方向3の書きかけ"; e.select(0)
e.loadSample()                                                                       // いまは設定があるので、断られる
check("見本を断られても、選んでいる方向の入力途中の内容は、消えない", e.message?.ok == false && e.name == "断る前の入力" && e.dirty, "\(e.name)")
check("見本を断られても、ほかの方向の書きかけは、消えない", e.hasDraft(3) && e.otherDraftCount == 1)
resetFile()
let allNil = [LauncherEntry?](repeating: nil, count: 8)
_ = ClockStore.write(allNil, to: url); e.reload(); e.select(0)
e.loadSample()
check("見本を入れる（入力途中の内容が無いとき）：成功の知らせに、「入力の途中」の言葉は付かない", e.message?.ok == true && e.message?.text.contains("入力の途中") == false, e.message?.text ?? "")
_ = ClockStore.write(allNil, to: url); e.reload(); e.select(0)
e.name = "見本の前の入力"; e.kind = "key"; e.target = "cmd+j"
e.loadSample()
check("見本を入れる（選んでいる方向に入力途中の内容があったとき）：見本に入れ替わったと、成功の知らせに書く",
      e.message?.ok == true && e.message?.text.contains("入力の途中だった内容は、見本に入れ替わりました") == true && e.name == ClockLogic.sample[0]!.name && !e.dirty, e.message?.text ?? "")
_ = ClockStore.write(allNil, to: url); e.reload(); e.select(0)
e.select(5); e.name = "方向5の書きかけ"; e.select(0)
e.loadSample()
check("見本を入れる（ほかの方向に書きかけがあったとき）：見本に入れ替わったと書き、書きかけの数も 0 になる",
      e.message?.text.contains("入力の途中だった内容は、見本に入れ替わりました") == true && e.otherDraftCount == 0 && !e.hasDraft(5), "\(e.otherDraftCount)")
resetFile()


// ---- 7 回目の査読の途中結果で見つかった穴：一覧が読めない間に、方向を切り替える ----
// （書きかけの基準が、画面の slots だった。読めない間は slots が全部空に見えるので、基準がずれて、書きかけが消えたり、読めるようになったあとに「空」の入力欄が残ったりした）
func breakFile() { try! Data("{ これは JSON ではない".utf8).write(to: url) }
func repairFile() { _ = ClockStore.write(ClockLogic.sample, to: url); e.reload() }
resetFile(); cleanBroken()
check("（前提）このあとの試験は、退避ファイル（clock.broken-…）が無い状態から始まる", broken().isEmpty && e.otherDraftCount == 0 && !e.fieldsChanged)
e.name = "読めない間の入力"                                                          // 方向 0（保存済みは「コピー」）に、入力途中の内容
breakFile(); e.reload()
e.select(2)                                                                          // 読めない間に、別の方向を選ぶ
check("読めない間に別の方向を選ぶと、入力欄には、最後に読めた内容が出る（ダイヤルは、空に見えたまま）",
      e.selected == 2 && e.name == ClockLogic.sample[2]!.name && e.allEmpty && !e.fieldsChanged, "\(e.name) \(e.allEmpty) \(e.fieldsChanged)")
check("読めない間でも、入力途中の内容を持つ方向（0）は、書きかけとして数えられる", e.hasDraft(0) && e.otherDraftCount == 1, "\(e.otherDraftCount)")
e.select(0)
check("読めない間に別の方向を選んでも、書きかけは消えず、戻ると元の入力が出る", e.name == "読めない間の入力" && e.hasDraft(0), e.name)
repairFile()
check("読めるようになっても、入力途中の内容は、そのまま残る", e.selected == 0 && e.name == "読めない間の入力" && e.hasDraft(0), e.name)
resetFile(); cleanBroken()

// 読めない間に方向を選んで、読めるようになっても、入力欄が「空」のまま残らない（幻の空）
breakFile(); e.reload(); e.select(1)
check("（前提）読めない間に選んだ方向の入力欄には、最後に読めた内容が出ている", e.name == ClockLogic.sample[1]!.name, e.name)
repairFile()
check("読めるようになっても、読めない間に選んだ方向の入力欄は、保存済みの内容のまま（空に見えず、書きかけにも数えない）",
      e.name == ClockLogic.sample[1]!.name && !e.fieldsChanged && !e.hasDraft(1) && !e.dirty, "\(e.name) \(e.fieldsChanged) \(e.hasDraft(1))")
check("何も変えていない方向（0）が、書きかけに数えられていない", !e.hasDraft(0) && e.otherDraftCount == 0, "\(e.otherDraftCount)")
resetFile(); cleanBroken()

// 読めない間に、何も変えずに方向を切り替えても、書きかけが増えない
breakFile(); e.reload(); e.select(3); e.select(0); e.select(5)
check("読めない間に、何も変えずに方向を切り替えても、書きかけは増えない", e.otherDraftCount == 0 && !e.hasDraft(0) && !e.hasDraft(3), "\(e.otherDraftCount)")
resetFile(); cleanBroken()

// 読めない一覧にも、見本は入る（元は clock.broken-… に残る）。入力途中の内容が無ければ、「入力の途中」とは言わない／あれば言う
breakFile(); e.reload(); e.select(1)
e.loadSample()
check("読めない一覧にも、見本は入る（読めなかった中身は clock.broken-… に残る）",
      ClockStore.read(url).slots == ClockLogic.sample && e.message?.ok == true && broken().count == 1 && e.message?.text.contains("clock.broken-") == true, e.message?.text ?? "")
check("入力途中の内容が無かったので、成功の知らせに「入力の途中」とは書かない", e.message?.text.contains("入力の途中") == false, e.message?.text ?? "")
resetFile(); cleanBroken()
e.name = "見本で消える書きかけ"; breakFile(); e.reload(); e.select(1)               // 方向 0 に、読めない間に取っておいた書きかけ
e.loadSample()
check("読めない間に取っておいた書きかけが、見本で消えるときも、成功の知らせに書く",
      e.message?.ok == true && e.message?.text.contains("入力の途中だった内容は、見本に入れ替わりました") == true, e.message?.text ?? "")
resetFile(); cleanBroken()

// 一部だけ読めない一覧：読めた方向の外からの変更は、入力欄に出る（読めた分は、保存済みとして扱う）。保存したときは、退避したことを知らせる
let partial = Data("{\"up\":{\"name\":\"x\",\"kind\":\"exec\",\"target\":\"/bin/ls\"},\"down\":{\"name\":\"外から部分\",\"kind\":\"key\",\"target\":\"cmd+j\"}}".utf8)
e.select(4); e.name = "入力 4"
try! partial.write(to: url); e.reload()
check("一部だけ読めない一覧でも、読めた方向（下）の外からの変更は、入力欄に出る", e.name == "外から部分" && e.notices.contains { $0.contains("1 件") }, "\(e.name) \(e.notices)")
check("一部だけ読めない一覧（読めない項目 1 件）は、「読めない」ではない：unreadable は false（ほかの方向は読めている。押せない理由の 1 行は出さない）",
      !e.unreadable && e.slots[0] == nil && e.slots[4]?.name == "外から部分", "\(e.unreadable) \(e.slots.map { $0?.name ?? "-" })")
e.select(0); e.name = "コピー（再）"; e.kind = "key"; e.target = "cmd+c"; e.apply()
check("一部読めない一覧へ保存したときも、読めなかった中身を退避したと、知らせに書く", e.message?.ok == true && e.message?.text.contains("clock.broken-") == true, e.message?.text ?? "")
resetFile(); cleanBroken()


// ---- 8 回目の査読（R8-01・R8-05）：読めない間の「この方向に設定」と、読めるうちに作った書きかけ ----
resetFile(); cleanBroken()
breakFile(); e.reload(); e.select(2)
check("（前提）読めない間は、ダイヤルは空に見え、入力欄には最後に読めた内容が出ている", e.allEmpty && e.name == ClockLogic.sample[2]!.name && !e.fieldsChanged, "\(e.allEmpty) \(e.name)")
check("読めない間、入力欄を触っていないなら「この方向に設定」の元（dirty）は false（前の内容のまま、1 方向だけの一覧に書き換えない）", !e.dirty, "\(e.dirty)")
let brokenBytes = (try? Data(contentsOf: url))
e.name = e.name + "（変更）"
check("読めない間でも、入力を変えれば dirty は true（設定できる）", e.dirty && e.fieldsChanged, "\(e.dirty) \(e.fieldsChanged)")
check("ここまでは、読めない一覧のファイルは書き換わっていない（押すまで変わらない）", (try? Data(contentsOf: url)) == brokenBytes && broken().isEmpty)
resetFile(); cleanBroken()
check("読めるときは、触っていない入力欄の dirty は false・変えれば true（これまでどおり）", { e.select(1); let a = !e.dirty; e.name = e.name + "x"; return a && e.dirty }())
resetFile(); cleanBroken()

// 読めない間だけ、画面に「押せない理由」を出す（unreadable）
resetFile(); cleanBroken()
check("読めるときは、unreadable は false", !e.unreadable)
breakFile(); e.reload()
check("読めないとき、unreadable は true", e.unreadable)
e.select(4)
check("読めない間に方向を切り替えても、unreadable は true のまま", e.unreadable)
repairFile()
check("読めるようになると、unreadable は false に戻る", !e.unreadable)
breakFile(); e.reload(); e.loadSample()
check("読めない一覧に見本を入れると、unreadable は false（読める一覧になった）", !e.unreadable && ClockStore.read(url).slots == ClockLogic.sample)
resetFile(); cleanBroken()
// 画面は「読めない」と思っているときに、外から直されて中身がある（reload を通らない）→「見本を入れる」は断り、いまの内容を表示する。そのとき unreadable も false に戻る
breakFile(); e.reload()
check("（前提）読めないと思っている", e.unreadable)
_ = ClockStore.write(ClockLogic.sample, to: url)
e.loadSample()
check("読めない間に外から直されていて、見本を断る道でも、unreadable は false に戻る（押せない理由の 1 行が出続けない）",
      !e.unreadable && e.message?.ok == false && e.message?.text.contains("すでに設定がある") == true && e.slots == ClockLogic.sample, "\(e.unreadable) \(e.message?.text ?? "")")
resetFile(); cleanBroken()

// 読めるうちに作った書きかけを持って、読めない間に、その方向へ戻る（書きかけは消えず、入力欄に戻る）
e.select(3); e.name = "読めるうちの書きかけ"; e.select(0)
check("（前提）読めるうちに作った書きかけが、ほかの方向（3）にある", e.hasDraft(3) && e.otherDraftCount == 1, "\(e.otherDraftCount)")
breakFile(); e.reload()
check("読めなくなっても、ほかの方向の書きかけは、数えられたまま", e.hasDraft(3) && e.otherDraftCount == 1, "\(e.otherDraftCount)")
e.select(3)
check("読めるうちに作った書きかけを持って、読めない間にその方向へ戻っても、書きかけは消えず、入力欄に戻る", e.name == "読めるうちの書きかけ" && e.hasDraft(3), e.name)
resetFile(); cleanBroken()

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
                     ("folder", "~/Downloads", true), ("folder", "Downloads", false), ("script", "date | pbcopy", true), ("script", "  ", false),
                     ("deskpet", "chat", true), ("deskpet", "ai-clipboard", true), ("deskpet", "unknown", false)] {
    e.name = "試し"; e.kind = k; e.target = t
    check("入力の確かめ \(k) \(t.prefix(20))：\(good ? "通る" : "断る")", (e.check.entry != nil) == good && (good || e.check.problem != nil))
}
e.name = ""; e.selectDeskpetAction("pomodoro")
check("Deskpet 操作を選ぶと kind・target と既定の表示名が入る", e.kind == "deskpet" && e.target == "pomodoro" && e.name == "ポモドーロ" && e.check.entry != nil)
e.selectDeskpetAction("hide")
check("別の Deskpet 操作へ切り替えると既定の表示名も追従する", e.target == "hide" && e.name == "しばらく隠れる")
e.name = "30分休憩"; e.selectDeskpetAction("chat")
check("自分で変えた表示名は、別の Deskpet 操作へ切り替えても上書きしない", e.target == "chat" && e.name == "30分休憩")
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

// ---- 前面アプリ別プロファイル（Sec H）：追加・切替・編集・空にする・削除・保存 ----
_ = ClockStore.write(ClockLogic.sample, appSlots: [:], to: url); e.reload(); e.select(0)
check("プロファイル初期状態：共通（selectedAppID == nil）で、アプリ別は空、activeProfileSlots は共通と同じ",
      e.selectedAppID == nil && e.appSlots.isEmpty && e.activeProfileSlots == e.slots)
e.addAppProfile("com.apple.Safari")
check("プロファイル追加：Safari が選択され、空の 8 方向になり、入力欄も空に同期される（共通は変わらない）",
      e.selectedAppID == "com.apple.Safari" && e.appSlots["com.apple.Safari"]?.count == 8 && e.allEmpty && e.isBlank && e.slots == ClockLogic.sample)
e.name = "新規タブ"; e.kind = "key"; e.target = "cmd+t"; e.apply()
check("アプリ別保存：Safari の上（0）に保存され、clock.json の apps に書かれ、共通の上は変わらない",
      e.message?.ok == true && ClockStore.read(url).appSlots["com.apple.Safari"]?[0]?.name == "新規タブ"
      && ClockStore.read(url).slots[0] == ClockLogic.sample[0] && e.activeProfileSlots[0]?.name == "新規タブ")
let resolvedSafari = ClockLogic.resolveSlots(base: e.slots, appSlots: e.appSlots, bundleID: "com.apple.Safari")
check("アプリ別の継承解決：設定した上（0）は Safari 用、未設定の下（4）は共通（貼り付け）を継承する",
      resolvedSafari[0]?.name == "新規タブ" && resolvedSafari[4]?.name == "貼り付け")
e.selectProfile(nil)
check("共通へ切替：selectedAppID が nil に戻り、入力欄が共通の上（コピー）に同期される",
      e.selectedAppID == nil && e.name == "コピー" && e.target == "cmd+c" && !e.dirty)
e.select(2); e.name = "全選択2"; e.kind = "key"; e.target = "cmd+a"; e.apply()
check("共通の編集でアプリ別設定が消えない",
      ClockStore.read(url).slots[2]?.name == "全選択2" && ClockStore.read(url).appSlots["com.apple.Safari"]?[0]?.name == "新規タブ")
e.select(0); e.selectProfile("com.apple.Safari")
check("アプリ別へ再切替：入力欄が Safari の上（新規タブ）に同期される",
      e.selectedAppID == "com.apple.Safari" && e.name == "新規タブ" && e.target == "cmd+t" && !e.dirty)
e.select(4)
check("アプリ別の未設定方向：入力欄は空で、共通を継承する状態", e.isBlank && e.activeProfileSlots[4] == nil && e.slots[4]?.name == "貼り付け")
e.select(0); e.clear()
check("アプリ別の空にする：Safari の上だけが空になり、共通の上は残り、プロファイル選択は維持される",
      e.activeProfileSlots[0] == nil && e.isBlank && ClockStore.read(url).slots[0]?.name == "コピー"
      && ClockStore.read(url).appSlots["com.apple.Safari"] == nil && e.selectedAppID == "com.apple.Safari" && e.appSlots["com.apple.Safari"] != nil)
e.name = "新規タブ"; e.kind = "key"; e.target = "cmd+t"; e.apply()
e.addAppProfile("com.microsoft.VSCode")
e.select(2); e.name = "コマンド"; e.kind = "key"; e.target = "shift+cmd+p"; e.apply()
check("複数アプリプロファイル：Safari と VSCode の両方が保存される",
      ClockStore.read(url).appSlots["com.apple.Safari"]?[0]?.name == "新規タブ"
      && ClockStore.read(url).appSlots["com.microsoft.VSCode"]?[2]?.name == "コマンド")
e.removeAppProfile("com.microsoft.VSCode")
check("プロファイル削除：VSCode が消えて共通へ戻り、Safari の設定は残り、入力欄も共通に同期される",
      e.selectedAppID == nil && e.appSlots["com.microsoft.VSCode"] == nil && ClockStore.read(url).appSlots["com.microsoft.VSCode"] == nil
      && ClockStore.read(url).appSlots["com.apple.Safari"]?[0]?.name == "新規タブ" && e.name == "全選択2")
e.removeAppProfile("com.apple.Safari")
check("プロファイル削除（全削除）：appSlots が空になり、ファイルからも消える",
      e.appSlots.isEmpty && ClockStore.read(url).appSlots.isEmpty)
check("画面のつながり（プロファイル UI）：編集対象ピッカー・起動中アプリ追加メニュー・削除ボタン・継承表示がある",
      pageSrc.contains("ClockProfileBar(e: e)") && pageSrc.contains("共通（すべて）")
      && pageSrc.contains("起動中のアプリを追加…") && pageSrc.contains("このアプリ設定を削除")
      && pageSrc.contains("未設定（共通を継承"))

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

// ---- 描いた画面の中身を、文字認識（Vision）で読んで確かめる（T06）----
// 色のばらつきだけでは、ダイヤルや入力欄が消えても、枠の色で通ってしまう。描いた画像から文字と位置を読み、
// ページに何が出ているか・ダイヤルの 8 つのラベルが正しい向きに並んでいるかを見る。
// 最初の 1 回だけ、認識の準備に十数秒かかることがある（その後は 1 秒ほど）。認識できる文字は、画面の文字（小さい字は読み違えることがある）
struct Seen { var text: String; var box: CGRect }          // box：画像の中の正規化した位置（左下が原点）
func readText(_ img: NSImage) -> (items: [Seen], w: CGFloat, h: CGFloat)? {
    guard let t = img.tiffRepresentation, let rep = NSBitmapImageRep(data: t), let cg = rep.cgImage else { return nil }
    let req = VNRecognizeTextRequest()
    req.recognitionLevel = .accurate; req.recognitionLanguages = ["ja-JP", "en-US"]; req.usesLanguageCorrection = false
    do { try VNImageRequestHandler(cgImage: cg, options: [:]).perform([req]) } catch { return nil }
    let items = (req.results ?? []).compactMap { o -> Seen? in o.topCandidates(1).first.map { Seen(text: $0.string.replacingOccurrences(of: " ", with: ""), box: o.boundingBox) } }
    return (items, CGFloat(cg.width), CGFloat(cg.height))
}
/// ダイヤルのラベル（方向 0〜7 の名前）が、方向どおりの向きに並んでいるか。向かい合う 2 つ（i と i+4）の真ん中をダイヤルの中心とみなして、
/// 各ラベルの向き（上から時計回りの角度）が、i × 45 度から 12 度以内（実測は 1 度以内）で、中心からの距離が、置き場所（ダイヤルの半径 × 0.70）から 15 以内（実測は 1 以内。幅 780 の画面に換算）かを見る。戻り値は（見つかったラベルの数・中心の推定に使えた向かい合いの組の数・ずれたラベル）
let labelDist = ClockDialPicker.size / 2 * 0.70                                  // ラベルの置き場所（中心から）。Sources/StudioClock.swift の labelR = R * 0.70 と同じ（texts の見張りで固定）
func dialCheck(_ r: (items: [Seen], w: CGFloat, h: CGFloat), names: [String]) -> (found: Int, pairs: Int, bad: [String]) {
    func center(_ s: Seen) -> CGPoint { CGPoint(x: s.box.midX * r.w, y: s.box.midY * r.h) }
    let cands = names.map { n in r.items.filter { $0.text == n } }
    var mids: [CGPoint] = []
    for i in 0..<4 where cands[i].count == 1 && cands[i + 4].count == 1 {
        let a = center(cands[i][0]), b = center(cands[i + 4][0]); mids.append(CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2))
    }
    guard mids.count >= 2 else { return (cands.filter { !$0.isEmpty }.count, mids.count, ["中心を決められない"]) }
    let c = CGPoint(x: mids.map { $0.x }.reduce(0, +) / CGFloat(mids.count), y: mids.map { $0.y }.reduce(0, +) / CGFloat(mids.count))
    var bad: [String] = []
    for i in 0..<8 where !cands[i].isEmpty {
        let p = cands[i].map(center).min { hypot($0.x - c.x, $0.y - c.y) < hypot($1.x - c.x, $1.y - c.y) }!
        var deg = atan2(Double(p.x - c.x), Double(p.y - c.y)) * 180 / Double.pi; if deg < 0 { deg += 360 }      // 上（画像の上）が 0 度・時計回り
        let diff = abs(deg - Double(i) * 45), off = min(diff, 360 - diff)
        let norm = hypot(p.x - c.x, p.y - c.y) / (r.w / 780)                       // 幅 780 の画面に換算した距離（画面の倍率によらない）
        if off > 12 || abs(norm - labelDist) > 15 { bad.append("\(names[i])：\(Int(deg)) 度・中心から \(Int(norm))（期待 \(Int(labelDist))）") }
    }
    return (cands.filter { !$0.isEmpty }.count, mids.count, bad)
}
do {
    ClockEditor.shared.select(0); ClockEditor.shared.kind = "key"; ClockEditor.shared.target = "cmd+c"
    if let img = Studio.render(page: .clock, dark: false, size: CGSize(width: 780, height: 1300)), let r = readText(img) {
        let all = r.items.map { $0.text }.joined(separator: "\n")
        let names = ClockLogic.sample.map { $0!.name }
        let d = dialCheck(r, names: names)
        let minLabels = r.w >= 700 ? 8 : 7          // 実測：等倍の画像（幅 1560）では、8 つとも毎回読めた。幅の小さい画像は、小さい字を読み違えることがあるので 7 つまで
        check("画面の文字（読めた：\(r.items.count) 行）：ページの見出し・ダイヤル・入力欄・許可・ファイルの 4 つの枠が、画面に出ている",
              ["ダイヤル", "操作の許可", "一覧のファイル", "この方向に設定", "この方向を空にする", "表示名"].allSatisfy { all.contains($0) } && all.contains("クロックアクション"), String(all.prefix(200)))
        check("ダイヤルの文字：8 つのラベルが（幅の小さい画像では 7 つ以上）読めて、向かい合う組から中心を決められる（\(d.found) 個・\(d.pairs) 組）", d.found >= minLabels && d.pairs >= 2, "\(d)")
        check("ダイヤルの向き：ラベルが、上（コピー）から時計回りに、方向どおりの向き・置き場所（半径の 0.70 倍）に並んでいる（上下左右が逆・入れ替わり・ずれを見つける）", d.bad.isEmpty && d.found >= minLabels, "\(d.bad)")
        check("入力欄：いま選んでいる方向（上）の見出し・操作が出ている（上（12 時）の操作）", all.contains("上（12時）の操作") || all.contains("上(12時)の操作"), String(all.prefix(300)))
        check("危ない注意：⌘C のときは、注意が出ていない", !all.contains("注意："))
        // ⌘Q のとき、注意が画面に出る
        ClockEditor.shared.target = "cmd+q"
        if let img2 = Studio.render(page: .clock, dark: false, size: CGSize(width: 780, height: 1300)), let r2 = readText(img2) {
            let all2 = r2.items.map { $0.text }.joined(separator: "\n")
            check("危ない注意：⌘Q のときは、注意（アプリを終了する、の意味）が、画面に出ている", all2.contains("注意") && all2.contains("終了"), String(all2.suffix(300)))
        } else { check("危ない注意：描いた画面から文字を読めた", false) }
        ClockEditor.shared.target = "cmd+c"
        // ほかの方向に書きかけがあるとき、その件数が画面に出る（書きかけが無いとき（上の画面）は、出ていない）
        check("書きかけの案内：書きかけが無いときは、画面に出ていない", !all.contains("書きかけが"))
        let savedName3 = ClockEditor.shared.slots[3]?.name ?? ""
        ClockEditor.shared.select(3); ClockEditor.shared.name = "書きかけ 3"; ClockEditor.shared.select(0)
        if let img3 = Studio.render(page: .clock, dark: false, size: CGSize(width: 780, height: 1300)), let r3 = readText(img3) {
            let all3 = r3.items.map { $0.text }.joined(separator: "\n")
            check("書きかけの案内：ほかの方向に書きかけがあると、画面に「書きかけが 1 件」と出る", all3.contains("書きかけが1件"), String(all3.prefix(400)))
        } else { check("書きかけの案内：描いた画面から文字を読めた", false) }
        ClockEditor.shared.select(3); ClockEditor.shared.name = savedName3; ClockEditor.shared.select(0)
        // 読めない間は、押せない理由が画面に出る（読めるときの上の画面（all）には、出ていない）
        // 文は、画面の幅で折り返されるので、行の区切りをはさまずに、つないで探す（折り返しの位置が変わっても、探せるように）
        check("押せない理由：読めるときは、画面に出ていない", !r.items.map { $0.text }.joined().contains("変えるまで"))
        try? Data("{ これは JSON ではない".utf8).write(to: url); ClockEditor.shared.reload()
        if let img4 = Studio.render(page: .clock, dark: false, size: CGSize(width: 780, height: 1300)), let r4 = readText(img4) {
            _ = Studio.writePNG(img4, to: URL(fileURLWithPath: out).appendingPathComponent("clock_unreadable_light.png"))      // 目で見て確かめるための保存
            let flat4 = r4.items.map { $0.text }.joined()
            // 文字認識は、小さい字の 1 行（英字の clock.json を含む 1 行目）を、丸ごと落とすことがある（描いた画像を目で見ると、1 行目は出ている）。
            // そこで、1 行目には頼らず、2 行目以降の文（「変えるまでは…押せません」）で見る。この文は、読めるときの画面には無い
            check("押せない理由：読めない間は、フォームの近くに「変えるまでは「この方向に設定」は押せません」と出ている（読めるときの画面には出ない）",
                  flat4.contains("変えるまで") && flat4.contains("押せません"), "「変え」を含む行：" + r4.items.filter { $0.text.contains("変え") }.map { "[\($0.text)]" }.joined())
        } else { check("押せない理由：描いた画面から文字を読めた", false) }
        _ = ClockStore.write(ClockLogic.sample, to: url); ClockEditor.shared.reload(); cleanBroken()
    } else { check("画面の文字：描いた画面を、文字認識で読めた（Vision が使えない・描けない）", false) }
}

print("ok=\(ok) ng=\(ng)")
exit(ng == 0 ? 0 : 1)
