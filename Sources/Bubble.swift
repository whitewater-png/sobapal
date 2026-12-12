// 吹き出し：キャラとは別の小さな透明パネル。クリックは下へ通す（文字は NSTextField で描くので HTML は解釈しない）
import AppKit

final class BubbleView: NSView {
    static let maxWidth: CGFloat = 240, pad: CGFloat = 10, tail: CGFloat = 8, radius: CGFloat = 12
    let label = NSTextField(wrappingLabelWithString: "")
    var tailX: CGFloat = 0 { didSet { if tailX != oldValue { needsDisplay = true } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        label.font = .systemFont(ofSize: 13)
        label.textColor = .labelColor
        label.isSelectable = false
        label.maximumNumberOfLines = 8
        label.lineBreakMode = .byWordWrapping
        addSubview(label)
    }
    required init?(coder: NSCoder) { fatalError() }

    /// 文字に合わせた大きさを返し、中身を並べ直す
    func layout(_ text: String) -> CGSize {
        label.stringValue = text
        let fit = label.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: Self.maxWidth, height: 400))
        let w = min(Self.maxWidth, ceil(fit.width)), h = ceil(fit.height)
        label.frame = NSRect(x: Self.pad, y: Self.tail + Self.pad, width: w, height: h)
        return CGSize(width: w + Self.pad * 2, height: h + Self.pad * 2 + Self.tail)
    }

    override func draw(_ dirty: NSRect) {
        let body = NSRect(x: 1, y: Self.tail + 1, width: bounds.width - 2, height: bounds.height - Self.tail - 2)
        let round = NSBezierPath(roundedRect: body, xRadius: Self.radius, yRadius: Self.radius)
        let tx = min(max(tailX, Self.radius + 8), bounds.width - Self.radius - 8)
        let tail = NSBezierPath()
        tail.move(to: NSPoint(x: tx - 7, y: Self.tail + 3)); tail.line(to: NSPoint(x: tx, y: 1))
        tail.line(to: NSPoint(x: tx + 7, y: Self.tail + 3)); tail.close()
        let fill = NSColor.textBackgroundColor.withAlphaComponent(0.97), edge = NSColor.separatorColor
        fill.setFill(); round.fill()
        edge.setStroke(); round.lineWidth = 1; round.stroke()
        fill.setFill(); tail.fill()                       // 体の枠線のうち、しっぽの根元だけを塗りつぶす
        let sides = NSBezierPath()
        sides.move(to: NSPoint(x: tx - 7, y: Self.tail + 1)); sides.line(to: NSPoint(x: tx, y: 1))
        sides.line(to: NSPoint(x: tx + 7, y: Self.tail + 1))
        sides.lineWidth = 1; sides.stroke()
    }
}

final class BubblePanel: NSPanel {
    let bubble = BubbleView()
    private var hideWork: DispatchWorkItem?
    /// この時刻までは、ほかの吹き出しで上書きしない（メモの知らせなど、消えると困るもの）
    private(set) var lockedUntil = Date.distantPast
    var locked: Bool { Date() < lockedUntil }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        ignoresMouseEvents = true                       // 吹き出しの上もクリックは下のアプリへ
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        contentView = bubble
    }
    override var canBecomeKey: Bool { false }

    /// hold: 出しておく秒数。省略時は文字数から決める（最長 9 秒）
    func say(_ text: String, near pet: NSRect, hold: TimeInterval? = nil, lock: Bool = false) {
        if locked && !lock { return }
        hideWork?.cancel()
        setContentSize(bubble.layout(text))
        bubble.needsDisplay = true
        follow(pet, force: true)
        if !isVisible { alphaValue = 0 }
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; animator().alphaValue = 1 }
        let shown = hold ?? min(9, 3 + Double(text.count) * 0.12)
        lockedUntil = lock ? Date().addingTimeInterval(shown) : .distantPast
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + shown, execute: work)
    }

    func hide() {
        hideWork?.cancel()
        lockedUntil = .distantPast
        guard isVisible else { return }
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.25; animator().alphaValue = 0 },
                                            completionHandler: { [weak self] in
            if self?.alphaValue == 0 { self?.orderOut(nil) }
        })
    }

    /// キャラの頭の上に置く。画面の端では内側にずらし、しっぽはキャラの方を向ける
    func follow(_ pet: NSRect, force: Bool = false) {
        guard isVisible || force else { return }
        let s = (NSScreen.screens.first { $0.frame.intersects(pet) } ?? NSScreen.screens.first)?.visibleFrame ?? .zero
        let w = frame.width, h = frame.height
        let x = min(max(pet.midX - w / 2, s.minX + 4), s.maxX - w - 4)
        let y = min(pet.minY + pet.height * 0.80, s.maxY - h)
        if frame.origin != CGPoint(x: x, y: y) { setFrameOrigin(CGPoint(x: x, y: y)) }
        bubble.tailX = pet.midX - x
    }
}
