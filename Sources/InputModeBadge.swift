// 入力モード（あ / A / Meltype）アンビエント表示
// 入力ソース切り替え通知（kTISNotifySelectedKeyboardInputSourceChanged）だけを購読し、
// ポーリングなし・権限不要で、キャラの頭上に小さなピル型バッジをふわっと表示する。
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
    static let headGap: CGFloat = 6
    static let screenMargin: CGFloat = 4

    static func classify(sourceID: String, localizedName: String?) -> Badge {
        let low = sourceID.lowercased()
        let tokens = Set(low.split { !$0.isLetter && !$0.isNumber }.map(String.init))
        let trimmedName = localizedName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        // 1. Meltype
        if low.contains("meltype") {
            let isLatin = low.contains("ascii") || low.contains("alphanumeric") || low.contains("roman")
            if isLatin {
                return Badge(glyph: "A", label: "Meltype 英数", isJapanese: false, isMeltype: true)
            }
            return Badge(glyph: "あ", label: "Meltype", isJapanese: true, isMeltype: true)
        }

        // 2. 日本語 IME 内の英数/ローマ字直接入力モード（例: Kotoeri.RomajiTyping.Roman / Japanese.Roman）
        let isExplicitLatinMode = low.contains("ascii") || low.contains("alphanumeric") || low.contains("roman")
        if isExplicitLatinMode {
            let label = trimmedName.isEmpty ? "英数" : trimmedName
            return Badge(glyph: "A", label: label, isJapanese: false, isMeltype: false)
        }

        // 3. 通常の日本語 IME
        let isJapaneseIME = low.contains("japanese")
            || low.contains("hiragana")
            || low.contains("katakana")
            || low.contains("kotoeri")
            || low.contains("atok")
            || low.contains("aquaskk")
            || low.contains("azooKey".lowercased())
            || low.contains("kana")
        if isJapaneseIME {
            let isKatakana = low.contains("katakana") || trimmedName.contains("カタカナ")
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

    static func shouldShow(concealed: Bool, quiet: Bool, changed: Bool) -> Bool {
        !concealed && !quiet && changed
    }

    static func panelOrigin(petFrame: CGRect, panelSize: CGSize, visibleFrame: CGRect) -> CGPoint {
        let rawX = petFrame.midX - panelSize.width / 2
        let rawY = petFrame.maxY + headGap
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

    private static let height: CGFloat = 28
    private static let chipSize: CGFloat = 20
    private static let leftPad: CGFloat = 5
    private static let rightPad: CGFloat = 10
    private static let gap: CGFloat = 6
    private static let maxLabelWidth: CGFloat = 140

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true

        glyphLabel.font = .systemFont(ofSize: 12, weight: .bold)
        glyphLabel.alignment = .center
        glyphLabel.textColor = .white
        glyphLabel.lineBreakMode = .byClipping

        textLabel.font = .systemFont(ofSize: 12, weight: .medium)
        textLabel.lineBreakMode = .byTruncatingTail

        addSubview(glyphLabel)
        addSubview(textLabel)
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(_ badge: InputModeLogic.Badge) -> CGSize {
        self.badge = badge
        glyphLabel.stringValue = badge.glyph
        textLabel.stringValue = badge.label
        textLabel.textColor = Self.textColor(for: badge)

        let textFit = textLabel.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: Self.maxLabelWidth, height: Self.height)) ?? .zero
        let textW = min(Self.maxLabelWidth, ceil(textFit.width))
        let textH = ceil(textFit.height)

        let totalW = Self.leftPad + Self.chipSize + Self.gap + textW + Self.rightPad
        let h = Self.height

        let chipY = (h - Self.chipSize) / 2
        let glyphFit = glyphLabel.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: Self.chipSize, height: Self.chipSize)) ?? .zero
        let glyphH = ceil(glyphFit.height)
        glyphLabel.frame = NSRect(
            x: Self.leftPad,
            y: chipY + (Self.chipSize - glyphH) / 2,
            width: Self.chipSize,
            height: glyphH
        )
        textLabel.frame = NSRect(
            x: Self.leftPad + Self.chipSize + Self.gap,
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

        let chipRect = NSRect(
            x: Self.leftPad,
            y: (bounds.height - Self.chipSize) / 2,
            width: Self.chipSize,
            height: Self.chipSize
        )
        let chip = NSBezierPath(ovalIn: chipRect)
        Self.accentColor(for: badge).setFill()
        chip.fill()
    }

    private static func isDark(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    private static func accentColor(for badge: InputModeLogic.Badge) -> NSColor {
        NSColor(name: nil) { appearance in
            let dark = isDark(appearance)
            if badge.isJapanese && badge.isMeltype {
                // Meltype 日本語: 特徴的なティール / 青緑
                return dark
                    ? NSColor(calibratedRed: 0.14, green: 0.72, blue: 0.68, alpha: 1.0)
                    : NSColor(calibratedRed: 0.08, green: 0.58, blue: 0.56, alpha: 1.0)
            }
            if badge.isJapanese {
                // 通常日本語: 温かみのあるコーラル / アンバー系
                return dark
                    ? NSColor(calibratedRed: 0.93, green: 0.45, blue: 0.34, alpha: 1.0)
                    : NSColor(calibratedRed: 0.85, green: 0.34, blue: 0.24, alpha: 1.0)
            }
            if badge.isMeltype {
                // Meltype 英数: 落ち着いたティールスレート
                return dark
                    ? NSColor(calibratedRed: 0.36, green: 0.52, blue: 0.58, alpha: 1.0)
                    : NSColor(calibratedRed: 0.30, green: 0.45, blue: 0.52, alpha: 1.0)
            }
            // 通常英数・その他: 落ち着いたブルーグレー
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

    private var observer: NSObjectProtocol?
    private var panel: InputModePillPanel?
    private var hideWork: DispatchWorkItem?
    private var generation = 0
    private(set) var lastBadge: InputModeLogic.Badge?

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
        observer = DistributedNotificationCenter.default().addObserver(
            forName: name,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleInputSourceChanged()
        }
    }

    func stop() {
        if let observer {
            DistributedNotificationCenter.default().removeObserver(observer)
            self.observer = nil
        }
        hideWork?.cancel()
        hideWork = nil
        generation += 1
        panel?.orderOut(nil)
    }

    func follow(_ petFrame: CGRect) {
        guard let panel, panel.isVisible else { return }
        position(panel, near: petFrame)
    }

    private func handleInputSourceChanged() {
        guard let badge = Self.currentBadge() else { return }
        let changed = (badge != lastBadge)
        lastBadge = badge

        guard let app else { return }
        guard InputModeLogic.shouldShow(
            concealed: app.mo.concealed,
            quiet: app.quiet.holding,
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

        let size = p.pillView.configure(badge)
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
        let origin = InputModeLogic.panelOrigin(
            petFrame: petFrame,
            panelSize: p.frame.size,
            visibleFrame: visibleFrame
        )
        if p.frame.origin != origin {
            p.setFrameOrigin(origin)
        }
    }

    private static func currentBadge() -> InputModeLogic.Badge? {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return nil }
        guard let idPtr = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return nil }
        let id = Unmanaged<CFString>.fromOpaque(idPtr).takeUnretainedValue() as String
        var name: String?
        if let namePtr = TISGetInputSourceProperty(source, kTISPropertyLocalizedName) {
            name = Unmanaged<CFString>.fromOpaque(namePtr).takeUnretainedValue() as String
        }
        return InputModeLogic.classify(sourceID: id, localizedName: name)
    }
}
