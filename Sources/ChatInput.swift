import AppKit

// チャット入力欄。複数行で、行数に応じて高さが伸びる（上限を超えたら縦スクロール）。
// Enter＝送信、Shift+Enter／Option+Enter＝改行。日本語変換中の Enter・Esc は IME に任せる。

// PURE-BEGIN 純粋な部分（テストはここだけを切り出して確かめる）
enum ChatInputLogic {
    static let limit = 400
    static let minHeight: CGFloat = 24
    static let maxHeight: CGFloat = 190
    static let margin: CGFloat = 16          // 上下 8pt ずつ

    /// 送信用の文字列。改行・タブは空白 1 つにつなぐ（Lines.clean は制御文字を消すので、先に置き換える）
    static func prepare(_ raw: String) -> String {
        let flat = raw.replacingOccurrences(of: "\t", with: " ")
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return Lines.clean(flat, limit: limit)
    }
    /// 入力の上限。超えた分は入力した時点で切る（送信時に黙って落とさない）
    static func clamp(_ s: String) -> String { s.count > limit ? String(s.prefix(limit)) : s }
    /// 置き換え後に上限を超えないよう、入れてよい文字数（0 以下なら入れられない）
    static func room(current: Int, replacing: Int) -> Int { limit - (current - replacing) }
    static func contentHeight(_ used: CGFloat) -> CGFloat { min(max(used, minHeight), maxHeight) }
    static func panelHeight(_ used: CGFloat) -> CGFloat { contentHeight(used) + margin }
    /// 窓の下端を保ったまま高さ h にしたときの y。可視領域が分からなければそのまま
    static func clampY(_ y: CGFloat, height h: CGFloat, visible: NSRect?) -> CGFloat {
        guard let v = visible else { return y }
        return max(v.minY + 4, min(y, v.maxY - h - 4))
    }

    enum Key: Equatable { case submit, newline, ignore }
    /// Return キーの扱い。変換中は何もしない
    static func decide(shift: Bool, option: Bool, composing: Bool) -> Key {
        composing ? .ignore : (shift || option ? .newline : .submit)
    }
}
// PURE-END

/// クリックを素通しにする案内文
private final class PassLabel: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class ChatInputView: NSVisualEffectView, NSTextViewDelegate {
    let text = NSTextView(frame: .zero)
    private let scroll = NSScrollView(frame: .zero)
    private let hint = PassLabel(labelWithString: "")
    var onSubmit: ((String) -> Void)?
    var onCancel: (() -> Void)?
    var onResize: ((CGFloat) -> Void)?
    var placeholder = "" { didSet { hint.stringValue = placeholder } }
    private(set) var desiredHeight: CGFloat = ChatInputLogic.panelHeight(ChatInputLogic.minHeight)
    private var inserting = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        material = .popover; state = .active; wantsLayer = true
        layer?.cornerRadius = 12; layer?.masksToBounds = true

        scroll.drawsBackground = false; scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.hasHorizontalScroller = false
        scroll.scrollerStyle = .overlay      // 常設スクロールバーで文字の幅が変わらないように
        scroll.autoresizingMask = [.width, .height]
        text.minSize = NSSize(width: 0, height: 0)
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        text.isVerticallyResizable = true; text.isHorizontallyResizable = false
        text.autoresizingMask = [.width]
        text.textContainer?.widthTracksTextView = true
        text.textContainerInset = NSSize(width: 0, height: 3)
        text.drawsBackground = false
        text.isRichText = false; text.allowsUndo = true
        text.isAutomaticQuoteSubstitutionEnabled = false; text.isAutomaticDashSubstitutionEnabled = false
        text.isAutomaticTextReplacementEnabled = false; text.isAutomaticSpellingCorrectionEnabled = false
        text.font = .systemFont(ofSize: 13)
        text.delegate = self
        scroll.documentView = text
        addSubview(scroll)

        hint.font = .systemFont(ofSize: 13); hint.textColor = .placeholderTextColor
        hint.lineBreakMode = .byTruncatingTail
        addSubview(hint)
        needsLayout = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        scroll.frame = NSRect(x: 10, y: 8, width: bounds.width - 20, height: max(0, bounds.height - ChatInputLogic.margin))
        text.frame.size.width = scroll.contentSize.width
        let h = hint.intrinsicContentSize.height
        hint.frame = NSRect(x: 10 + 5, y: bounds.height - 8 - 3 - h, width: max(0, bounds.width - 20 - 10), height: h)
    }

    /// 内容に合う高さ（上限つき）。変わったら onResize で窓へ知らせる
    func relayout() {
        guard let lm = text.layoutManager, let tc = text.textContainer else { return }
        text.frame.size.width = scroll.contentSize.width
        lm.ensureLayout(for: tc)
        let used = lm.usedRect(for: tc).height + text.textContainerInset.height * 2
        let h = ChatInputLogic.panelHeight(used)
        hint.isHidden = !text.string.isEmpty
        if abs(h - desiredHeight) > 0.5 { desiredHeight = h; onResize?(h) }
        needsLayout = true
        text.scrollRangeToVisible(text.selectedRange())
    }

    /// 入力の時点で上限を守る。文字列を丸ごと入れ替えると Undo 履歴が壊れて落ちるので、
    /// 入る分だけを通常の挿入として入れ直す。変換中（marked text）は触らない
    func textView(_ tv: NSTextView, shouldChangeTextIn range: NSRange, replacementString s: String?) -> Bool {
        guard !inserting, let s, !tv.hasMarkedText(), NSMaxRange(range) <= (tv.string as NSString).length else { return true }
        let room = ChatInputLogic.room(current: tv.string.count, replacing: (tv.string as NSString).substring(with: range).count)
        if s.count <= room { return true }
        NSSound.beep()
        guard room > 0 else { return false }
        inserting = true; defer { inserting = false }
        tv.insertText(String(s.prefix(room)), replacementRange: range)
        return false
    }

    func textDidChange(_ notification: Notification) {
        // 変換の確定などで上限を超えた場合の最後の砦。Undo 履歴は捨てて安全に切る
        if !text.hasMarkedText(), text.string.count > ChatInputLogic.limit {
            text.undoManager?.removeAllActions()
            text.string = ChatInputLogic.clamp(text.string)
            text.setSelectedRange(NSRange(location: (text.string as NSString).length, length: 0))
            NSSound.beep()
        }
        relayout()
    }

    /// テストしやすいよう、修飾キーと変換中かどうかを引数で受ける
    @discardableResult
    func handle(_ sel: Selector, shift: Bool, option: Bool, composing: Bool) -> Bool {
        if sel == #selector(NSResponder.cancelOperation(_:)) {
            if composing { return false }                    // 変換の取り消しは IME に任せる
            onCancel?(); return true
        }
        guard sel == #selector(NSResponder.insertNewline(_:)) else { return false }
        switch ChatInputLogic.decide(shift: shift, option: option, composing: composing) {
        case .ignore: return false                           // 変換の確定は IME に任せる
        case .newline: text.insertNewlineIgnoringFieldEditor(nil); return true
        case .submit: onSubmit?(ChatInputLogic.prepare(text.string)); return true
        }
    }

    func textView(_ textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        let m = NSApp.currentEvent?.modifierFlags ?? []
        return handle(sel, shift: m.contains(.shift), option: m.contains(.option), composing: textView.hasMarkedText())
    }
}
