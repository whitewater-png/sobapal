// キャラのポケット：一時的にファイルを預かり、フローティング小窓から他アプリへ直接ドラッグアウトできる
import AppKit

// MARK: - 純粋ロジック
// PURE-BEGIN
enum PocketLogic {
    struct Item: Equatable, Codable {
        let id: String
        let path: String
        let addedAt: Date
    }

    static let maxItems = 10

    /// パス一覧をポケットへ追加する。空パス・重複パスはスキップし、上限超過分は skippedFull に数える
    static func add(
        _ items: [Item],
        paths: [String],
        now: Date,
        idGen: () -> String
    ) -> (items: [Item], added: Int, skippedFull: Int) {
        var result = items
        var seen = Set(items.map(\.path))
        var added = 0
        var skippedFull = 0

        for raw in paths {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }
            if seen.contains(raw) { continue }
            if result.count >= maxItems {
                skippedFull += 1
                continue
            }
            result.append(Item(id: idGen(), path: raw, addedAt: now))
            seen.insert(raw)
            added += 1
        }
        return (items: result, added: added, skippedFull: skippedFull)
    }

    /// 指定 ID の項目を取り除く
    static func remove(_ items: [Item], id: String) -> [Item] {
        items.filter { $0.id != id }
    }

    /// 存在しないパスの項目を取り除く
    static func pruneMissing(_ items: [Item], exists: (String) -> Bool) -> [Item] {
        items.filter { exists($0.path) }
    }

    /// 表示用のファイル名。長すぎる場合は中間を「…」で省略して拡張子を見やすく残す
    static func displayName(path: String, limit: Int = 22) -> String {
        guard limit > 0 else { return "" }
        let rawName = (path as NSString).lastPathComponent
        let base = rawName.isEmpty ? path : rawName
        let cleaned = String(base.filter { ch in
            !ch.unicodeScalars.contains { $0.value != 0x200D && CharacterSet.controlCharacters.contains($0) }
        })
        if cleaned.count <= limit { return cleaned }
        if limit == 1 { return "…" }
        let keep = limit - 1
        if keep <= 4 {
            return String(cleaned.prefix(keep)) + "…"
        }
        let tailCount = min(max(4, keep / 3), keep - 1)
        let headCount = keep - tailCount
        return String(cleaned.prefix(headCount)) + "…" + String(cleaned.suffix(tailCount))
    }

    /// バッジ・ヘッダー用の件数表記
    static func badgeText(count: Int) -> String {
        "ポケット (\(max(0, count)))"
    }

    /// キャラのすぐ横（収まらなければ反対側、さらに収まらなければ上／下）にパネルを配置し、画面内に収める
    static func panelOrigin(petFrame: CGRect, panelSize: CGSize, visibleFrame: CGRect) -> CGPoint {
        let gap: CGFloat = 8
        let margin: CGFloat = 6

        let minX = visibleFrame.minX + margin
        let maxX = max(minX, visibleFrame.maxX - panelSize.width - margin)
        let minY = visibleFrame.minY + margin
        let maxY = max(minY, visibleFrame.maxY - panelSize.height - margin)

        let rightX = petFrame.maxX + gap
        let leftX = petFrame.minX - gap - panelSize.width
        let centerY = petFrame.midY - panelSize.height / 2

        let raw: CGPoint
        if rightX + panelSize.width <= visibleFrame.maxX - margin {
            raw = CGPoint(x: rightX, y: centerY)
        } else if leftX >= visibleFrame.minX + margin {
            raw = CGPoint(x: leftX, y: centerY)
        } else {
            let centerX = petFrame.midX - panelSize.width / 2
            let aboveY = petFrame.maxY + gap
            let belowY = petFrame.minY - gap - panelSize.height
            if aboveY + panelSize.height <= visibleFrame.maxY - margin {
                raw = CGPoint(x: centerX, y: aboveY)
            } else if belowY >= visibleFrame.minY + margin {
                raw = CGPoint(x: centerX, y: belowY)
            } else {
                raw = CGPoint(x: centerX, y: aboveY)
            }
        }

        let clampedX = min(max(raw.x, minX), maxX)
        let clampedY = min(max(raw.y, minY), maxY)
        return CGPoint(x: clampedX.rounded(), y: clampedY.rounded())
    }
}
// PURE-END

// MARK: - フローティングパネル & ドラッグアウト UI

private final class PocketFirstClickButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class PocketPanel: NSPanel {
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
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// 全ファイルを一括でドラッグアウトするためのハンドル
private final class PocketDragAllView: NSView, NSDraggingSource {
    var urlsProvider: (() -> [URL])?
    private let label = NSTextField(labelWithString: "全部ドラッグ")
    private var downPoint: NSPoint?
    private var hovered = false { didSet { if hovered != oldValue { needsDisplay = true } } }
    private var tracking: NSTrackingArea?

    override init(frame: NSRect) {
        super.init(frame: frame)
        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.textColor = .controlAccentColor
        label.alignment = .center
        addSubview(label)
        toolTip = "ドラッグするとポケット内の全ファイルをまとめて他アプリへ渡せます"
    }
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func layout() {
        super.layout()
        let h = label.intrinsicContentSize.height
        label.frame = NSRect(x: 6, y: (bounds.height - h) / 2, width: max(0, bounds.width - 12), height: h)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
        let bg = hovered
            ? NSColor.controlAccentColor.withAlphaComponent(0.18)
            : NSColor.controlAccentColor.withAlphaComponent(0.10)
        bg.setFill()
        path.fill()
        NSColor.controlAccentColor.withAlphaComponent(0.35).setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    override func mouseDown(with event: NSEvent) {
        downPoint = convert(event.locationInWindow, from: nil)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = downPoint else { return }
        let pt = convert(event.locationInWindow, from: nil)
        guard hypot(pt.x - start.x, pt.y - start.y) >= 4 else { return }
        downPoint = nil

        let urls = urlsProvider?() ?? []
        guard !urls.isEmpty else { return }

        let dragItems: [NSDraggingItem] = urls.enumerated().map { idx, url in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            icon.size = NSSize(width: 28, height: 28)
            let offset = CGFloat(min(idx, 4)) * 3
            let frame = NSRect(x: pt.x - 14 + offset, y: pt.y - 14 - offset, width: 28, height: 28)
            item.setDraggingFrame(frame, contents: icon)
            return item
        }
        beginDraggingSession(with: dragItems, event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        downPoint = nil
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .generic] : [.copy]
    }
}

/// 1 ファイル分の行。ドラッグすると任意の他アプリへ直接ドラッグアウトできる
private final class PocketRowView: NSView, NSDraggingSource {
    let item: PocketLogic.Item
    var onRemove: ((String) -> Void)?
    var onMissing: ((String) -> Void)?

    private let iconView = NSImageView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let removeButton = PocketFirstClickButton()
    private var downPoint: NSPoint?
    private var hovered = false { didSet { if hovered != oldValue { needsDisplay = true } } }
    private var tracking: NSTrackingArea?

    init(item: PocketLogic.Item) {
        self.item = item
        super.init(frame: .zero)

        let icon = NSWorkspace.shared.icon(forFile: item.path)
        icon.size = NSSize(width: 18, height: 18)
        iconView.image = icon
        iconView.imageScaling = .scaleProportionallyDown
        addSubview(iconView)

        nameLabel.stringValue = PocketLogic.displayName(path: item.path, limit: 22)
        nameLabel.font = .systemFont(ofSize: 12)
        nameLabel.textColor = .labelColor
        nameLabel.lineBreakMode = .byTruncatingMiddle
        addSubview(nameLabel)

        removeButton.title = "×"
        removeButton.bezelStyle = .inline
        removeButton.isBordered = false
        removeButton.font = .systemFont(ofSize: 13, weight: .medium)
        removeButton.contentTintColor = .secondaryLabelColor
        removeButton.target = self
        removeButton.action = #selector(tapRemove)
        removeButton.toolTip = "ポケットから取り出す"
        addSubview(removeButton)

        toolTip = item.path
    }
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func layout() {
        super.layout()
        let h = bounds.height
        iconView.frame = NSRect(x: 8, y: (h - 18) / 2, width: 18, height: 18)
        let btnW: CGFloat = 20
        removeButton.frame = NSRect(x: bounds.width - btnW - 6, y: (h - 20) / 2, width: btnW, height: 20)
        let labelX = iconView.frame.maxX + 6
        let labelW = max(0, removeButton.frame.minX - labelX - 4)
        let lh = nameLabel.intrinsicContentSize.height
        nameLabel.frame = NSRect(x: labelX, y: (h - lh) / 2, width: labelW, height: lh)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hovered = true }
    override func mouseExited(with event: NSEvent) { hovered = false }

    override func draw(_ dirtyRect: NSRect) {
        if hovered {
            let bg = NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 1), xRadius: 6, yRadius: 6)
            NSColor.labelColor.withAlphaComponent(0.08).setFill()
            bg.fill()
        }
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if removeButton.frame.contains(pt) {
            downPoint = nil
            return
        }
        if event.clickCount == 2 {
            downPoint = nil
            let url = URL(fileURLWithPath: item.path)
            if FileManager.default.fileExists(atPath: item.path) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } else {
                onMissing?(item.id)
            }
            return
        }
        downPoint = pt
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = downPoint else { return }
        let pt = convert(event.locationInWindow, from: nil)
        guard hypot(pt.x - start.x, pt.y - start.y) >= 4 else { return }
        downPoint = nil

        guard FileManager.default.fileExists(atPath: item.path) else {
            onMissing?(item.id)
            return
        }

        let url = URL(fileURLWithPath: item.path)
        let dragItem = NSDraggingItem(pasteboardWriter: url as NSURL)
        let icon = NSWorkspace.shared.icon(forFile: item.path)
        icon.size = NSSize(width: 28, height: 28)
        dragItem.setDraggingFrame(NSRect(x: pt.x - 14, y: pt.y - 14, width: 28, height: 28), contents: icon)
        beginDraggingSession(with: [dragItem], event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        downPoint = nil
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .generic] : [.copy]
    }

    @objc private func tapRemove() {
        onRemove?(item.id)
    }
}

/// パネル本体の背景（吹き出しと統一した角丸フレーム）
private final class PocketChromeView: NSVisualEffectView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        material = .popover
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.separatorColor.cgColor
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.borderColor = NSColor.separatorColor.cgColor
        }
    }
}

// MARK: - ポケット管理

final class PocketBox: NSObject {
    weak var app: App?
    private(set) var items: [PocketLogic.Item] = []

    private let panel = PocketPanel()
    private let chrome = PocketChromeView(frame: .zero)
    private let titleLabel = NSTextField(labelWithString: "")
    private let dragAllView = PocketDragAllView(frame: .zero)
    private let clearButton = PocketFirstClickButton()
    private let closeButton = PocketFirstClickButton()
    private let separator = NSBox()
    private let listContainer = NSView(frame: .zero)
    private let emptyLabel = NSTextField(labelWithString: "ファイルはありません")

    private static let panelWidth: CGFloat = 256
    private static let headerHeight: CGFloat = 34
    private static let rowHeight: CGFloat = 28
    private static let bottomPad: CGFloat = 8

    var isPanelVisible: Bool { panel.isVisible }

    init(app: App) {
        self.app = app
        super.init()
        setupPanel()
    }

    // MARK: 公開 API

    /// ファイルをポケットに預け、吹き出しで知らせて小窓を開く。追加できた件数を返す
    @discardableResult
    func stash(_ urls: [URL]) -> Int {
        prune()
        let paths = urls.filter { $0.isFileURL }.map(\.path)
        guard !paths.isEmpty else { return 0 }

        let res = PocketLogic.add(items, paths: paths, now: Date(), idGen: { UUID().uuidString })
        items = res.items

        if res.added > 0 {
            if res.skippedFull > 0 {
                app?.speak("ポケットに \(res.added) 件預かりました（上限のため \(res.skippedFull) 件スキップ）。")
            } else {
                app?.speak("ポケットに \(res.added) 件預かりました。")
            }
        } else if res.skippedFull > 0 {
            app?.speak("ポケットがいっぱいです（最大 \(PocketLogic.maxItems) 件）。")
        } else {
            app?.speak("すでにポケットに入っています。")
        }

        showPanel()
        return res.added
    }

    func togglePanel() {
        if panel.isVisible {
            hidePanel()
        } else {
            showPanel()
        }
    }

    func showPanel() {
        prune()
        rebuildUI()
        if let app {
            follow(app.petFrame)
        }
        panel.orderFrontRegardless()
    }

    func hidePanel() {
        panel.orderOut(nil)
    }

    func clear() {
        let hadItems = !items.isEmpty
        items.removeAll()
        hidePanel()
        if hadItems {
            app?.speak("ポケットを空にしました。")
        }
    }

    func remove(id: String) {
        items = PocketLogic.remove(items, id: id)
        if items.isEmpty {
            hidePanel()
        } else if panel.isVisible {
            rebuildUI()
            if let app { follow(app.petFrame) }
        }
    }

    func follow(_ petFrame: CGRect) {
        guard panel.isVisible else { return }
        let visible = app?.petScreen?.visibleFrame ?? NSScreen.main?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = PocketLogic.panelOrigin(
            petFrame: petFrame,
            panelSize: panel.frame.size,
            visibleFrame: visible
        )
        panel.setFrameOrigin(origin)
    }

    func fillMenu(_ menu: NSMenu) {
        prune()
        let title = items.isEmpty ? "ポケット（空）" : "ポケット（\(items.count) 件）"
        let root = menu.addItem(withTitle: title, action: nil, keyEquivalent: "")
        let sub = NSMenu()
        sub.autoenablesItems = false
        root.submenu = sub

        addMenuAction(sub, panel.isVisible ? "ポケットを隠す" : "ポケットを表示") { [weak self] in
            self?.togglePanel()
        }

        if items.isEmpty {
            let empty = NSMenuItem(title: "ファイルをキャラにドロップして預ける", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            sub.addItem(empty)
            return
        }

        sub.addItem(.separator())
        for item in items {
            let itemMenu = NSMenu()
            itemMenu.autoenablesItems = false
            let row = sub.addItem(
                withTitle: PocketLogic.displayName(path: item.path, limit: 24),
                action: nil,
                keyEquivalent: ""
            )
            row.submenu = itemMenu
            let path = item.path
            let id = item.id
            addMenuAction(itemMenu, "Finder で表示") { [weak self] in
                if FileManager.default.fileExists(atPath: path) {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                } else {
                    self?.handleMissing(id: id)
                }
            }
            addMenuAction(itemMenu, "取り出す") { [weak self] in
                self?.remove(id: id)
            }
        }

        sub.addItem(.separator())
        addMenuAction(sub, "全部空にする") { [weak self] in
            self?.clear()
        }
    }

    // MARK: 内部

    private func setupPanel() {
        titleLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        titleLabel.textColor = .labelColor
        chrome.addSubview(titleLabel)

        dragAllView.urlsProvider = { [weak self] in
            guard let self else { return [] }
            self.prune()
            return self.items.map { URL(fileURLWithPath: $0.path) }
        }
        chrome.addSubview(dragAllView)

        clearButton.title = "空"
        clearButton.bezelStyle = .inline
        clearButton.isBordered = false
        clearButton.font = .systemFont(ofSize: 11)
        clearButton.contentTintColor = .secondaryLabelColor
        clearButton.target = self
        clearButton.action = #selector(tapClear)
        clearButton.toolTip = "ポケットを空にする"
        chrome.addSubview(clearButton)

        closeButton.title = "×"
        closeButton.bezelStyle = .inline
        closeButton.isBordered = false
        closeButton.font = .systemFont(ofSize: 14, weight: .medium)
        closeButton.contentTintColor = .secondaryLabelColor
        closeButton.target = self
        closeButton.action = #selector(tapClose)
        closeButton.toolTip = "ポケットを閉じる"
        chrome.addSubview(closeButton)

        separator.boxType = .separator
        chrome.addSubview(separator)

        emptyLabel.font = .systemFont(ofSize: 12)
        emptyLabel.textColor = .secondaryLabelColor
        emptyLabel.alignment = .center
        listContainer.addSubview(emptyLabel)
        chrome.addSubview(listContainer)

        panel.contentView = chrome
    }

    private func rebuildUI() {
        let w = Self.panelWidth
        let listH: CGFloat = items.isEmpty ? 36 : CGFloat(items.count) * Self.rowHeight
        let totalH = Self.headerHeight + 1 + listH + Self.bottomPad

        panel.setContentSize(NSSize(width: w, height: totalH))
        chrome.frame = NSRect(x: 0, y: 0, width: w, height: totalH)

        let headerY = totalH - Self.headerHeight
        titleLabel.stringValue = PocketLogic.badgeText(count: items.count)
        let titleH = titleLabel.intrinsicContentSize.height
        titleLabel.frame = NSRect(x: 10, y: headerY + (Self.headerHeight - titleH) / 2, width: 92, height: titleH)

        closeButton.frame = NSRect(x: w - 26, y: headerY + 6, width: 20, height: 22)
        clearButton.frame = NSRect(x: closeButton.frame.minX - 24, y: headerY + 7, width: 22, height: 20)
        clearButton.isHidden = items.isEmpty

        let dragW: CGFloat = 86
        dragAllView.frame = NSRect(x: clearButton.frame.minX - dragW - 6, y: headerY + 7, width: dragW, height: 20)
        dragAllView.isHidden = items.isEmpty

        separator.frame = NSRect(x: 8, y: headerY - 1, width: w - 16, height: 1)

        listContainer.frame = NSRect(x: 0, y: Self.bottomPad, width: w, height: listH)
        for sub in listContainer.subviews where sub !== emptyLabel {
            sub.removeFromSuperview()
        }

        if items.isEmpty {
            emptyLabel.isHidden = false
            let eh = emptyLabel.intrinsicContentSize.height
            emptyLabel.frame = NSRect(x: 10, y: (listH - eh) / 2, width: w - 20, height: eh)
        } else {
            emptyLabel.isHidden = true
            for (idx, item) in items.enumerated() {
                let row = PocketRowView(item: item)
                let y = listH - CGFloat(idx + 1) * Self.rowHeight
                row.frame = NSRect(x: 4, y: y, width: w - 8, height: Self.rowHeight)
                row.onRemove = { [weak self] id in self?.remove(id: id) }
                row.onMissing = { [weak self] id in self?.handleMissing(id: id) }
                listContainer.addSubview(row)
            }
        }
    }

    private func prune() {
        let fm = FileManager.default
        items = PocketLogic.pruneMissing(items) { fm.fileExists(atPath: $0) }
    }

    private func handleMissing(id: String) {
        items = PocketLogic.remove(items, id: id)
        app?.speak("元のファイルが見つかりませんでした。")
        if items.isEmpty {
            hidePanel()
        } else if panel.isVisible {
            rebuildUI()
            if let app { follow(app.petFrame) }
        }
    }

    @objc private func tapClear() { clear() }
    @objc private func tapClose() { hidePanel() }

    private final class MenuAction: NSObject {
        let f: () -> Void
        init(_ f: @escaping () -> Void) { self.f = f }
        @objc func fire() { f() }
    }
    private var menuKeep: [MenuAction] = []

    private func addMenuAction(_ menu: NSMenu, _ title: String, _ f: @escaping () -> Void) {
        let a = MenuAction(f)
        menuKeep.append(a)
        if menuKeep.count > 64 { menuKeep.removeFirst(menuKeep.count - 64) }
        let item = NSMenuItem(title: title, action: #selector(MenuAction.fire), keyEquivalent: "")
        item.target = a
        item.representedObject = a
        menu.addItem(item)
    }
}
