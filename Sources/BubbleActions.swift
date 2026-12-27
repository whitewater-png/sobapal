// 案 15 吹き出しにボタン：メモ・予定の知らせの吹き出しの下に、押せる小さな窓（別の NSPanel）を出す。
// 吹き出し自体は今まで通りクリックを下へ通す。ボタンの窓はフォーカスを奪わない
import AppKit

// PURE-BEGIN 純粋な部分（どの知らせにどのボタン・押したときの処理）
enum BubbleNotice: Equatable {
    case memo(id: String)
    case calendar(title: String)
    case aiReply(text: String)
    case aiTransform(text: String)
    case aiTransformRecent(text: String, original: String, source: String)
    case ocrMeltypeResult(text: String)
    case meltypeRecommit
    case meltypeMisspelling
    case meltypeSuggestion(reading: String, word: String)
}
enum BubbleButton: Equatable {
    case snooze5, done, again5
    case replaceSelection, copyText, saveKeep
    case extractMeltypeTerms
    case undoRecommit, acceptMisspelling
    case acceptSuggestion, rejectSuggestion, openSuggestions
}

enum BubbleActionLogic {
    /// 「5 分後」＝メモのメニューの「5 分後に再通知」と同じ秒数（MemoLogic.presets の先頭）
    static let snoozeSeconds: TimeInterval = 300

    enum Effect: Equatable {
        case postponeMemo(id: String, seconds: TimeInterval)
        case completeMemo(id: String)
        case newMemo(text: String, after: TimeInterval)
        case replaceSelection(text: String)
        case replaceRecentSelection(text: String, original: String, source: String)
        case copyToClipboard(text: String)
        case saveToKeep(text: String)
        case extractMeltypeOCRTerms(text: String)
        case undoMeltypeRecommit
        case acceptMeltypeMisspelling
        case acceptMeltypeSuggestion(reading: String, word: String)
        case rejectMeltypeSuggestion(reading: String, word: String)
        case openMeltypeSuggestions
    }

    static func buttons(for n: BubbleNotice) -> [BubbleButton] {
        switch n {
        case .memo: return [.snooze5, .done]
        case .calendar: return [.again5]
        case .aiReply: return [.copyText, .saveKeep]
        case .aiTransform, .aiTransformRecent: return [.replaceSelection, .copyText, .saveKeep]
        case .ocrMeltypeResult: return [.copyText, .saveKeep, .extractMeltypeTerms]
        case .meltypeRecommit: return [.undoRecommit]
        case .meltypeMisspelling: return [.acceptMisspelling]
        case .meltypeSuggestion: return [.acceptSuggestion, .rejectSuggestion, .openSuggestions]
        }
    }

    static func title(_ b: BubbleButton) -> String {
        switch b {
        case .snooze5: return "5 分後"
        case .done: return "済んだ"
        case .again5: return "5 分後にもう一度"
        case .replaceSelection: return "差し替え"
        case .copyText: return "コピー"
        case .saveKeep: return "キープ"
        case .extractMeltypeTerms: return "用語集へ"
        case .undoRecommit: return "元に戻す"
        case .acceptMisspelling: return "直す"
        case .acceptSuggestion: return "登録"
        case .rejectSuggestion: return "見送る"
        case .openSuggestions: return "全部見る"
        }
    }

    /// 押したときの処理。知らせと合わないボタンは nil（何もしない）
    static func effect(button: BubbleButton, notice: BubbleNotice) -> Effect? {
        switch (button, notice) {
        case (.snooze5, .memo(let id)): return .postponeMemo(id: id, seconds: snoozeSeconds)
        case (.done, .memo(let id)): return .completeMemo(id: id)
        case (.again5, .calendar(let t)): return .newMemo(text: followUpText(title: t), after: snoozeSeconds)
        case (.copyText, .aiReply(let text)): return .copyToClipboard(text: text)
        case (.saveKeep, .aiReply(let text)): return .saveToKeep(text: text)
        case (.replaceSelection, .aiTransform(let text)): return .replaceSelection(text: text)
        case (.copyText, .aiTransform(let text)): return .copyToClipboard(text: text)
        case (.saveKeep, .aiTransform(let text)): return .saveToKeep(text: text)
        case (.replaceSelection, .aiTransformRecent(let text, let orig, let src)): return .replaceRecentSelection(text: text, original: orig, source: src)
        case (.copyText, .aiTransformRecent(let text, _, _)): return .copyToClipboard(text: text)
        case (.saveKeep, .aiTransformRecent(let text, _, _)): return .saveToKeep(text: text)
        case (.copyText, .ocrMeltypeResult(let text)): return .copyToClipboard(text: text)
        case (.saveKeep, .ocrMeltypeResult(let text)): return .saveToKeep(text: text)
        case (.extractMeltypeTerms, .ocrMeltypeResult(let text)): return .extractMeltypeOCRTerms(text: text)
        case (.undoRecommit, .meltypeRecommit): return .undoMeltypeRecommit
        case (.acceptMisspelling, .meltypeMisspelling): return .acceptMeltypeMisspelling
        case (.acceptSuggestion, .meltypeSuggestion(let r, let w)): return .acceptMeltypeSuggestion(reading: r, word: w)
        case (.rejectSuggestion, .meltypeSuggestion(let r, let w)): return .rejectMeltypeSuggestion(reading: r, word: w)
        case (.openSuggestions, .meltypeSuggestion): return .openMeltypeSuggestions
        default: return nil
        }
    }

    /// ボタンは、いま実際に吹き出しが出ているときだけ。隠れている・邪魔しないモードで預かったとき（あとでまとめて出すとき）は文だけ
    static func canShow(concealed: Bool, quiet: Bool, bubbleShowing: Bool) -> Bool { !concealed && !quiet && bubbleShowing }

    /// 吹き出しの状態がこの知らせと噛み合っているか（メモ・予定はロック中の吹き出し、AI返答・変換結果・Meltype連携は非ロックの吹き出し）
    static func bubbleMatches(notice: BubbleNotice, visible: Bool, locked: Bool) -> Bool {
        guard visible else { return false }
        switch notice {
        case .memo, .calendar: return locked
        case .aiReply, .aiTransform, .aiTransformRecent, .ocrMeltypeResult, .meltypeRecommit, .meltypeMisspelling, .meltypeSuggestion: return !locked
        }
    }

    /// 別のボタンが既に出ているときに差し替えてよいか（メモ・予定のボタンは残す。AI返答・変換結果・Meltype連携のボタンは新しい返答や知らせで差し替える）
    static func canReplace(current: BubbleNotice, with next: BubbleNotice) -> Bool {
        if current == next { return true }
        switch current {
        case .aiReply, .aiTransform, .aiTransformRecent, .ocrMeltypeResult, .meltypeRecommit, .meltypeMisspelling, .meltypeSuggestion: return true
        default: return false
        }
    }

    static func followUpText(title: String) -> String {
        let t = Lines.clean(title, limit: 40)
        return t.isEmpty ? "予定" : Lines.clean("予定「\(t)」", limit: MemoLogic.textLimit)
    }

    /// 予定の「5 分後にもう一度」で作る新しいメモ
    static func followUp(title: String, now: Date, id: String) -> Memo {
        Memo(id: id, text: followUpText(title: title), due: now.addingTimeInterval(snoozeSeconds))
    }

    /// 知らせ待ち（まだ知らせていない）のメモが上限に達していたら作らない
    static func canCreateFollowUp(pendingCount: Int) -> Bool { MemoLogic.canAdd(count: pendingCount) }
}
// PURE-END

/// ボタンの窓の中身（吹き出しと同じ色の角丸）
private final class ButtonsChrome: NSView {
    override func draw(_ dirty: NSRect) {
        let r = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10)
        NSColor.textBackgroundColor.withAlphaComponent(0.97).setFill(); r.fill()
        NSColor.separatorColor.setStroke(); r.lineWidth = 1; r.stroke()
    }
}

/// 窓を前に出さずに最初の 1 回目のクリックから効くボタン
private final class FirstClickButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class ButtonsPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = true
        hidesOnDeactivate = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    }
    override var canBecomeKey: Bool { false }          // フォーカスを奪わない
    override var canBecomeMain: Bool { false }
}

final class BubbleActions: NSObject {
    weak var app: App?
    let panel = ButtonsPanel()
    private(set) var notice: BubbleNotice?
    private var current: [BubbleButton] = []
    private var hooked = false

    init(app: App) { self.app = app; super.init() }

    var visible: Bool { panel.isVisible }
    /// 確認用：いま出ているボタンの文字
    var shownTitles: [String] { current.map { BubbleActionLogic.title($0) } }

    /// 知らせを出した直後に呼ぶ。実際に吹き出しが出ているときだけ、ボタンを出す
    @discardableResult
    func offer(_ n: BubbleNotice) -> Bool {
        guard let app else { return false }
        hookBubble()
        // 別の知らせのボタンが出ているあいだは差し替えない（吹き出しの文は前の知らせも言っているので、前のボタンを残す。AI返答のボタンだけは新しい返答や知らせで差し替える）
        if panel.isVisible, let cur = notice, !BubbleActionLogic.canReplace(current: cur, with: n) { return false }
        let bubbleShowing = BubbleActionLogic.bubbleMatches(notice: n, visible: app.bubble.isVisible, locked: app.bubble.locked)
        guard BubbleActionLogic.canShow(concealed: app.mo.concealed, quiet: app.quiet.holding,
                                        bubbleShowing: bubbleShowing) else { hideButtons(); return false }
        notice = n
        current = BubbleActionLogic.buttons(for: n)
        build()
        panel.orderFrontRegardless()        // reposition は出ている窓にだけ働くので、先に出す
        reposition()
        return true
    }

    private func hookBubble() {
        guard !hooked, let app else { return }
        hooked = true
        app.bubble.onHide = { [weak self] in self?.hideButtons() }                  // 吹き出しが消えるとボタンも消える
        app.bubble.onFollow = { [weak self] in self?.reposition() }                 // 吹き出しについていく
    }

    func hideButtons() {
        notice = nil; current = []
        if panel.isVisible { panel.orderOut(nil) }
    }

    private func build() {
        let stack = NSStackView()
        stack.orientation = .horizontal; stack.spacing = 6
        for (i, b) in current.enumerated() {
            let btn = FirstClickButton(title: BubbleActionLogic.title(b), target: self, action: #selector(clicked(_:)))
            btn.bezelStyle = .rounded; btn.controlSize = .small; btn.font = .systemFont(ofSize: 11)
            btn.tag = i
            stack.addArrangedSubview(btn)
        }
        let fit = stack.fittingSize
        let pad: CGFloat = 3        // 窓の余白は小さく（キャラの頭に重なる分、なでる・つかむ操作を邪魔しにくくする）
        let size = CGSize(width: fit.width + pad * 2, height: fit.height + pad * 2)
        let chrome = ButtonsChrome(frame: NSRect(origin: .zero, size: size))
        stack.frame = NSRect(x: pad, y: pad, width: fit.width, height: fit.height)
        chrome.addSubview(stack)
        panel.contentView = chrome
        panel.setContentSize(size)
    }

    /// 吹き出しの下（しっぽの先の少し下）に、画面の中へ収めて置く
    func reposition() {
        guard let app, panel.isVisible else { return }
        guard app.bubble.isVisible else { hideButtons(); return }
        let bf = app.bubble.frame, size = panel.frame.size
        let vis = (NSScreen.screens.first { $0.frame.intersects(bf) } ?? NSScreen.screens.first)?.visibleFrame ?? .zero
        let x = min(max(bf.midX - size.width / 2, vis.minX + 4), max(vis.minX + 4, vis.maxX - size.width - 4))
        let y = max(vis.minY, bf.minY - size.height - 2)
        if panel.frame.origin != CGPoint(x: x, y: y) { panel.setFrameOrigin(CGPoint(x: x, y: y)) }
    }

    @objc private func clicked(_ sender: NSButton) {
        guard current.indices.contains(sender.tag) else { return }
        press(current[sender.tag])
    }

    /// ボタンを押したときの処理（確認用にも呼べる）。既存のメニューの再通知・完了と同じ処理を通す
    @discardableResult
    func press(_ b: BubbleButton) -> Bool {
        guard let app, let n = notice, let effect = BubbleActionLogic.effect(button: b, notice: n) else { return false }
        hideButtons()
        app.bubble.hide()
        var reply: String
        switch effect {
        case .postponeMemo(let id, let sec):
            reply = app.memos.postpone(id: id, seconds: sec) ? app.line("bubble_snooze_ok", "5 分後にまた知らせます。") : "そのメモは、もうありません。"
        case .completeMemo(let id):
            reply = app.memos.complete(id: id) ? app.line("bubble_done_ok", "おつかれさまです。") : "そのメモは、もうありません。"
        case .newMemo(let text, let after):
            reply = app.memos.addFollowUp(text: text, after: after) ? app.line("bubble_again_ok", "5 分後に、もう一度知らせます。") : "メモがいっぱいなので、作れませんでした。"
        case .replaceSelection(let text):
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(text, forType: .string)
            let selfFront = NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid()
            if ClockKeys.trusted, !selfFront, let chord = ClockKey.parse("cmd+v") {
                app.meltypeBridge.prepareForPaste {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                        guard NSWorkspace.shared.frontmostApplication?.processIdentifier != getpid() else { return }
                        _ = ClockKeys.post(chord)
                    }
                }
                reply = app.line("bubble_replace_ok", "差し替えました。")
            } else {
                reply = app.line("bubble_replace_copy_only", "コピーしました（⌘V で差し替えられます）。")
            }
        case .replaceRecentSelection(let text, let original, let source):
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(text, forType: .string)
            app.meltypeBridge.replaceRecentText(original: original, replacement: text, source: source) { [weak app] ok in
                guard let app, !app.quiet.holding, !app.mo.concealed else { return }
                let msg = ok
                    ? app.line("bubble_replace_ok", "差し替えました。")
                    : "カーソル位置が変わったためコピーしました（⌘V で貼り付けられます）。"
                app.bubble.say(msg, near: app.petFrame, hold: 3.5)
            }
            return true
        case .copyToClipboard(let text):
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(text, forType: .string)
            reply = app.line("bubble_copy_ok", "コピーしました。")
        case .saveToKeep(let text):
            switch app.keeps.addDropped(text) {
            case .keep:
                reply = app.line("keep_ok", "キープしました。")
            case .full:
                reply = app.line("keep_drop_full", KeepLogic.fullMessage)
            case .tooLong:
                reply = app.line("keep_drop_long", "長すぎるので、キープできませんでした（\(KeepLogic.textLimit) 字まで）。")
            case .empty:
                reply = app.line("keep_drop_empty", "文字が入っていなかったので、キープしませんでした。")
            }
        case .extractMeltypeOCRTerms(let text):
            app.meltypeBridge.extractAndImportOCRTerms(from: text)
            return true
        case .undoMeltypeRecommit:
            app.meltypeBridge.performUndoRecommit()
            return true
        case .acceptMeltypeMisspelling:
            app.meltypeBridge.performAcceptMisspelling()
            return true
        case .acceptMeltypeSuggestion(let reading, let word):
            app.meltypeBridge.performSuggestionDecision(accept: true, reading: reading, word: word)
            return true
        case .rejectMeltypeSuggestion(let reading, let word):
            app.meltypeBridge.performSuggestionDecision(accept: false, reading: reading, word: word)
            return true
        case .openMeltypeSuggestions:
            app.meltypeBridge.performOpenSuggestions()
            return true
        }
        if !app.quiet.holding && !app.mo.concealed { app.bubble.say(reply, near: app.petFrame, hold: 3) }
        return true
    }
}
