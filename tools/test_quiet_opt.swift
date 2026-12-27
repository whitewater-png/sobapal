import Foundation
import CoreGraphics

// Sec G: 非表示中の裏タイマー休止 & Quiet 軽量化の純粋部分＋ソース確認
var total = 0, failed = 0
func check(_ cond: Bool, _ msg: String, line: Int = #line) {
    total += 1
    if !cond { failed += 1; print("FAIL(\(line)): \(msg)") }
}

// ---- 1. QuietPure.shouldScanWindows ----
check(!QuietPure.shouldScanWindows(frontChanged: true, tickIndex: 0, concealed: true),
      "非表示中（concealed=true）は frontChanged=true でもスキップ")
check(!QuietPure.shouldScanWindows(frontChanged: false, tickIndex: 0, concealed: true),
      "非表示中（concealed=true）は tickIndex=0 でもスキップ")
check(!QuietPure.shouldScanWindows(frontChanged: false, tickIndex: 3, concealed: true),
      "非表示中（concealed=true）は 3 回目でもスキップ")

check(QuietPure.shouldScanWindows(frontChanged: true, tickIndex: 1, concealed: false),
      "表示中で前面アプリ/Space が変わったら tickIndex=1 でも即時走査")
check(QuietPure.shouldScanWindows(frontChanged: true, tickIndex: 2, concealed: false),
      "表示中で前面アプリ/Space が変わったら tickIndex=2 でも即時走査")

// 変化がない間は everyN 回に 1 回（既定 everyN=3）
let pattern = (0..<7).map { QuietPure.shouldScanWindows(frontChanged: false, tickIndex: $0, concealed: false) }
check(pattern == [true, false, false, true, false, false, true],
      "前面変化なし・既定 everyN=3 は 0,3,6 のみ走査（実測: \(pattern)）")

// カスタム everyN と境界値（0 や負数でクラッシュしない）
check(QuietPure.shouldScanWindows(frontChanged: false, tickIndex: 4, concealed: false, everyN: 4),
      "everyN=4 で tickIndex=4 は走査")
check(!QuietPure.shouldScanWindows(frontChanged: false, tickIndex: 3, concealed: false, everyN: 4),
      "everyN=4 で tickIndex=3 はスキップ")
check(QuietPure.shouldScanWindows(frontChanged: false, tickIndex: 1, concealed: false, everyN: 1),
      "everyN=1 は毎回走査")
check(QuietPure.shouldScanWindows(frontChanged: false, tickIndex: 1, concealed: false, everyN: 0),
      "everyN=0 でもゼロ除算せず true")
check(QuietPure.shouldScanWindows(frontChanged: false, tickIndex: 2, concealed: false, everyN: -3),
      "everyN<0 でもゼロ除算せず true")

// シミュレーション：初回走査 → 2 回スキップ → 3 回目走査 → 途中でアプリ切替で即時走査
do {
    var frontDirty = true
    var windowTick = 0
    var scanned: [Bool] = []
    let dirtyEvents = [false, false, false, false, true, false, false, false]
    for ev in dirtyEvents {
        if ev { frontDirty = true }
        let s = QuietPure.shouldScanWindows(frontChanged: frontDirty, tickIndex: windowTick, concealed: false)
        scanned.append(s)
        if s { frontDirty = false; windowTick = 1 } else { windowTick &+= 1 }
    }
    check(scanned == [true, false, false, true, true, false, false, true],
          "4秒×3=12秒間引き＋前面変化で即時走査（実測: \(scanned)）")
}

// ---- 2. TypeFollowLogic.shouldSkipConcealed ----
check(TypeFollowLogic.shouldSkipConcealed(concealed: true, hasHome: false),
      "非表示かつ home==nil ならキーカウンタ取得をスキップ")
check(!TypeFollowLogic.shouldSkipConcealed(concealed: true, hasHome: true),
      "非表示でも home!=nil（入力欄のそばにいる）なら復帰判定を継続")
check(!TypeFollowLogic.shouldSkipConcealed(concealed: false, hasHome: false),
      "表示中（home==nil）はスキップしない")
check(!TypeFollowLogic.shouldSkipConcealed(concealed: false, hasHome: true),
      "表示中（home!=nil）はスキップしない")

// ---- 3. FxPure.shouldSkipTick5 ----
let noMarks = FxPure.Marks(exclaim: false, sweat: false)
check(FxPure.shouldSkipTick5(concealed: true, marks: noMarks, hasSeasonProp: false, musicSwaying: false),
      "非表示かつマーク・季節小物・音楽揺れすべて無しなら tick5 をスキップ")
check(!FxPure.shouldSkipTick5(concealed: false, marks: noMarks, hasSeasonProp: false, musicSwaying: false),
      "表示中はスキップしない")
check(!FxPure.shouldSkipTick5(concealed: true, marks: FxPure.Marks(exclaim: true, sweat: false), hasSeasonProp: false, musicSwaying: false),
      "非表示でも「！」マークが残っていれば消去のため通す")
check(!FxPure.shouldSkipTick5(concealed: true, marks: FxPure.Marks(exclaim: false, sweat: true), hasSeasonProp: false, musicSwaying: false),
      "非表示でも汗マークが残っていれば消去のため通す")
check(!FxPure.shouldSkipTick5(concealed: true, marks: noMarks, hasSeasonProp: true, musicSwaying: false),
      "非表示でも季節小物が残っていれば外すため通す")
check(!FxPure.shouldSkipTick5(concealed: true, marks: noMarks, hasSeasonProp: false, musicSwaying: true),
      "非表示でも音楽揺れ中なら停止のため通す")

// ---- 4. ソースコードの接続確認 ----
let srcDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Sources"
let quietSrc = (try? String(contentsOfFile: srcDir + "/Quiet.swift", encoding: .utf8)) ?? ""
check(quietSrc.contains("NSWorkspace.didActivateApplicationNotification"),
      "Quiet.swift が didActivateApplicationNotification を購読している")
check(quietSrc.contains("NSWorkspace.activeSpaceDidChangeNotification"),
      "Quiet.swift が activeSpaceDidChangeNotification を購読している")
check(quietSrc.contains("QuietPure.shouldScanWindows("),
      "Quiet.swift が QuietPure.shouldScanWindows を呼んでいる")
check(quietSrc.contains("lastFullscreen"),
      "Quiet.swift が lastFullscreen を使い回している")
check(quietSrc.contains("func refreshNow() { frontDirty = true; refresh() }"),
      "Quiet.swift の refreshNow() が frontDirty = true で即時走査する")

let tfSrc = (try? String(contentsOfFile: srcDir + "/TypeFollow.swift", encoding: .utf8)) ?? ""
check(tfSrc.contains("TypeFollowLogic.shouldSkipConcealed("),
      "TypeFollow.swift が shouldSkipConcealed を呼んでいる")

let fxSrc = (try? String(contentsOfFile: srcDir + "/Effects.swift", encoding: .utf8)) ?? ""
check(fxSrc.contains("FxPure.shouldSkipTick5("),
      "Effects.swift が shouldSkipTick5 を呼んでいる")

print(failed == 0 ? "OK test_quiet_opt \(total) 件" : "NG test_quiet_opt \(failed)/\(total) 件失敗")
exit(failed == 0 ? 0 : 1)
