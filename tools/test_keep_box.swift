import AppKit

// Minimal stubs so Sources/Keep.swift compiles standalone for KeepBox unit tests
final class App {
    let defaults: UserDefaults
    var spoken: [String] = []
    init(defaults: UserDefaults) { self.defaults = defaults }
    func speak(_ text: String) { spoken.append(text) }
    func line(_ key: String, _ fallback: String) -> String { fallback }
}

enum TextDropLogic {
    enum Outcome: Equatable { case keep(String), empty, tooLong, full }
    static func judge(_ raw: String, existing count: Int) -> Outcome {
        switch KeepLogic.validateAdd(raw, existingCount: count) {
        case .ok(let t): return .keep(t)
        case .empty: return .empty
        case .tooLong: return .tooLong
        case .full: return .full
        }
    }
}

struct ClockChord {}
enum ClockKey {
    static func parse(_ s: String) -> ClockChord? { s == "cmd+v" ? ClockChord() : nil }
}
enum ClockKeys {
    static var trusted: Bool { false }
    static func post(_ c: ClockChord) -> Bool { false }
}

@main
enum TestKeepBox {
    static func main() {
        var ok = 0, ng = 0
        func check(_ t: String, _ c: Bool) { if c { ok += 1; print("OK \(t)") } else { ng += 1; print("NG \(t)") } }

        func makeBox() -> (KeepBox, UserDefaults, String) {
            let suite = "jp.deskpet.test.keepbox.\(UUID().uuidString)"
            let ud = UserDefaults(suiteName: suite)!
            ud.removePersistentDomain(forName: suite)
            let box = KeepBox()
            box.defaultsProvider = { ud }
            return (box, ud, suite)
        }

        func loadKeeps(_ ud: UserDefaults) -> [Keep] {
            KeepLogic.decode(ud.data(forKey: KeepBox.key)).keeps
        }

        // 1. addFromClipboard
do {
    let (box, ud, suite) = makeBox()
    defer { ud.removePersistentDomain(forName: suite) }
    var msgs: [String] = []
    box.say = { msgs.append($0) }

    box.readClipboard = { nil }
    check("addFromClipboard：nil なら false と案内", !box.addFromClipboard() && msgs.last == "クリップボードに文章がありません。")

    box.readClipboard = { "  \n\t " }
    check("addFromClipboard：空白のみなら false と案内", !box.addFromClipboard() && msgs.last == "クリップボードに文章がありません。")

    box.readClipboard = { String(repeating: "あ", count: 501) }
    check("addFromClipboard：501字は false と案内", !box.addFromClipboard() && msgs.last == KeepLogic.tooLongMessage && loadKeeps(ud).isEmpty)

    box.readClipboard = { "  クリップボードの文  " }
    check("addFromClipboard：正常なら true・保存・案内", box.addFromClipboard() && msgs.last == "キープしました。" && loadKeeps(ud).map(\.text) == ["クリップボードの文"])

    for i in 2...7 {
        box.readClipboard = { "メモ\(i)" }
        _ = box.addFromClipboard()
    }
    check("addFromClipboard：7件まで保存", loadKeeps(ud).count == 7)

    box.readClipboard = { "8件目" }
    check("addFromClipboard：上限到達時は false と案内", !box.addFromClipboard() && msgs.last == KeepLogic.fullMessage && loadKeeps(ud).count == 7)
}

// 2. addText (silent: false / true)
do {
    let (box, ud, suite) = makeBox()
    defer { ud.removePersistentDomain(forName: suite) }
    var msgs: [String] = []
    box.say = { msgs.append($0) }

    check("addText：silent=true は発話せず保存", box.addText("静かに保存", silent: true) && msgs.isEmpty && loadKeeps(ud).map(\.text) == ["静かに保存"])
    check("addText：silent=false は発話して保存", box.addText("声あり保存", silent: false) && msgs == ["キープしました。"] && loadKeeps(ud).count == 2)
    check("addText：空文字 silent=true は発話せず false", !box.addText("   ", silent: true) && msgs.count == 1)
    check("addText：空文字 silent=false は発話して false", !box.addText("   ", silent: false) && msgs.last == KeepLogic.emptyMessage)
    check("addText：長すぎ silent=true は発話せず false", !box.addText(String(repeating: "a", count: 501), silent: true) && msgs.count == 2)
}

// 3. quickPaste / quickPasteLatest
do {
    let (box, ud, suite) = makeBox()
    defer { ud.removePersistentDomain(forName: suite) }
    var msgs: [String] = []
    var copied: [String] = []
    var pasted = 0
    var scheduledDelays: [TimeInterval] = []
    box.say = { msgs.append($0) }
    box.writeClipboard = { copied.append($0) }
    box.schedulePaste = { delay, work in scheduledDelays.append(delay); work() }

    check("quickPasteLatest：空なら false と案内", !box.quickPasteLatest() && msgs.last == KeepLogic.noKeepMessage && copied.isEmpty)
    check("quickPaste：存在しない id は false", !box.quickPaste(id: "missing") && copied.isEmpty)

    _ = box.addText("古いメモ", silent: true)
    _ = box.addText("最新メモ", silent: true)
    let saved = loadKeeps(ud)
    let firstID = saved[0].id

    // Case A: trusted=true, selfIsFront=false, sendPaste=true
    box.trusted = { true }
    box.selfIsFront = { false }
    box.sendPaste = { pasted += 1; return true }
    msgs.removeAll(); copied.removeAll(); scheduledDelays.removeAll()
    check("quickPaste(id:)：許可あり＆他アプリ前面でコピー＋貼り付け送信", box.quickPaste(id: firstID) && copied == ["古いメモ"] && pasted == 1 && scheduledDelays == [0.08] && msgs.isEmpty)

    // Case B: quickPasteLatest with trusted=true, selfIsFront=false
    copied.removeAll(); pasted = 0
    check("quickPasteLatest：最新メモをコピー＋貼り付け送信", box.quickPasteLatest() && copied == ["最新メモ"] && pasted == 1 && msgs.isEmpty)

    // Case C: trusted=false (許可なし → 許可ダイアログは出さずコピーのみ案内)
    box.trusted = { false }
    box.selfIsFront = { false }
    copied.removeAll(); pasted = 0; msgs.removeAll(); scheduledDelays.removeAll()
    check("quickPaste：許可なしなら貼り付けずコピーのみ案内", box.quickPasteLatest() && copied == ["最新メモ"] && pasted == 0 && scheduledDelays.isEmpty && msgs == ["コピーしました（⌘V で貼り付けられます）。"])

    // Case D: trusted=true, selfIsFront=true (Deskpet 自身が前面 → 貼り付けずコピーのみ案内)
    box.trusted = { true }
    box.selfIsFront = { true }
    copied.removeAll(); pasted = 0; msgs.removeAll(); scheduledDelays.removeAll()
    check("quickPaste：Deskpet 前面なら貼り付けずコピーのみ案内", box.quickPasteLatest() && copied == ["最新メモ"] && pasted == 0 && scheduledDelays == [0.08] && msgs == ["コピーしました（⌘V で貼り付けられます）。"])

    // Case E: trusted=true, selfIsFront=false, sendPaste=false (送信失敗 → コピーのみ案内)
    box.trusted = { true }
    box.selfIsFront = { false }
    box.sendPaste = { pasted += 1; return false }
    copied.removeAll(); pasted = 0; msgs.removeAll()
    check("quickPaste：送信失敗時はコピー案内へフォールバック", box.quickPasteLatest() && copied == ["最新メモ"] && pasted == 1 && msgs == ["コピーしました（⌘V で貼り付けられます）。"])
}

// 4. fillMenu
do {
    let (box, ud, suite) = makeBox()
    defer { ud.removePersistentDomain(forName: suite) }

    let emptyMenu = NSMenu()
    box.fillMenu(emptyMenu)
    let emptyTop = emptyMenu.items.first
    check("fillMenu：0件でもサブメニューと『クリップボードからキープ』がある", emptyTop?.title == "キープ中のメモ（0/7）" && emptyTop?.submenu?.items.map(\.title) == ["クリップボードからキープ"])

    _ = box.addText("最初のメモ", silent: true)
    _ = box.addText("2つ目のメモ", silent: true)
    let menu = NSMenu()
    box.fillMenu(menu)
    let top = menu.items.first
    let subItems = top?.submenu?.items ?? []
    check("fillMenu：2件のサブメニュータイトル", top?.title == "キープ中のメモ（2/7）")
    check("fillMenu：先頭に『クリップボードからキープ』＋区切り線＋2件", subItems.count == 4 && subItems[0].title == "クリップボードからキープ" && subItems[1].isSeparatorItem && subItems[2].title == "最初のメモ" && subItems[3].title == "2つ目のメモ")
    let opsTitles = subItems[2].submenu?.items.map { $0.isSeparatorItem ? "---" : $0.title } ?? []
    check("fillMenu：各キープ項目のサブメニュー先頭が『すぐ貼り付け』で既存項目も維持", opsTitles == ["すぐ貼り付け", "コピー", "見る…", "編集…", "---", "消す…"])
}

        print("\(ok) OK / \(ng) NG")
        exit(ng == 0 ? 0 : 1)
    }
}
