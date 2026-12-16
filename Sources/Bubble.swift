// 吹き出し：キャラとは別の小さな透明パネル。クリックは下へ通す（文字は NSTextField で描くので HTML は解釈しない）
import AppKit

final class BubbleView: NSView {
    static let maxWidth: CGFloat = 240, pad: CGFloat = 10, tail: CGFloat = 8, radius: CGFloat = 12
    let label = NSTextField(wrappingLabelWithString: "")
    var tailX: CGFloat = 0 { didSet { if tailX != oldValue { needsDisplay = true } } }
    var widthLimit = BubbleView.maxWidth               // 文の幅の上限（既定は 240。案 19 の小さな吹き出しだけ広げて、1 行に収める）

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

    private(set) var full = ""
    /// 確認用：いま見えている文字数（透明にしていない文字）
    var shownCount: Int {
        var n = 0
        let a = label.attributedStringValue
        a.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: a.length)) { v, r, _ in
            if (v as? NSColor) != NSColor.clear { n += (a.string as NSString).substring(with: r).count }
        }
        return n
    }
    private var typer: Timer?
    /// 文字に合わせた大きさを返し、中身を並べ直す。typing なら 1 文字ずつ見せる（大きさと折り返しは最初から全文で決める）
    func layout(_ text: String, typing: Bool = false) -> CGSize {
        typer?.invalidate(); typer = nil
        label.font = .systemFont(ofSize: min(22, max(12, UserDefaults.standard.double(forKey:"bubbleFont"))))
        full = text
        label.stringValue = text
        let fit = label.cell!.cellSize(forBounds: NSRect(x: 0, y: 0, width: widthLimit, height: 400))
        let w = min(widthLimit, ceil(fit.width)), h = ceil(fit.height)
        label.frame = NSRect(x: Self.pad, y: Self.tail + Self.pad, width: w, height: h)
        if typing && text.count > 1 { startTyping() }
        return CGSize(width: w + Self.pad * 2, height: h + Self.pad * 2 + Self.tail)
    }

    /// まだ出していない文字は透明にして置いておく（折り返しの位置が途中で変わらない）
    private func reveal(_ n: Int) {
        let shown = String(full.prefix(n)), rest = String(full.dropFirst(n))
        let a = NSMutableAttributedString(string: shown, attributes: [.font: label.font!, .foregroundColor: NSColor.labelColor])
        a.append(NSAttributedString(string: rest, attributes: [.font: label.font!, .foregroundColor: NSColor.clear]))
        label.attributedStringValue = a
    }

    private func startTyping() {
        let total = full.count
        let per = min(0.035, 1.2 / Double(total))          // 長い文でも 1.2 秒で出し切る
        var n = 0
        reveal(0)
        let t = Timer(timeInterval: per, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            n += 1
            if n >= total { t.invalidate(); self.typer = nil; self.label.stringValue = self.full; return }
            self.reveal(n)
        }
        RunLoop.main.add(t, forMode: .common)
        typer = t
    }

    /// しっぽの所を支点に、小さく出てきて少し行き過ぎて戻る
    func pop() {
        wantsLayer = true
        guard let layer else { return }
        let cx = min(max(tailX, 0), bounds.width), cy: CGFloat = 0
        func around(_ k: CGFloat) -> CATransform3D {
            CATransform3DConcat(CATransform3DConcat(CATransform3DMakeTranslation(-cx, -cy, 0),
                                                    CATransform3DMakeScale(k, k, 1)),
                                CATransform3DMakeTranslation(cx, cy, 0))
        }
        let a = CAKeyframeAnimation(keyPath: "transform")
        a.values = [around(0.82), around(1.04), around(0.99), around(1)].map { NSValue(caTransform3D: $0) }
        a.keyTimes = [0, 0.55, 0.8, 1]
        a.duration = 0.26
        a.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeInEaseOut),
                             CAMediaTimingFunction(name: .easeInEaseOut)]
        layer.add(a, forKey: "pop")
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
    private(set) var generation = 0                 // 出すたびに増やす（確認用に外から読める）。消すアニメの終わりが、後から出した吹き出しを閉じないように
    /// この時刻までは、ほかの吹き出しで上書きしない（メモの知らせなど、消えると困るもの）
    private(set) var lockedUntil = Date.distantPast
    var locked: Bool { Date() < lockedUntil }
    /// 上書き禁止で出している文と、残りの秒数（邪魔しないモードが消すときに預かり直すため）
    private(set) var lockedText: String?
    var lockedRemaining: TimeInterval { max(0, lockedUntil.timeIntervalSinceNow) }
    /// 吹き出しが消えるとき・動くときの知らせ口（案 15：吹き出しの下のボタンが一緒に消える・ついてくる）
    var onHide: (() -> Void)?
    var onFollow: (() -> Void)?
    /// 吹き出しを出していて、まだ消す段取りに入っていない（消えるアニメの間は false）。描画ではなくタイマーだけで決まる
    var showing: Bool { hideWork.map { !$0.isCancelled } ?? false }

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

    /// hold: 出しておく秒数。省略時は設定に従う
    func say(_ text: String, near pet: NSRect, hold: TimeInterval? = nil, lock: Bool = false) {
        if locked && !lock { return }
        generation += 1
        var text = text
        if locked, lock, let old = lockedText, old != text { text = text + "\n" + old }   // 前の知らせ（メモなど）を消さない
        hideWork?.cancel()
        let still = UserDefaults.standard.bool(forKey:"petStill") || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let fresh = !isVisible || alphaValue < 0.5
        setContentSize(bubble.layout(text, typing: !still))
        bubble.needsDisplay = true
        follow(pet, force: true)
        if !isVisible { alphaValue = 0 }
        orderFrontRegardless()
        if fresh && !still { bubble.pop() }
        NSAnimationContext.runAnimationGroup { $0.duration = 0.15; animator().alphaValue = 1 }
        let shown = hold ?? min(20, max(3 + Double(text.count) * 0.12, UserDefaults.standard.double(forKey:"bubbleSeconds")))
        lockedUntil = lock ? Date().addingTimeInterval(shown) : .distantPast
        lockedText = lock ? text : nil
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + shown, execute: work)
    }

    func hide() {
        onHide?()
        hideWork?.cancel()
        lockedUntil = .distantPast
        lockedText = nil
        guard isVisible else { return }
        let g = generation
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.25; animator().alphaValue = 0 },
                                            completionHandler: { [weak self] in
            guard let self, self.generation == g else { return }
            self.orderOut(nil)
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
        onFollow?()
    }
}