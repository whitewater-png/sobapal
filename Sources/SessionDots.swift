// Sec E: 複数エージェント / 書き出しの頭上マルチドット＆ワンクリック復帰
// キャラの頭上に小さな半透明カプセルを浮かべ、進行中・確認待ち・完了・失敗を色ドットで一覧表示する。
// クリックするとセッション一覧メニューが開き、該当アプリへの復帰や完了済み項目の確認・消去ができる。
import AppKit

// PURE-BEGIN 純粋な部分（テストはここだけを切り出して確かめる）
enum SessionDotsLogic {
    enum State: String, Equatable {
        case work, waiting, done, failed

        /// 表示の優先度（大きいほど左／上に並ぶ）
        var priority: Int {
            switch self {
            case .waiting: return 3
            case .failed: return 2
            case .work: return 1
            case .done: return 0
            }
        }

        /// メニュー項目の先頭に添える状態マーク
        var mark: String {
            switch self {
            case .work: return "🔵"
            case .waiting: return "🟠"
            case .done: return "🟢"
            case .failed: return "🔴"
            }
        }

        var isFinished: Bool {
            self == .done || self == .failed
        }
    }

    struct Entry: Equatable {
        var id: String
        var label: String
        var state: State
        var appBundleID: String?
        var updatedAt: Date
    }

    static let maxDots = 6
    static let doneRetention: TimeInterval = 300       // 完了・失敗ドットは 5 分後に自動消去

    // カプセルの描画寸法
    static let dotSize: CGFloat = 8
    static let dotSpacing: CGFloat = 6
    static let padX: CGFloat = 8
    static let padY: CGFloat = 5
    static let edgeMargin: CGFloat = 4

    /// 合図の種別文字列（work/waiting/done/failed/idle）を解釈する。
    /// 未知の種別（say など）は nil を返し、idle は .some(nil)（削除指示）を返す。
    static func parseKind(_ kind: String) -> State?? {
        if kind == "idle" { return .some(nil) }
        if let s = State(rawValue: kind) { return .some(s) }
        return nil
    }

    /// エントリの追加・更新・削除。
    /// state == nil なら該当 id を削除。それ以外は更新または追加し、優先度順（waiting > failed > work > done、同じ優先度なら新しい順）に並べて最大 maxDots 件を返す。
    static func upsert(
        _ entries: [Entry],
        id: String,
        state: State?,
        label: String?,
        appBundleID: String?,
        now: Date
    ) -> [Entry] {
        var list = entries
        let existingIndex = list.firstIndex { $0.id == id }
        let existing = existingIndex.map { list[$0] }

        guard let state else {
            if let idx = existingIndex { list.remove(at: idx) }
            return list
        }

        let resolvedLabel: String
        if let label, !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            resolvedLabel = label
        } else if let existing {
            resolvedLabel = existing.label
        } else {
            resolvedLabel = labelForSession(id, text: "")
        }

        let resolvedBundle: String?
        if let appBundleID, !appBundleID.isEmpty {
            resolvedBundle = appBundleID
        } else {
            resolvedBundle = existing?.appBundleID
        }

        let updated = Entry(
            id: id,
            label: resolvedLabel,
            state: state,
            appBundleID: resolvedBundle,
            updatedAt: now
        )

        if let idx = existingIndex {
            list[idx] = updated
        } else {
            list.append(updated)
        }

        list.sort { a, b in
            if a.state.priority != b.state.priority {
                return a.state.priority > b.state.priority
            }
            if a.updatedAt != b.updatedAt {
                return a.updatedAt > b.updatedAt
            }
            return a.id < b.id
        }

        if list.count > maxDots {
            return Array(list.prefix(maxDots))
        }
        return list
    }

    /// 完了・失敗（done / failed）で doneRetention（5 分）経過したものを削除する
    static func prune(_ entries: [Entry], now: Date) -> [Entry] {
        entries.filter { entry in
            guard entry.state.isFinished else { return true }
            return now.timeIntervalSince(entry.updatedAt) < doneRetention
        }
    }

    /// 完了済み（done / failed）をすべて取り除く
    static func clearFinished(_ entries: [Entry]) -> [Entry] {
        entries.filter { !$0.state.isFinished }
    }

    /// セッション ID と補足テキストからわかりやすい表示名を作る
    static func labelForSession(_ id: String, text: String) -> String {
        let base: String
        if id.hasPrefix("cc-") {
            base = "Claude Code"
        } else if id.hasPrefix("hermes-") || id.hasPrefix("hermes:") {
            base = "Hermes"
        } else if id.hasPrefix("drop-") || id.hasPrefix("drop:") || id.hasPrefix("file-") {
            base = "ファイル見張り"
        } else if id.hasPrefix("auto-") || id.hasPrefix("auto:") {
            base = "自動見張り"
        } else if id.hasPrefix("run-") {
            base = "コマンド"
        } else if id.hasPrefix("pid-") {
            base = "プロセス見張り"
        } else if id.hasPrefix("meltype-") {
            base = "Meltype"
        } else {
            let trimmed = cleanShort(id, limit: 20)
            if trimmed.isEmpty || trimmed == "?" || trimmed == "cli" {
                base = "作業"
            } else {
                base = trimmed
            }
        }

        let note = cleanShort(text, limit: 24)
        if note.isEmpty { return base }
        return "\(base)：\(note)"
    }

    /// 制御文字を除いて指定文字数で短く丸める
    private static func cleanShort(_ raw: String, limit: Int) -> String {
        let filtered = raw.filter { ch in
            !ch.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
        }.trimmingCharacters(in: .whitespacesAndNewlines)
        guard filtered.count > limit else { return filtered }
        return String(filtered.prefix(max(1, limit - 1))) + "…"
    }

    /// ドット数に応じたカプセルの大きさ（0 件なら .zero）
    static func panelSize(count: Int) -> CGSize {
        guard count > 0 else { return .zero }
        let n = min(count, maxDots)
        let width = padX * 2 + CGFloat(n) * dotSize + CGFloat(max(0, n - 1)) * dotSpacing
        let height = padY * 2 + dotSize
        return CGSize(width: width, height: height)
    }

    /// キャラの頭上にカプセルを置く原点。headTopY（未指定時は petFrame.minY + petFrame.height * 0.82）のすぐ上に収める
    static func panelOrigin(
        petFrame: CGRect,
        panelSize: CGSize,
        visibleFrame: CGRect,
        headTopY: CGFloat? = nil
    ) -> CGPoint {
        let anchorY = headTopY ?? (petFrame.minY + petFrame.height * 0.82)
        let rawX = petFrame.midX - panelSize.width / 2
        let rawY = anchorY + 4
        guard visibleFrame.width > 0, visibleFrame.height > 0 else {
            return CGPoint(x: rawX, y: rawY)
        }
        let minX = visibleFrame.minX + edgeMargin
        let maxX = max(minX, visibleFrame.maxX - panelSize.width - edgeMargin)
        let minY = visibleFrame.minY + edgeMargin
        let maxY = max(minY, visibleFrame.maxY - panelSize.height - edgeMargin)
        return CGPoint(
            x: min(max(rawX, minX), maxX),
            y: min(max(rawY, minY), maxY)
        )
    }

    /// パネルを表示してよいか
    static func canShow(count: Int, concealed: Bool, quiet: Bool) -> Bool {
        count > 0 && !concealed && !quiet
    }

    /// メニューに表示する経過時間
    static func elapsedText(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        if s < 10 { return "たった今" }
        if s < 60 { return "\(s)秒前" }
        let m = s / 60
        if m < 60 { return "\(m)分前" }
        return "\(m / 60)時間前"
    }

    /// メニュー 1 行分のタイトル
    static func menuTitle(for entry: Entry, now: Date) -> String {
        let elapsed = elapsedText(now.timeIntervalSince(entry.updatedAt))
        return "\(entry.state.mark) \(entry.label)（\(elapsed)）"
    }
}
// PURE-END

// MARK: - 頭上ドットカプセルのビューとパネル

private final class SessionDotsView: NSView {
    var entries: [SessionDotsLogic.Entry] = [] {
        didSet { needsDisplay = true }
    }
    var onClick: ((NSEvent) -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        onClick?(event)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !entries.isEmpty else { return }
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let radius = rect.height / 2
        let capsule = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

        NSColor.windowBackgroundColor.withAlphaComponent(0.84).setFill()
        capsule.fill()
        NSColor.separatorColor.withAlphaComponent(0.65).setStroke()
        capsule.lineWidth = 1
        capsule.stroke()

        let d = SessionDotsLogic.dotSize
        let gap = SessionDotsLogic.dotSpacing
        let totalW = CGFloat(entries.count) * d + CGFloat(max(0, entries.count - 1)) * gap
        var x = (bounds.width - totalW) / 2
        let y = (bounds.height - d) / 2

        for entry in entries {
            let dotRect = NSRect(x: x, y: y, width: d, height: d)
            let dot = NSBezierPath(ovalIn: dotRect)
            color(for: entry.state).setFill()
            dot.fill()
            x += d + gap
        }
    }

    private func color(for state: SessionDotsLogic.State) -> NSColor {
        switch state {
        case .work: return .systemBlue
        case .waiting: return .systemOrange
        case .done: return .systemGreen
        case .failed: return .systemRed
        }
    }
}

final class SessionDotsPanel: NSPanel {
    fileprivate let dotsView = SessionDotsView(frame: .zero)

    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        contentView = dotsView
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

// MARK: - セッション管理と UI 制御

final class SessionDotsBox: NSObject {
    weak var app: App?
    let panel = SessionDotsPanel()
    private(set) var entries: [SessionDotsLogic.Entry] = []
    private var lastPetFrame: CGRect = .zero
    private var pruneTimer: Timer?

    var visible: Bool { panel.isVisible }

    init(app: App) {
        self.app = app
        super.init()
        panel.dotsView.onClick = { [weak self] _ in
            self?.showMenu()
        }
        pruneTimer = app.every(30) { [weak self] in
            self?.pruneAndRefresh()
        }
    }

    deinit {
        pruneTimer?.invalidate()
    }

    /// Signals から呼ばれる入口。work / waiting / done / failed / idle を受け取り、頭上ドットを更新する
    func record(session: String, kind: String, text: String = "", appBundleID: String? = nil) {
        guard let parsed = SessionDotsLogic.parseKind(kind) else { return }
        let now = Date()
        entries = SessionDotsLogic.prune(entries, now: now)

        let label: String?
        if let _ = parsed {
            let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
            let exists = entries.contains { $0.id == session }
            if !trimmedText.isEmpty || !exists {
                label = SessionDotsLogic.labelForSession(session, text: trimmedText)
            } else {
                label = nil
            }
        } else {
            label = nil
        }

        entries = SessionDotsLogic.upsert(
            entries,
            id: session,
            state: parsed,
            label: label,
            appBundleID: appBundleID,
            now: now
        )
        refreshVisibility()
    }

    /// 完了・失敗ドットをすべて消去する
    func clearFinished() {
        entries = SessionDotsLogic.clearFinished(entries)
        refreshVisibility()
    }

    /// キャラの移動に追従して頭上カプセルの位置を更新する
    func follow(_ petFrame: CGRect) {
        lastPetFrame = petFrame
        guard panel.isVisible else { return }
        reposition(using: petFrame)
    }

    /// concealed / quiet や件数に応じて表示・非表示と描画内容を更新する
    func refreshVisibility() {
        let now = Date()
        entries = SessionDotsLogic.prune(entries, now: now)
        let concealed = app?.mo.concealed ?? false
        let quiet = app?.quiet.holding ?? false

        guard SessionDotsLogic.canShow(count: entries.count, concealed: concealed, quiet: quiet) else {
            if panel.isVisible { panel.orderOut(nil) }
            return
        }

        let size = SessionDotsLogic.panelSize(count: entries.count)
        panel.dotsView.entries = entries
        panel.dotsView.frame = NSRect(origin: .zero, size: size)
        panel.setContentSize(size)

        let petFrame = app?.petFrame ?? lastPetFrame
        lastPetFrame = petFrame
        reposition(using: petFrame)
        panel.orderFrontRegardless()
    }

    private func pruneAndRefresh() {
        let before = entries
        entries = SessionDotsLogic.prune(entries, now: Date())
        if entries != before {
            refreshVisibility()
        }
    }

    private func reposition(using petFrame: CGRect) {
        let vis = (NSScreen.screens.first { $0.frame.intersects(petFrame) } ?? NSScreen.screens.first)?.visibleFrame ?? .zero
        let origin = SessionDotsLogic.panelOrigin(petFrame: petFrame, panelSize: panel.frame.size, visibleFrame: vis, headTopY: app?.petHeadTopY)
        if panel.frame.origin != origin {
            panel.setFrameOrigin(origin)
        }
    }

    private func showMenu() {
        let now = Date()
        entries = SessionDotsLogic.prune(entries, now: now)
        guard !entries.isEmpty else {
            refreshVisibility()
            return
        }

        let menu = NSMenu(title: "セッション")
        menu.autoenablesItems = false

        for entry in entries {
            let item = NSMenuItem(
                title: SessionDotsLogic.menuTitle(for: entry, now: now),
                action: #selector(selectSessionItem(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = entry.id
            item.isEnabled = true
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let clearItem = NSMenuItem(
            title: "完了済みをクリア",
            action: #selector(clearFinishedAction(_:)),
            keyEquivalent: ""
        )
        clearItem.target = self
        clearItem.isEnabled = entries.contains { $0.state.isFinished }
        menu.addItem(clearItem)

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: panel.dotsView)
    }

    @objc private func selectSessionItem(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let entry = entries.first(where: { $0.id == id }) else { return }

        if app?.meltypeBridge.handleSessionDotClick(sessionID: id) == true {
            if entry.state.isFinished {
                entries.removeAll { $0.id == id }
                refreshVisibility()
            }
            return
        }

        if let bid = entry.appBundleID, !bid.isEmpty,
           let target = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bid }) {
            target.activate(options: [.activateIgnoringOtherApps])
        }

        if entry.state.isFinished {
            entries.removeAll { $0.id == id }
            refreshVisibility()
        }
    }

    @objc private func clearFinishedAction(_ sender: Any?) {
        clearFinished()
    }
}
