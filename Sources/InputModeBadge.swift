// 入力モード（あ / A / Meltype）アンビエント表示
// 入力ソース切り替え通知（kTISNotifySelectedKeyboardInputSourceChanged）を deliverImmediately で購読し、
// ポーリングなし・権限不要で、キャラの頭上（実際の頭頂・大きさに合わせた位置とサイズ）に小さなピル型バッジをふわっと表示する。
import AppKit
import Carbon.HIToolbox

// PURE-BEGIN
enum InputModeLogic {
    struct Badge: Equatable {
        let glyph: String
        let label: String
        let isJapanese: Bool
        let isMeltype: Bool
    }

    static let displayDuration: TimeInterval = 1.6
    static let headGap: CGFloat = 4
    static let defaultHeadRatio: CGFloat = 0.82
    static let screenMargin: CGFloat = 4

    /// キャラの表示倍率（petScale）からバッジの見た目倍率を決める（小さすぎ・大きすぎを抑える）
    static func pillScale(for petScale: CGFloat) -> CGFloat {
        guard petScale.isFinite, petScale > 0 else { return 1.0 }
        return min(max(petScale, 0.75), 1.20)
    }

    /// sourceID と（あれば）inputModeID・localizedName から表示バッジを分類する
    static func classify(sourceID: String, localizedName: String?, inputModeID: String? = nil) -> Badge {
        let low = sourceID.lowercased()
        let modeLow = (inputModeID ?? "").lowercased()
        let combined = modeLow.isEmpty ? low : (low + " " + modeLow)
        let tokens = Set(combined.split { !$0.isLetter && !$0.isNumber }.map(String.init))
        let trimmedName = localizedName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        // 英数・直接入力を示すキーワード（ATOK の HalfWidthEiji・FullWidthRoman 等も含む）
        let isExplicitLatin = combined.contains("ascii")
            || combined.contains("alphanumeric")
            || combined.contains("roman")
            || combined.contains("eiji")
            || trimmedName.contains("英字")
            || trimmedName.contains("英数")

        // 1. Meltype
        if combined.contains("meltype") {
            if isExplicitLatin {
                return Badge(glyph: "A", label: "Meltype 英数", isJapanese: false, isMeltype: true)
            }
            return Badge(glyph: "あ", label: "Meltype", isJapanese: true, isMeltype: true)
        }

        // 2. 日本語 IME 内の英数/ローマ字直接入力モード（例: Kotoeri.RomajiTyping.Roman / Google.Roman / ATOK.HalfWidthEiji）
        if isExplicitLatin {
            let label = trimmedName.isEmpty ? "英数" : trimmedName
            return Badge(glyph: "A", label: label, isJapanese: false, isMeltype: false)
        }

        // 3. 通常の日本語 IME
        let isJapaneseIME = combined.contains("japanese")
            || combined.contains("hiragana")
            || combined.contains("katakana")
            || combined.contains("kotoeri")
            || combined.contains("atok")
            || combined.contains("aquaskk")
            || combined.contains("azookey")
            || combined.contains("kana")
        if isJapaneseIME {
            let isKatakana = combined.contains("katakana") || trimmedName.contains("カタカナ")
            let glyph = isKatakana ? "ア" : "あ"
            let label = trimmedName.isEmpty ? (isKatakana ? "カタカナ" : "日本語") : trimmedName
            return Badge(glyph: glyph, label: label, isJapanese: true, isMeltype: false)
        }

        // 4. 英数・ABC・US・Latin 系キーボードレイアウト
        let latinTokens: Set<String> = [
            "abc", "us", "usinternational", "british", "australian",
            "canadian", "colemak", "dvorak", "qwerty", "en", "english", "uk", "latin"
        ]
        if !tokens.isDisjoint(with: latinTokens) || low.hasPrefix("com.apple.keylayout.us") {
            let label = trimmedName.isEmpty ? "ABC" : trimmedName
            return Badge(glyph: "A", label: label, isJapanese: false, isMeltype: false)
        }

        // 5. その他（中国語・韓国語など）
        let glyph = trimmedName.first.map(String.init) ?? "🌐"
        let label = trimmedName.isEmpty ? "IME" : trimmedName
        return Badge(glyph: glyph, label: label, isJapanese: false, isMeltype: false)
    }

    /// 入力モードバッジを出してよいか。
    /// 非表示中（concealed）や画面共有中（sharing）は隠すが、全画面アプリや集中モード中は入力確認のため表示する。
    static func shouldShow(concealed: Bool, sharing: Bool, changed: Bool) -> Bool {
        !concealed && !sharing && changed
    }

    /// 既存テスト・呼び出し互換用
    static func shouldShow(concealed: Bool, quiet: Bool, changed: Bool) -> Bool {
        !concealed && !quiet && changed
    }

    /// キャラの頭頂位置（headTopY、未指定時は petFrame の defaultHeadRatio の高さ）のすぐ上中央に配置する。
    /// キャラの大きさに連動し、頭の上に不自然な余白が空かないようにする。
    static func panelOrigin(
        petFrame: CGRect,
        panelSize: CGSize,
        visibleFrame: CGRect,
        headTopY: CGFloat? = nil
    ) -> CGPoint {
        let anchorY = headTopY ?? (petFrame.minY + petFrame.height * defaultHeadRatio)
        let scaledGap = max(2, headGap * pillScale(for: petFrame.height / 180.0))
        let rawX = petFrame.midX - panelSize.width / 2
        let rawY = anchorY + scaledGap
        guard visibleFrame.width > 0, visibleFrame.height > 0 else {
            return CGPoint(x: rawX, y: rawY)
        }
        let minX = visibleFrame.minX + screenMargin
        let maxX = max(minX, visibleFrame.maxX - panelSize.width - screenMargin)
        let minY = visibleFrame.minY + screenMargin
        let maxY = max(minY, visibleFrame.maxY - panelSize.height - screenMargin)
        return CGPoint(
            x: min(max(rawX, minX), maxX),
            y: min(max(rawY, minY), maxY)
        )
    }
}
// PURE-END

// MARK: - ピル型バッジビュー

private final class InputModePillView: NSView {
    private let glyphLabel = NSTextField(labelWithString: "")
    private let textLabel = NSTextField(labelWithString: "")
    private var badge = InputModeLogic.Badge(glyph: "A", label: "ABC", isJapanese: false, isMeltype: false)
    private var uiScale: CGFloat = 1.0

    private static let baseHeight: CGFloat = 26
    private static let baseChipSize: CGFloat = 18
    private static let baseLeftPad: CGFloat = 4.5
    private static let baseRightPad: CGFloat = 9
    private static let baseGap: CGFloat = 5
    private static let baseMaxLabelWidth: CGFloat = 132

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true

        glyphLabel.alignment = .center
        glyphLabel.textColor = .white
        glyphLabel.lineBreakMode = .byClipping

        textLabel.lineBreakMode = .byTruncatingTail

        addSubview(glyphLabel)
        addSubview(textLabel)
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(_ badge: InputModeLogic.Badge, scale: CGFloat = 1.0) -> CGSize {
        self.badge = badge
        let k = InputModeLogic.pillScale(for: scale)
        self.uiScale = k

        let h = (Self.baseHeight * k).rounded()
        let chip = (Self.baseChipSize * k).rounded()
        let leftPad = (Self.baseLeftPad * k).rounded()
        let rightPad = (Self.baseRightPad * k).rounded()
        let gap = (Self.baseGap * k).rounded()
        let maxLabelW = (Self.baseMaxLabelWidth * k).rounded()

        glyphLabel.font = .systemFont(ofSize: max(10, (11.5 * k).rounded()), weight: .bold)
        textLabel.font = .systemFont(ofSize: max(10, (11.5 * k).rounded()), weight: .medium)
        glyphLabel.stringValue = badge.glyph
        textLabel.stringValue = badge.label
        textLabel.textColor = Self.textColor(for: badge)

        let textFit = textLabel.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: maxLabelW, height: h)) ?? .zero
        let textW = min(maxLabelW, ceil(textFit.width))
        let textH = ceil(textFit.height)

        let totalW = leftPad + chip + gap + textW + rightPad

        let chipY = (h - chip) / 2
        let glyphFit = glyphLabel.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: chip, height: chip)) ?? .zero
        let glyphH = ceil(glyphFit.height)
        glyphLabel.frame = NSRect(
            x: leftPad,
            y: chipY + (chip - glyphH) / 2,
            width: chip,
            height: glyphH
        )
        textLabel.frame = NSRect(
            x: leftPad + chip + gap,
            y: (h - textH) / 2,
            width: textW,
            height: textH
        )

        needsDisplay = true
        return CGSize(width: totalW, height: h)
    }

    override func draw(_ dirtyRect: NSRect) {
        let inset = bounds.insetBy(dx: 0.75, dy: 0.75)
        let radius = inset.height / 2
        let pill = NSBezierPath(roundedRect: inset, xRadius: radius, yRadius: radius)

        Self.backgroundColor(for: badge).setFill()
        pill.fill()

        Self.borderColor(for: badge).setStroke()
        pill.lineWidth = 1
        pill.stroke()

        let chip = (Self.baseChipSize * uiScale).rounded()
        let leftPad = (Self.baseLeftPad * uiScale).rounded()
        let chipRect = NSRect(
            x: leftPad,
            y: (bounds.height - chip) / 2,
            width: chip,
            height: chip
        )
        let oval = NSBezierPath(ovalIn: chipRect)
        Self.accentColor(for: badge).setFill()
        oval.fill()
    }

    private static func isDark(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    private static func accentColor(for badge: InputModeLogic.Badge) -> NSColor {
        NSColor(name: nil) { appearance in
            let dark = isDark(appearance)
            if badge.isJapanese && badge.isMeltype {
                return dark
                    ? NSColor(calibratedRed: 0.14, green: 0.72, blue: 0.68, alpha: 1.0)
                    : NSColor(calibratedRed: 0.08, green: 0.58, blue: 0.56, alpha: 1.0)
            }
            if badge.isJapanese {
                return dark
                    ? NSColor(calibratedRed: 0.93, green: 0.45, blue: 0.34, alpha: 1.0)
                    : NSColor(calibratedRed: 0.85, green: 0.34, blue: 0.24, alpha: 1.0)
            }
            if badge.isMeltype {
                return dark
                    ? NSColor(calibratedRed: 0.36, green: 0.52, blue: 0.58, alpha: 1.0)
                    : NSColor(calibratedRed: 0.30, green: 0.45, blue: 0.52, alpha: 1.0)
            }
            return dark
                ? NSColor(calibratedRed: 0.42, green: 0.50, blue: 0.60, alpha: 1.0)
                : NSColor(calibratedRed: 0.36, green: 0.44, blue: 0.55, alpha: 1.0)
        }
    }

    private static func backgroundColor(for badge: InputModeLogic.Badge) -> NSColor {
        NSColor(name: nil) { appearance in
            let dark = isDark(appearance)
            if badge.isJapanese && badge.isMeltype {
                return dark
                    ? NSColor(calibratedRed: 0.09, green: 0.16, blue: 0.17, alpha: 0.94)
                    : NSColor(calibratedRed: 0.94, green: 0.99, blue: 0.98, alpha: 0.96)
            }
            if badge.isJapanese {
                return dark
                    ? NSColor(calibratedRed: 0.18, green: 0.12, blue: 0.11, alpha: 0.94)
                    : NSColor(calibratedRed: 1.00, green: 0.96, blue: 0.94, alpha: 0.96)
            }
            return dark
                ? NSColor(calibratedRed: 0.13, green: 0.15, blue: 0.18, alpha: 0.93)
                : NSColor(calibratedRed: 0.96, green: 0.97, blue: 0.99, alpha: 0.96)
        }
    }

    private static func borderColor(for badge: InputModeLogic.Badge) -> NSColor {
        NSColor(name: nil) { appearance in
            let dark = isDark(appearance)
            return accentColor(for: badge).withAlphaComponent(dark ? 0.42 : 0.30)
        }
    }

    private static func textColor(for badge: InputModeLogic.Badge) -> NSColor {
        NSColor(name: nil) { appearance in
            let dark = isDark(appearance)
            return dark
                ? NSColor(calibratedWhite: 0.95, alpha: 0.96)
                : NSColor(calibratedWhite: 0.14, alpha: 0.94)
        }
    }
}

// MARK: - 非アクティブ・クリック透過パネル

private final class InputModePillPanel: NSPanel {
    let pillView = InputModePillView()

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
        ignoresMouseEvents = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        contentView = pillView
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

// MARK: - 入力ソース監視 & 表示コントローラ

final class InputModeBadgeBox: NSObject {
    weak var app: App?

    private var observing = false
    private var appObserver: NSObjectProtocol?
    private var panel: InputModePillPanel?
    private var hideWork: DispatchWorkItem?
    private var recheckWork: DispatchWorkItem?
    private var generation = 0
    private(set) var lastBadge: InputModeLogic.Badge?
    private var lastBridgeBadgeAt: Date = .distantPast

    var isShowing: Bool { panel?.isVisible ?? false }

    init(app: App) {
        self.app = app
    }

    deinit {
        stop()
    }

    func start() {
        stop()
        lastBadge = Self.currentBadge()
        let name = Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String)
        // deliverImmediately を指定しないと、非アクティブ常駐アプリで通知が遅延・欠落することがある
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(onTISChanged(_:)),
            name: name,
            object: nil,
            suspensionBehavior: .deliverImmediately
        )
        observing = true
        // 「書類ごとに自動的に切り替える」でアプリ切替時に入力ソースが変わった場合も拾う
        appObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.scheduleCheck(delay: 0.06)
        }
    }

    func stop() {
        if observing {
            DistributedNotificationCenter.default().removeObserver(self)
            observing = false
        }
        if let appObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(appObserver)
            self.appObserver = nil
        }
        recheckWork?.cancel(); recheckWork = nil
        hideNow()
    }

    func hideNow() {
        hideWork?.cancel()
        hideWork = nil
        generation += 1
        panel?.orderOut(nil)
    }

    func follow(_ petFrame: CGRect) {
        guard let panel, panel.isVisible else { return }
        position(panel, near: petFrame)
    }

    @objc private func onTISChanged(_ n: Notification) {
        if Thread.isMainThread {
            handleInputSourceChanged()
            scheduleCheck(delay: 0.06)
        } else {
            DispatchQueue.main.async { [weak self] in
                self?.handleInputSourceChanged()
                self?.scheduleCheck(delay: 0.06)
            }
        }
    }

    /// TIS の状態反映が通知直後に数ミリ秒遅れることがあるため、短い遅延で念のため再確認する
    private func scheduleCheck(delay: TimeInterval) {
        recheckWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            self?.recheckWork = nil
            self?.handleInputSourceChanged()
        }
        recheckWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: w)
    }

    /// Meltype 連携ブリッジから届いた実効モード（コード自動英数・アプリ別 OFF・Zenzai 状態など）をそのまま頭上へ表示する（#6）
    func showMeltypeTrueMode(_ badge: InputModeLogic.Badge) {
        let changed = (badge != lastBadge)
        lastBadge = badge
        lastBridgeBadgeAt = Date()
        guard let app else { return }
        guard InputModeLogic.shouldShow(concealed: app.mo.concealed, sharing: app.mo.sharing, changed: changed) else { return }
        show(badge, near: app.petFrame)
    }

    private func handleInputSourceChanged() {
        guard let badge = Self.currentBadge() else { return }
        // 直前に Meltype ブリッジから正確な実効モードを受け取っている間は、TIS 側の粗い推定で上書きしない
        if badge.isMeltype && Date().timeIntervalSince(lastBridgeBadgeAt) < 0.35 { return }
        let changed = (badge != lastBadge)
        lastBadge = badge

        guard let app else { return }
        guard InputModeLogic.shouldShow(
            concealed: app.mo.concealed,
            sharing: app.mo.sharing,
            changed: changed
        ) else { return }

        show(badge, near: app.petFrame)
    }

    private func show(_ badge: InputModeLogic.Badge, near petFrame: CGRect) {
        let p = panel ?? {
            let created = InputModePillPanel()
            panel = created
            return created
        }()

        generation += 1
        hideWork?.cancel()

        let scale = CGFloat(app?.mo.scale ?? 1.0)
        let size = p.pillView.configure(badge, scale: scale)
        p.setContentSize(size)
        position(p, near: petFrame)

        let reduced = (app?.mo.reduced ?? false) || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if !p.isVisible {
            p.alphaValue = 0
        }
        p.orderFrontRegardless()

        if reduced {
            p.alphaValue = 1
        } else {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                p.animator().alphaValue = 1
            }
        }

        let work = DispatchWorkItem { [weak self] in
            self?.fadeOut()
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + InputModeLogic.displayDuration, execute: work)
    }

    private func fadeOut() {
        guard let p = panel, p.isVisible else { return }
        let g = generation
        let reduced = (app?.mo.reduced ?? false) || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if reduced {
            p.orderOut(nil)
            return
        }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.25
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            p.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self, self.generation == g else { return }
            self.panel?.orderOut(nil)
        })
    }

    private func position(_ p: InputModePillPanel, near petFrame: CGRect) {
        let screen = NSScreen.screens.first { $0.frame.intersects(petFrame) } ?? NSScreen.screens.first
        let visibleFrame = screen?.visibleFrame ?? .zero
        let headTopY = app?.petHeadTopY
        let origin = InputModeLogic.panelOrigin(
            petFrame: petFrame,
            panelSize: p.frame.size,
            visibleFrame: visibleFrame,
            headTopY: headTopY
        )
        if p.frame.origin != origin {
            p.setFrameOrigin(origin)
        }
    }

    private static func currentBadge() -> InputModeLogic.Badge? {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return nil }
        guard let idPtr = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return nil }
        let id = Unmanaged<CFString>.fromOpaque(idPtr).takeUnretainedValue() as String
        var modeID: String?
        if let modePtr = TISGetInputSourceProperty(source, kTISPropertyInputModeID) {
            modeID = Unmanaged<CFString>.fromOpaque(modePtr).takeUnretainedValue() as String
        }
        var name: String?
        if let namePtr = TISGetInputSourceProperty(source, kTISPropertyLocalizedName) {
            name = Unmanaged<CFString>.fromOpaque(namePtr).takeUnretainedValue() as String
        }
        return InputModeLogic.classify(sourceID: id, localizedName: name, inputModeID: modeID)
    }
}
