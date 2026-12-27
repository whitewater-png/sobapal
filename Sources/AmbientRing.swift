// 足元の影を使ったアンビエント進捗リング（Sec F）
// ポモドーロ（作業／休憩）や 5 分以内のメモカウントダウンを、キャラの足元の楕円影に沿って
// 極細の静かな光の弧として控えめに表示する。
// ・60 段階に量子化し、見た目が変わるときだけ描き直すことで IdlePause を無駄に起こさない
import AppKit
import SpriteKit

// PURE-BEGIN
enum AmbientRingLogic {
    /// 表示する進捗の種類
    enum Kind: Equatable {
        case work
        case rest
        case memo
        case meltypeDownload
    }

    /// リングの現在状態。progress は 0.0〜1.0 にクランプされる（残り割合＝1.0 から 0.0 へ減る）
    struct Snapshot: Equatable {
        var kind: Kind
        var progress: Double {
            didSet {
                let c = AmbientRingLogic.clamp(progress)
                if c != progress { progress = c }
            }
        }

        init(kind: Kind, progress: Double) {
            self.kind = kind
            self.progress = AmbientRingLogic.clamp(progress)
        }
    }

    /// 量子化ステップ数（60 段階に丸めて IdlePause を無駄に起こさない）
    static let steps = 60

    /// 0.0〜1.0 にクランプ（NaN・無限大は 0.0）
    static func clamp(_ value: Double) -> Double {
        guard value.isFinite else { return 0.0 }
        return min(max(value, 0.0), 1.0)
    }

    /// 進捗（0.0〜1.0）を 0〜steps の整数へ量子化する
    static func quantizedStep(progress: Double, steps: Int = AmbientRingLogic.steps) -> Int {
        guard steps > 0 else { return 0 }
        let clamped = clamp(progress)
        let raw = Int((clamped * Double(steps)).rounded())
        return min(max(raw, 0), steps)
    }

    /// 再描画が必要か判定する（nil への／からの変化、種類変化、量子化ステップ変化のときだけ true）
    static func shouldRedraw(prev: (Kind, Int)?, next: Snapshot?) -> Bool {
        switch (prev, next) {
        case (.none, .none):
            return false
        case (.some, .none), (.none, .some):
            return true
        case let (.some(p), .some(n)):
            return p.0 != n.kind || p.1 != quantizedStep(progress: n.progress)
        }
    }

    /// 真上（pi/2）から時計回り（角度減少方向）に残り割合ぶんの弧の開始・終了角を返す
    static func arcAngle(progress: Double) -> (start: CGFloat, end: CGFloat) {
        let p = clamp(progress)
        let start = CGFloat.pi / 2
        let end = start - CGFloat(p) * 2 * CGFloat.pi
        return (start, end)
    }

    /// アクティブな表示対象を優先度順に選ぶ
    /// 優先度: ポモドーロ作業中 > ポモドーロ休憩中 > nextMemoWindow 以内のメモカウントダウン
    static func chooseActive(
        pomoWork: Double?,
        pomoRest: Double?,
        nextMemoRemaining: Double?,
        nextMemoWindow: Double = 300,
        meltypeDownload: Double? = nil
    ) -> Snapshot? {
        if let w = pomoWork, w.isFinite {
            return Snapshot(kind: .work, progress: w)
        }
        if let r = pomoRest, r.isFinite {
            return Snapshot(kind: .rest, progress: r)
        }
        if let rem = nextMemoRemaining, rem.isFinite,
           nextMemoWindow.isFinite, nextMemoWindow > 0,
           rem >= 0, rem <= nextMemoWindow {
            return Snapshot(kind: .memo, progress: rem / nextMemoWindow)
        }
        if let dl = meltypeDownload, dl.isFinite {
            return Snapshot(kind: .meltypeDownload, progress: dl)
        }
        return nil
    }
}
// PURE-END

/// キャラの足元の楕円影に沿って極細の進捗リングを描く SpriteKit ノード
final class AmbientRingNode: SKNode {
    private let trackNode = SKShapeNode()
    private let arcNode = SKShapeNode()

    private var lastState: (AmbientRingLogic.Kind, Int)?
    private var lastRadii: (CGFloat, CGFloat)?
    private var lastReducedMotion: Bool?

    override init() {
        super.init()
        zPosition = -0.5
        isHidden = true

        trackNode.fillColor = .clear
        trackNode.lineWidth = 2.0
        trackNode.isAntialiased = true
        trackNode.zPosition = 0
        addChild(trackNode)

        arcNode.fillColor = .clear
        arcNode.lineWidth = 2.2
        arcNode.lineCap = .round
        arcNode.lineJoin = .round
        arcNode.isAntialiased = true
        arcNode.zPosition = 1
        addChild(arcNode)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// 状態を適用し、実際に描画を更新した場合のみ true を返す（IdlePause フレンドリー）
    @discardableResult
    func apply(
        _ snapshot: AmbientRingLogic.Snapshot?,
        radiusX: CGFloat,
        radiusY: CGFloat,
        reducedMotion: Bool
    ) -> Bool {
        let rx = max(1, radiusX.isFinite ? radiusX : 1)
        let ry = max(1, radiusY.isFinite ? radiusY : 1)

        guard let snap = snapshot else {
            guard AmbientRingLogic.shouldRedraw(prev: lastState, next: nil) else {
                return false
            }
            lastState = nil
            lastRadii = nil
            lastReducedMotion = nil
            trackNode.path = nil
            arcNode.path = nil
            isHidden = true
            return true
        }

        let stateChanged = AmbientRingLogic.shouldRedraw(prev: lastState, next: snap)
        let radiiChanged = lastRadii.map { abs($0.0 - rx) > 0.01 || abs($0.1 - ry) > 0.01 } ?? true
        let motionChanged = lastReducedMotion != reducedMotion

        guard stateChanged || radiiChanged || motionChanged else {
            return false
        }

        let step = AmbientRingLogic.quantizedStep(progress: snap.progress)
        lastState = (snap.kind, step)
        lastRadii = (rx, ry)
        lastReducedMotion = reducedMotion

        let color = Self.strokeColor(for: snap.kind)
        trackNode.strokeColor = color.withAlphaComponent(0.16)
        arcNode.strokeColor = color
        arcNode.glowWidth = reducedMotion ? 0.0 : 1.2

        let ellipseRect = CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2)
        trackNode.path = CGPath(ellipseIn: ellipseRect, transform: nil)
        arcNode.path = Self.makeArcPath(step: step, radiusX: rx, radiusY: ry)
        isHidden = false
        return true
    }

    private static func strokeColor(for kind: AmbientRingLogic.Kind) -> NSColor {
        switch kind {
        case .work:
            // 落ち着いたシアン／ブルー
            return NSColor(srgbRed: 0.32, green: 0.72, blue: 0.92, alpha: 0.82)
        case .rest:
            // やさしいグリーン
            return NSColor(srgbRed: 0.42, green: 0.80, blue: 0.56, alpha: 0.82)
        case .memo:
            // 温かなアンバー
            return NSColor(srgbRed: 0.95, green: 0.72, blue: 0.30, alpha: 0.85)
        case .meltypeDownload:
            // Meltype ミントティール（Zenzai モデル取得進捗）
            return NSColor(srgbRed: 0.14, green: 0.76, blue: 0.68, alpha: 0.88)
        }
    }

    private static func makeArcPath(step: Int, radiusX rx: CGFloat, radiusY ry: CGFloat) -> CGPath? {
        if step <= 0 {
            return nil
        }
        if step >= AmbientRingLogic.steps {
            let rect = CGRect(x: -rx, y: -ry, width: rx * 2, height: ry * 2)
            return CGPath(ellipseIn: rect, transform: nil)
        }
        let progress = Double(step) / Double(AmbientRingLogic.steps)
        let angles = AmbientRingLogic.arcAngle(progress: progress)
        let path = CGMutablePath()
        let transform = CGAffineTransform(scaleX: rx, y: ry)
        path.addArc(
            center: .zero,
            radius: 1.0,
            startAngle: angles.start,
            endAngle: angles.end,
            clockwise: true,
            transform: transform
        )
        return path
    }
}
