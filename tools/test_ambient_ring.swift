// AmbientRing.swift の PURE 部分（AmbientRingLogic）のテスト（tools/test_ambient_ring.sh から実行）
import Foundation
import CoreGraphics

var failed = 0
var passed = 0
func check(_ c: Bool, _ m: String, line: Int = #line) {
    if c {
        passed += 1
    } else {
        failed += 1
        print("FAIL(\(line)): \(m)")
    }
}
func near(_ a: CGFloat, _ b: CGFloat, eps: CGFloat = 1e-6) -> Bool { abs(a - b) < eps }
func nearD(_ a: Double, _ b: Double, eps: Double = 1e-9) -> Bool { abs(a - b) < eps }

// MARK: 1. Snapshot のクランプ
check(AmbientRingLogic.Snapshot(kind: .work, progress: 0.5).progress == 0.5, "範囲内そのまま")
check(AmbientRingLogic.Snapshot(kind: .work, progress: -0.3).progress == 0.0, "負値は 0.0 にクランプ")
check(AmbientRingLogic.Snapshot(kind: .rest, progress: 1.8).progress == 1.0, "1 超は 1.0 にクランプ")
check(AmbientRingLogic.Snapshot(kind: .memo, progress: .nan).progress == 0.0, "NaN は 0.0")
check(AmbientRingLogic.Snapshot(kind: .memo, progress: .infinity).progress == 0.0, "infinity は 0.0")

var mutSnap = AmbientRingLogic.Snapshot(kind: .work, progress: 0.5)
mutSnap.progress = 2.5
check(mutSnap.progress == 1.0, "代入後も上限クランプ")
mutSnap.progress = -1.0
check(mutSnap.progress == 0.0, "代入後も下限クランプ")

// MARK: 2. quantizedStep
check(AmbientRingLogic.steps == 60, "既定ステップ数は 60")
check(AmbientRingLogic.quantizedStep(progress: 0.0) == 0, "0.0 -> 0")
check(AmbientRingLogic.quantizedStep(progress: 1.0) == 60, "1.0 -> 60")
check(AmbientRingLogic.quantizedStep(progress: 0.5) == 30, "0.5 -> 30")
check(AmbientRingLogic.quantizedStep(progress: 0.25) == 15, "0.25 -> 15")
check(AmbientRingLogic.quantizedStep(progress: -0.5) == 0, "負値 -> 0")
check(AmbientRingLogic.quantizedStep(progress: 1.5) == 60, "1 超 -> 60")
check(AmbientRingLogic.quantizedStep(progress: .nan) == 0, "NaN -> 0")
check(AmbientRingLogic.quantizedStep(progress: 0.5, steps: 10) == 5, "カスタム steps=10")
check(AmbientRingLogic.quantizedStep(progress: 0.5, steps: 0) == 0, "steps<=0 は 0")
check(AmbientRingLogic.quantizedStep(progress: 0.5, steps: -5) == 0, "負の steps は 0")
// 同一ステップ内の微小変化は同じ整数になる
check(
    AmbientRingLogic.quantizedStep(progress: 0.500) == AmbientRingLogic.quantizedStep(progress: 0.502),
    "微小変化は同じステップに丸まる"
)

// MARK: 3. shouldRedraw
check(!AmbientRingLogic.shouldRedraw(prev: nil, next: nil), "nil -> nil は再描画不要")
check(AmbientRingLogic.shouldRedraw(prev: (.work, 30), next: nil), "表示 -> nil は再描画必要")
check(AmbientRingLogic.shouldRedraw(prev: nil, next: .init(kind: .work, progress: 0.5)), "nil -> 表示 は再描画必要")
check(!AmbientRingLogic.shouldRedraw(prev: (.work, 30), next: .init(kind: .work, progress: 0.501)), "同種・同ステップは再描画不要")
check(AmbientRingLogic.shouldRedraw(prev: (.work, 30), next: .init(kind: .work, progress: 29.0 / 60.0)), "ステップ変化は再描画必要")
check(AmbientRingLogic.shouldRedraw(prev: (.work, 30), next: .init(kind: .rest, progress: 0.5)), "種類変化（work->rest）は再描画必要")
check(AmbientRingLogic.shouldRedraw(prev: (.rest, 30), next: .init(kind: .memo, progress: 0.5)), "種類変化（rest->memo）は再描画必要")

// MARK: 4. arcAngle
let a0 = AmbientRingLogic.arcAngle(progress: 0.0)
check(near(a0.start, .pi / 2) && near(a0.end, .pi / 2), "progress=0 は真上から長さ 0")

let a25 = AmbientRingLogic.arcAngle(progress: 0.25)
check(near(a25.start, .pi / 2) && near(a25.end, 0.0), "progress=0.25 は真上から 3 時方向（0）まで時計回り")

let a50 = AmbientRingLogic.arcAngle(progress: 0.5)
check(near(a50.start, .pi / 2) && near(a50.end, -.pi / 2), "progress=0.5 は真上から真下（-pi/2）まで")

let a100 = AmbientRingLogic.arcAngle(progress: 1.0)
check(near(a100.start, .pi / 2) && near(a100.end, -3 * .pi / 2), "progress=1.0 は真上から時計回りに 1 周")

let aOver = AmbientRingLogic.arcAngle(progress: 1.5)
check(near(aOver.end, -3 * .pi / 2), "1 超もクランプして 1 周")

let aUnder = AmbientRingLogic.arcAngle(progress: -0.2)
check(near(aUnder.end, .pi / 2), "負値もクランプして長さ 0")

// MARK: 5. chooseActive（優先度と境界条件）
// すべて nil
check(AmbientRingLogic.chooseActive(pomoWork: nil, pomoRest: nil, nextMemoRemaining: nil) == nil, "全 nil は nil")

// 優先度: work > rest > memo
let p1 = AmbientRingLogic.chooseActive(pomoWork: 0.8, pomoRest: 0.4, nextMemoRemaining: 60)
check(p1 == .init(kind: .work, progress: 0.8), "work が最優先")

let p2 = AmbientRingLogic.chooseActive(pomoWork: nil, pomoRest: 0.4, nextMemoRemaining: 60)
check(p2 == .init(kind: .rest, progress: 0.4), "work が無ければ rest が優先")

let p3 = AmbientRingLogic.chooseActive(pomoWork: nil, pomoRest: nil, nextMemoRemaining: 150)
check(p3?.kind == .memo && nearD(p3?.progress ?? -1, 0.5), "memo 150/300 -> 0.5")

// memo の境界値（300 秒以内）
let mAtWindow = AmbientRingLogic.chooseActive(pomoWork: nil, pomoRest: nil, nextMemoRemaining: 300)
check(mAtWindow?.kind == .memo && nearD(mAtWindow?.progress ?? -1, 1.0), "ちょうど 300 秒は 1.0")

let mAtZero = AmbientRingLogic.chooseActive(pomoWork: nil, pomoRest: nil, nextMemoRemaining: 0)
check(mAtZero?.kind == .memo && nearD(mAtZero?.progress ?? -1, 0.0), "ちょうど 0 秒は 0.0")

check(
    AmbientRingLogic.chooseActive(pomoWork: nil, pomoRest: nil, nextMemoRemaining: 300.1) == nil,
    "300 秒超は nil"
)
check(
    AmbientRingLogic.chooseActive(pomoWork: nil, pomoRest: nil, nextMemoRemaining: -1) == nil,
    "負の残り時間は nil"
)

// カスタム nextMemoWindow
let mCustom = AmbientRingLogic.chooseActive(pomoWork: nil, pomoRest: nil, nextMemoRemaining: 30, nextMemoWindow: 60)
check(mCustom?.kind == .memo && nearD(mCustom?.progress ?? -1, 0.5), "カスタム window=60 で 30 秒は 0.5")
check(
    AmbientRingLogic.chooseActive(pomoWork: nil, pomoRest: nil, nextMemoRemaining: 30, nextMemoWindow: 0) == nil,
    "window<=0 は nil"
)

// クランプ・非有限値耐性
let wClamp = AmbientRingLogic.chooseActive(pomoWork: 1.4, pomoRest: nil, nextMemoRemaining: nil)
check(wClamp == .init(kind: .work, progress: 1.0), "pomoWork 1 超は 1.0 クランプ")
let wNanFallback = AmbientRingLogic.chooseActive(pomoWork: .nan, pomoRest: 0.3, nextMemoRemaining: nil)
check(wNanFallback == .init(kind: .rest, progress: 0.3), "pomoWork が NaN なら次優先へフォールバック")

print(failed == 0 ? "OK (\(passed) checks passed)" : "\(failed) failed / \(passed) passed")
exit(failed == 0 ? 0 : 1)
