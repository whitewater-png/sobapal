import AppKit

var failed = 0
func check(_ cond: Bool, _ msg: String) {
    if !cond {
        failed += 1
        print("FAIL: \(msg)")
    } else {
        print("ok: \(msg)")
    }
}

let t0 = Date(timeIntervalSince1970: 1_700_000_000)

// --- 1. parseKind
check(SessionDotsLogic.parseKind("work") == .some(.work), "parseKind: work")
check(SessionDotsLogic.parseKind("waiting") == .some(.waiting), "parseKind: waiting")
check(SessionDotsLogic.parseKind("done") == .some(.done), "parseKind: done")
check(SessionDotsLogic.parseKind("failed") == .some(.failed), "parseKind: failed")
check(SessionDotsLogic.parseKind("idle") == .some(nil), "parseKind: idle -> 削除")
check(SessionDotsLogic.parseKind("say") == nil, "parseKind: say は無視")
check(SessionDotsLogic.parseKind("unknown") == nil, "parseKind: 未知の種別は無視")

// --- 2. upsert（追加・更新・削除・既存情報保持）
var list: [SessionDotsLogic.Entry] = []
list = SessionDotsLogic.upsert(list, id: "cc-1", state: .work, label: "Claude Code：テスト", appBundleID: "com.apple.Terminal", now: t0)
check(list.count == 1 && list[0].id == "cc-1" && list[0].state == .work && list[0].label == "Claude Code：テスト" && list[0].appBundleID == "com.apple.Terminal", "upsert: 新規追加")

// label / appBundleID が nil の更新では既存の値を引き継ぐ
list = SessionDotsLogic.upsert(list, id: "cc-1", state: .done, label: nil, appBundleID: nil, now: t0.addingTimeInterval(10))
check(list.count == 1 && list[0].state == .done && list[0].label == "Claude Code：テスト" && list[0].appBundleID == "com.apple.Terminal" && list[0].updatedAt == t0.addingTimeInterval(10), "upsert: 既存更新で label/bundleID を保持")

// state == nil（idle）で削除
list = SessionDotsLogic.upsert(list, id: "cc-1", state: nil, label: nil, appBundleID: nil, now: t0.addingTimeInterval(20))
check(list.isEmpty, "upsert: state == nil で削除")

// 存在しない id の削除は安全に無視
list = SessionDotsLogic.upsert(list, id: "non-existent", state: nil, label: nil, appBundleID: nil, now: t0.addingTimeInterval(25))
check(list.isEmpty, "upsert: 存在しない id の削除は空のまま")

// --- 3. 優先度順（waiting > failed > work > done）と同優先度の新しい順
var prio: [SessionDotsLogic.Entry] = []
prio = SessionDotsLogic.upsert(prio, id: "s-done", state: .done, label: "done", appBundleID: nil, now: t0.addingTimeInterval(40))
prio = SessionDotsLogic.upsert(prio, id: "s-work-old", state: .work, label: "work old", appBundleID: nil, now: t0.addingTimeInterval(10))
prio = SessionDotsLogic.upsert(prio, id: "s-work-new", state: .work, label: "work new", appBundleID: nil, now: t0.addingTimeInterval(30))
prio = SessionDotsLogic.upsert(prio, id: "s-failed", state: .failed, label: "failed", appBundleID: nil, now: t0.addingTimeInterval(20))
prio = SessionDotsLogic.upsert(prio, id: "s-waiting-old", state: .waiting, label: "wait old", appBundleID: nil, now: t0.addingTimeInterval(5))
prio = SessionDotsLogic.upsert(prio, id: "s-waiting-new", state: .waiting, label: "wait new", appBundleID: nil, now: t0.addingTimeInterval(15))

let ids = prio.map(\.id)
check(
    ids == ["s-waiting-new", "s-waiting-old", "s-failed", "s-work-new", "s-work-old", "s-done"],
    "優先順: waiting(新→旧) > failed > work(新→旧) > done (\(ids))"
)

// --- 4. maxDots 上限（6 件）
var many: [SessionDotsLogic.Entry] = []
for i in 1...8 {
    many = SessionDotsLogic.upsert(many, id: "w-\(i)", state: .work, label: "work \(i)", appBundleID: nil, now: t0.addingTimeInterval(Double(i)))
}
check(many.count == SessionDotsLogic.maxDots, "maxDots: 最大 \(SessionDotsLogic.maxDots) 件で頭打ち (\(many.count))")
check(many.map(\.id) == ["w-8", "w-7", "w-6", "w-5", "w-4", "w-3"], "maxDots: 新しい 6 件が残る (\(many.map(\.id)))")

// 満杯でも優先度の高い waiting を入れると先頭に入り、最も古い work が押し出される
many = SessionDotsLogic.upsert(many, id: "urgent", state: .waiting, label: "urgent", appBundleID: nil, now: t0.addingTimeInterval(1))
check(many.count == SessionDotsLogic.maxDots && many.first?.id == "urgent" && !many.contains { $0.id == "w-3" }, "maxDots: 高優先度が入り低優先度の最古が落ちる")

// --- 5. prune（done / failed の 5 分後自動消去）
let pruneBase: [SessionDotsLogic.Entry] = [
    .init(id: "w", label: "w", state: .work, appBundleID: nil, updatedAt: t0),
    .init(id: "q", label: "q", state: .waiting, appBundleID: nil, updatedAt: t0),
    .init(id: "d-old", label: "d-old", state: .done, appBundleID: nil, updatedAt: t0),
    .init(id: "f-old", label: "f-old", state: .failed, appBundleID: nil, updatedAt: t0),
    .init(id: "d-fresh", label: "d-fresh", state: .done, appBundleID: nil, updatedAt: t0.addingTimeInterval(1)),
    .init(id: "f-fresh", label: "f-fresh", state: .failed, appBundleID: nil, updatedAt: t0.addingTimeInterval(10)),
]
let pruned = SessionDotsLogic.prune(pruneBase, now: t0.addingTimeInterval(SessionDotsLogic.doneRetention))
let prunedIds = pruned.map(\.id)
check(
    prunedIds == ["w", "q", "d-fresh", "f-fresh"],
    "prune: doneRetention(300秒) 経過した done/failed のみ削除し、work/waiting と未経過は残す (\(prunedIds))"
)

// clearFinished
let cleared = SessionDotsLogic.clearFinished(pruneBase)
check(cleared.map(\.id) == ["w", "q"], "clearFinished: done/failed のみ全消去")

// --- 6. labelForSession
check(SessionDotsLogic.labelForSession("cc-abc123", text: "") == "Claude Code", "labelForSession: cc- -> Claude Code")
check(SessionDotsLogic.labelForSession("cc-abc123", text: "ビルド完了") == "Claude Code：ビルド完了", "labelForSession: cc- + text")
check(SessionDotsLogic.labelForSession("hermes-42", text: "") == "Hermes", "labelForSession: hermes- -> Hermes")
check(SessionDotsLogic.labelForSession("drop-99", text: "") == "ファイル見張り", "labelForSession: drop- -> ファイル見張り")
check(SessionDotsLogic.labelForSession("drop:uuid", text: "export.mp4") == "ファイル見張り：export.mp4", "labelForSession: drop: + text")
check(SessionDotsLogic.labelForSession("file-123", text: "") == "ファイル見張り", "labelForSession: file- -> ファイル見張り")
check(SessionDotsLogic.labelForSession("run-77", text: "") == "コマンド", "labelForSession: run- -> コマンド")
check(SessionDotsLogic.labelForSession("pid-88-99", text: "") == "プロセス見張り", "labelForSession: pid- -> プロセス見張り")
check(SessionDotsLogic.labelForSession("auto:123", text: "") == "自動見張り", "labelForSession: auto: -> 自動見張り")
check(SessionDotsLogic.labelForSession("cli", text: "") == "作業", "labelForSession: cli -> 作業")
let longLabel = SessionDotsLogic.labelForSession("cc-1", text: String(repeating: "あ", count: 40))
check(longLabel.hasPrefix("Claude Code：") && longLabel.hasSuffix("…") && longLabel.count < 45, "labelForSession: 長い text は短く丸める (\(longLabel))")

// --- 7. panelSize & panelOrigin
check(SessionDotsLogic.panelSize(count: 0) == .zero, "panelSize: 0 件は .zero")
let sz1 = SessionDotsLogic.panelSize(count: 1)
let sz3 = SessionDotsLogic.panelSize(count: 3)
let sz6 = SessionDotsLogic.panelSize(count: 6)
let sz9 = SessionDotsLogic.panelSize(count: 9)
check(sz1.width > 0 && sz1.height > 0 && sz3.width > sz1.width && sz6.width > sz3.width, "panelSize: 件数に応じて幅が増える")
check(sz9 == sz6, "panelSize: maxDots を超えても 6 件ぶんと同じ大きさ")

let vis = CGRect(x: 0, y: 0, width: 1000, height: 800)
// 中央配置（キャラの頭頂のすぐ上）
let petMid = CGRect(x: 400, y: 300, width: 140, height: 150)
let oMid = SessionDotsLogic.panelOrigin(petFrame: petMid, panelSize: sz3, visibleFrame: vis)
check(abs(oMid.x - (petMid.midX - sz3.width / 2)) < 0.01 && abs(oMid.y - (petMid.minY + petMid.height * 0.82 + 4)) < 0.01, "panelOrigin: キャラ中央の頭頂すぐ上に配置 (\(oMid))")
let oCustom = SessionDotsLogic.panelOrigin(petFrame: petMid, panelSize: sz3, visibleFrame: vis, headTopY: 412)
check(abs(oCustom.y - 416) < 0.01, "panelOrigin: headTopY 指定時はそのすぐ上に配置 (\(oCustom))")

// 左端クランプ
let petLeft = CGRect(x: -20, y: 300, width: 40, height: 150)
let oLeft = SessionDotsLogic.panelOrigin(petFrame: petLeft, panelSize: sz6, visibleFrame: vis)
check(oLeft.x == vis.minX + SessionDotsLogic.edgeMargin, "panelOrigin: 左端で画面内に収める (\(oLeft))")

// 右端・上端クランプ
let petTopRight = CGRect(x: 960, y: 700, width: 100, height: 150)
let oTopRight = SessionDotsLogic.panelOrigin(petFrame: petTopRight, panelSize: sz6, visibleFrame: vis)
check(
    abs(oTopRight.x - (vis.maxX - sz6.width - SessionDotsLogic.edgeMargin)) < 0.01 &&
    abs(oTopRight.y - (vis.maxY - sz6.height - SessionDotsLogic.edgeMargin)) < 0.01,
    "panelOrigin: 右上端で画面内に収める (\(oTopRight))"
)

// 下端クランプ
let petBottom = CGRect(x: 400, y: -200, width: 100, height: 100)
let oBottom = SessionDotsLogic.panelOrigin(petFrame: petBottom, panelSize: sz1, visibleFrame: vis)
check(oBottom.y == vis.minY + SessionDotsLogic.edgeMargin, "panelOrigin: 下端で画面内に収める (\(oBottom))")

// --- 8. canShow & elapsedText
check(SessionDotsLogic.canShow(count: 1, concealed: false, quiet: false), "canShow: 通常表示")
check(!SessionDotsLogic.canShow(count: 0, concealed: false, quiet: false), "canShow: 0 件は隠す")
check(!SessionDotsLogic.canShow(count: 2, concealed: true, quiet: false), "canShow: concealed は隠す")
check(!SessionDotsLogic.canShow(count: 2, concealed: false, quiet: true), "canShow: quiet は隠す")

check(SessionDotsLogic.elapsedText(3) == "たった今", "elapsedText: 10秒未満")
check(SessionDotsLogic.elapsedText(45) == "45秒前", "elapsedText: 秒")
check(SessionDotsLogic.elapsedText(180) == "3分前", "elapsedText: 分")
check(SessionDotsLogic.elapsedText(7200) == "2時間前", "elapsedText: 時間")

print(failed == 0 ? "ALL OK" : "FAILED \(failed)")
exit(failed == 0 ? 0 : 1)
