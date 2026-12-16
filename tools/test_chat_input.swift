import AppKit
var failed = 0
func check(_ c: Bool, _ m: String) { if !c { failed += 1; print("FAIL: \(m)") } else { print("ok: \(m)") } }

// --- 純粋ロジック
check(ChatInputLogic.prepare("こんにちは\n元気ですか") == "こんにちは 元気ですか", "改行は空白 1 つに")
check(ChatInputLogic.prepare("  a  \n\n\n  b ") == "a b", "空行・前後の空白は除く")
check(ChatInputLogic.prepare("\n \n") == "", "空白だけは空")
check(ChatInputLogic.prepare("Hello\nworld") == "Hello world", "英語は単語がくっつかない")
check(ChatInputLogic.prepare(String(repeating: "あ", count: 500)).count == 400, "送信は 400 文字まで")
check(ChatInputLogic.clamp(String(repeating: "あ", count: 401)).count == 400 && ChatInputLogic.clamp("abc") == "abc", "入力の上限")
check(ChatInputLogic.decide(shift: false, option: false, composing: false) == .submit, "Enter は送信")
check(ChatInputLogic.decide(shift: true, option: false, composing: false) == .newline, "Shift+Enter は改行")
check(ChatInputLogic.decide(shift: false, option: true, composing: false) == .newline, "Option+Enter は改行")
check(ChatInputLogic.decide(shift: false, option: false, composing: true) == .ignore, "変換中の Enter は IME に任せる")
check(ChatInputLogic.decide(shift: true, option: false, composing: true) == .ignore, "変換中は Shift でも触らない")
check(ChatInputLogic.prepare("a\tb") == "a b", "タブは空白に（語がくっつかない）")
check(ChatInputLogic.room(current: 395, replacing: 0) == 5 && ChatInputLogic.room(current: 400, replacing: 10) == 10 && ChatInputLogic.room(current: 400, replacing: 0) == 0, "入れられる文字数")
let vis = NSRect(x: 0, y: 0, width: 1000, height: 800)
check(ChatInputLogic.clampY(790, height: 100, visible: vis) == 696 && ChatInputLogic.clampY(-5, height: 100, visible: vis) == 4 && ChatInputLogic.clampY(300, height: 100, visible: vis) == 300 && ChatInputLogic.clampY(790, height: 100, visible: nil) == 790, "窓の y は画面内に収める／画面不明ならそのまま")
check(ChatInputLogic.panelHeight(0) == 40 && ChatInputLogic.panelHeight(10_000) == ChatInputLogic.maxHeight + 16, "高さは下限と上限")

// --- 実体（画面に出さず検証）
let w: CGFloat = 360
let v = ChatInputView(frame: NSRect(x: 0, y: 0, width: w, height: ChatInputLogic.panelHeight(ChatInputLogic.minHeight)))
let win = NSWindow(contentRect: v.frame, styleMask: [.borderless], backing: .buffered, defer: false)
win.contentView = v
var resized: [CGFloat] = [], submitted: [String] = [], cancelled = 0
v.onResize = { h in resized.append(h); var f = win.frame; f.size.height = h; win.setFrame(f, display: false) }
v.onSubmit = { submitted.append($0) }
v.onCancel = { cancelled += 1 }
v.placeholder = "NVIDIA NIM に送る（Shift+Enter で改行）"
func type(_ s: String) { v.text.insertText(s, replacementRange: NSRange(location: NSNotFound, length: 0)) }
func pump() { v.layoutSubtreeIfNeeded(); RunLoop.current.run(until: Date().addingTimeInterval(0.05)); v.layoutSubtreeIfNeeded() }
func render(_ name: String) {
    pump()
    guard let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
    v.cacheDisplay(in: v.bounds, to: r)
    let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : NSTemporaryDirectory()
    try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
    try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out + "/\(name).png"))
}
pump(); render("chat_empty")
let h0 = v.desiredHeight
check(h0 == 40 && resized.isEmpty, "空のときは 1 行ぶん・窓は動かさない (\(h0))")

type("今日はとても長い文章を入力していきます。")
pump(); check(v.desiredHeight == h0, "1 行に収まるなら高さは変わらない")

type(String(repeating: "あいうえおかきくけこ", count: 6))
pump(); render("chat_wrap")
check(v.desiredHeight > h0 && !resized.isEmpty, "折り返すと高さが伸びる (\(v.desiredHeight))")
check(win.frame.height == v.desiredHeight, "窓の高さに反映される")
let wrapped = v.desiredHeight

// 改行は Shift+Enter、送信は Enter
check(v.handle(#selector(NSResponder.insertNewline(_:)), shift: true, option: false, composing: false) && submitted.isEmpty, "Shift+Enter は送らない")
check(v.text.string.hasSuffix("\n"), "Shift+Enter で改行が入る")
type("二行目です")
pump(); check(v.desiredHeight > wrapped, "改行でさらに伸びる")

// 上限（長文でも画面を占領しない）
for _ in 0..<30 { type(String(repeating: "行", count: 19) + "\n") }
pump(); render("chat_max")
check(v.desiredHeight == ChatInputLogic.maxHeight + ChatInputLogic.margin, "上限で止まる (\(v.desiredHeight))")
check(v.text.string.count == ChatInputLogic.limit, "400 文字でちょうど止まる (\(v.text.string.count))")

// 送信
check(v.handle(#selector(NSResponder.insertNewline(_:)), shift: false, option: false, composing: true) == false && submitted.isEmpty, "変換中の Enter は送らない")
check(v.handle(#selector(NSResponder.insertNewline(_:)), shift: false, option: false, composing: false), "Enter は処理済み")
check(submitted.count == 1 && !submitted[0].contains("\n") && submitted[0].hasPrefix("今日は") && submitted[0].count <= 400, "送信文は 1 行に整えられる")
check(v.handle(#selector(NSResponder.cancelOperation(_:)), shift: false, option: false, composing: true) == false && cancelled == 0, "変換中の Esc は閉じない")
check(v.handle(#selector(NSResponder.cancelOperation(_:)), shift: false, option: false, composing: false) && cancelled == 1, "Esc で閉じる")
check(v.handle(#selector(NSResponder.moveLeft(_:)), shift: false, option: false, composing: false) == false, "他のコマンドは標準動作")

// 400 文字上限：打つ時点で止まる
v.text.string = ""; v.textDidChange(Notification(name: NSText.didChangeNotification))
type(String(repeating: "あ", count: 450)); pump()
check(v.text.string.count == 400, "上限を超えた入力は入力時点で切る")

// 上限付近での挿入・貼り付けと Undo（以前は Undo で落ちた）
v.text.string = ""; v.textDidChange(Notification(name: NSText.didChangeNotification))
type(String(repeating: "a", count: 395)); pump()
v.text.setSelectedRange(NSRange(location: 100, length: 0))
type(String(repeating: "B", count: 10)); pump()
check(v.text.string.count == 400, "上限ちょうどで止まる (\(v.text.string.count))")
check((v.text.string as NSString).substring(with: NSRange(location: 100, length: 5)) == "BBBBB" && (v.text.string as NSString).substring(with: NSRange(location: 105, length: 1)) == "a", "貼り付けは入る分だけ・位置は保たれる")
check(v.text.selectedRange().location == 105, "カーソルは挿入の直後 (\(v.text.selectedRange().location))")
v.text.undoManager?.undo(); pump()
check(v.text.string.count <= 400, "Undo しても落ちない・上限内 (\(v.text.string.count))")
v.text.undoManager?.redo(); pump()
check(v.text.string.count <= 400, "Redo も同様")
v.text.string = ""; v.textDidChange(Notification(name: NSText.didChangeNotification))
type(String(repeating: "a", count: 400)); type("zzz"); pump()
check(v.text.string.count == 400 && !v.text.string.contains("z"), "満杯では追加できない")
v.text.setSelectedRange(NSRange(location: 0, length: 5)); type("XY"); pump()
check(v.text.string.hasPrefix("XYaaa") && v.text.string.count == 397, "選択範囲の置き換えは長さの差で判定 (\(v.text.string.count))")
// 絵文字（複数 UTF-16 単位）でも壊れない
v.text.string = ""; v.textDidChange(Notification(name: NSText.didChangeNotification))
type(String(repeating: "a", count: 399)); type("😀😀"); pump()
check(v.text.string.count == 400 && v.text.string.hasSuffix("😀") && !v.text.string.unicodeScalars.contains { $0.value == 0xFFFD }, "絵文字は 1 文字単位で入る・欠けない")

// 全部消すと元の高さへ縮む／案内文が戻る
v.text.string = ""; v.textDidChange(Notification(name: NSText.didChangeNotification)); pump(); render("chat_cleared")
check(v.desiredHeight == h0 && win.frame.height == h0, "空に戻すと縮む")

print(failed == 0 ? "ALL OK" : "FAILED \(failed)"); exit(failed == 0 ? 0 : 1)
