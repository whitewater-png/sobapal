import Foundation
import CoreGraphics
// 入力欄のそばへ行く：純粋部分（TypeFollowLogic）とソースの見張り。tools/test_type_follow.sh から
var total = 0, failed = 0
func check(_ c: Bool, _ m: String, line: Int = #line) { total += 1; if !c { failed += 1; print("FAIL(\(line)): \(m)") } }
typealias L = TypeFollowLogic
let pet = CGSize(width: 120, height: 130)
let screen = CGRect(x: 0, y: 0, width: 1440, height: 875)           // visibleFrame（下に Dock・上にメニューバーの分を除いたもの）

// ---- 置き場所（キャレットあり：右下 → 右横 → 左下 → 左横／キャレットなし：欄の右横 → 左横 → なし） ----
let small = CGRect(x: 300, y: 400, width: 400, height: 24)
check(L.target(field: small, caret: nil, size: pet, visible: screen) == CGPoint(x: 716, y: 400), "キャレットなし右横：欄の右はし＋16、足もとは欄の下はし")
let nearRight = CGRect(x: 1000, y: 400, width: 400, height: 24)      // 右に 120+16 が入らない
check(L.target(field: nearRight, caret: nil, size: pet, visible: screen) == CGPoint(x: 1000 - 16 - 120, y: 400), "キャレットなし：右に入らなければ左横")
let wide = CGRect(x: 0, y: 100, width: 1440, height: 700)            // 窓いっぱいの本文欄
let caret = CGRect(x: 500, y: 600, width: 1, height: 18)
check(L.target(field: wide, caret: caret, size: pet, visible: screen) == CGPoint(x: 545, y: 600 - 24 - 130), "キャレットあり：まずキャレットの右下（右＋44・下 24）")
let caretLow = CGRect(x: 500, y: 100, width: 1, height: 18)          // 下端で右下に入らない
check(L.target(field: wide, caret: caretLow, size: pet, visible: screen) == CGPoint(x: 545, y: 100), "下端で右下に入らなければ、キャレットの右横（上寄せ）")
let caretRight = CGRect(x: 1350, y: 600, width: 1, height: 18)       // 右端で右に入らない
check(L.target(field: wide, caret: caretRight, size: pet, visible: screen) == CGPoint(x: 1350 - 44 - 120, y: 600 - 24 - 130), "右端で右に入らなければ、キャレットの左下")
let caretBottomRight = CGRect(x: 1350, y: 100, width: 1, height: 18) // 右下隅
check(L.target(field: wide, caret: caretBottomRight, size: pet, visible: screen) == CGPoint(x: 1350 - 44 - 120, y: 100), "右下隅ではキャレットの左横（上寄せ）")
check(L.target(field: wide, caret: nil, size: pet, visible: screen) == nil, "外に入らず、打つ位置も無ければ動かない")
let smallCaret = CGRect(x: 360, y: 402, width: 1, height: 18)        // 小さな入力欄でもキャレットがあればその右下
check(L.target(field: small, caret: smallCaret, size: pet, visible: screen) == CGPoint(x: 361 + 44, y: 402 - 24 - 130), "小さな欄でも打つ位置が分かればその右下")
let noRoom = CGRect(x: 0, y: 100, width: 200, height: 700)
let screenNarrow = CGRect(x: 0, y: 0, width: 200, height: 875)
check(L.target(field: noRoom, caret: CGRect(x: 80, y: 300, width: 1, height: 18), size: pet, visible: screenNarrow) == nil, "どこにも入らなければ nil")
// 高さを画面に収める
let high = CGRect(x: 300, y: 860, width: 300, height: 10)
check(L.target(field: high, caret: nil, size: pet, visible: screen)?.y == 875 - 130, "上にはみ出すなら画面の中へ下げる")
let low = CGRect(x: 300, y: -40, width: 300, height: 10)
check(L.target(field: low, caret: nil, size: pet, visible: CGRect(x: 0, y: 80, width: 1440, height: 795))?.y == 80, "Dock の分より下へは置かない")
check(L.target(field: CGRect(x: 0, y: 0, width: 0, height: 0), caret: nil, size: pet, visible: screen) == nil, "大きさ 0 の欄は使わない")
// 2 枚目の画面（左にある：x が負）
let leftScreen = CGRect(x: -1920, y: 0, width: 1920, height: 1050)
check(L.target(field: CGRect(x: -1500, y: 500, width: 300, height: 24), caret: nil, size: pet, visible: leftScreen) == CGPoint(x: -1184, y: 500), "左の画面（x が負）でも右横")
// キャレットの右下配置では、キャラの上端がキャレットの下端より下（文字や入力行に重ならない）
if let p = L.target(field: wide, caret: caret, size: pet, visible: screen) { check(p.y + pet.height <= caret.minY - L.caretBelowGap && p.x >= caret.maxX + L.caretRightGap, "キャレットの右下に余白を保って配置される") }

// ---- 座標の変換（主画面の高さで上下を返す）。PerchGeo.cocoa を使う ----
let axField = CGRect(x: 300, y: 200, width: 400, height: 24)          // AX：主画面の左上が原点・下向き
check(PerchGeo.cocoa(fromCG: axField, mainHeight: 900) == CGRect(x: 300, y: 676, width: 400, height: 24), "AX → Cocoa（y = 主画面の高さ − (y + 高さ)）")
check(PerchGeo.cocoa(fromCG: CGRect(x: 10, y: -300, width: 100, height: 20), mainHeight: 900).minY == 1180, "主画面の上にある画面（AX の y が負）")

// ---- 打つ位置の四角が使えるか ----
check(L.usableCaret(CGRect(x: 310, y: 402, width: 0, height: 18), field: small) != nil, "幅 0 の打つ位置は使う")
check(L.usableCaret(CGRect(x: 310, y: 402, width: 2, height: 0), field: small) == nil, "高さ 0 は使わない")
check(L.usableCaret(CGRect(x: 310, y: 402, width: 300, height: 18), field: small) == nil, "200pt より広いのは使わない（選んだ範囲など）")
check(L.usableCaret(CGRect(x: 0, y: 0, width: 1, height: 18), field: small) == nil, "欄から離れた四角（0,0 など）は使わない")
check(L.usableCaret(CGRect(x: CGFloat.infinity, y: 0, width: 1, height: 18), field: small) == nil, "有限でない四角は使わない")
check(L.usableCaret(nil, field: small) == nil, "無ければ nil")
check(L.usableCaret(CGRect(x: 730, y: 402, width: 1, height: 18), field: small) != nil, "欄を 40pt 広げた範囲の中なら使う")

// ---- 打つ位置の番号（ほかのアプリが返す数。落ちない） ----
check(L.caretIndex(location: 5, length: 3) == 8 && L.caretIndex(location: 0, length: 0) == 0, "範囲の終わり＝位置＋長さ")
check(L.caretIndex(location: -1, length: 0) == nil && L.caretIndex(location: 3, length: -2) == nil, "負の数（見つからない印など）は使わない")
check(L.caretIndex(location: Int.max, length: 1) == nil, "足して溢れる数は使わない（落ちない）")

// ---- 欄の種類 ----
check(L.eligible(role: "AXTextField", subrole: nil) && L.eligible(role: "AXTextArea", subrole: nil) && L.eligible(role: "AXComboBox", subrole: nil), "文字の欄は使う")
check(L.eligible(role: "AXTextField", subrole: "AXSearchField") && L.eligible(role: "AXGroup", subrole: "AXSearchField"), "検索欄（下位の役割）は使う")
check(!L.eligible(role: "AXTextField", subrole: "AXSecureTextField"), "パスワードの欄は使わない")
check(!L.eligible(role: "AXButton", subrole: nil) && !L.eligible(role: nil, subrole: nil), "ボタンや役割なしは使わない")

// ---- 動くか ----
check(!L.shouldMove(now: 10, lastMove: 9, sameField: false, current: .zero, target: CGPoint(x: 500, y: 0)), "前に動いてから 1.2 秒以内は動かない")
check(L.shouldMove(now: 10.25, lastMove: 9, sameField: false, current: .zero, target: CGPoint(x: 5, y: 0)), "1.2 秒たって、欄が変わったら動く（近くても）")
check(!L.shouldMove(now: 20, lastMove: 9, sameField: true, current: .zero, target: CGPoint(x: 90, y: 0)), "同じ欄で 90pt ちょうどは動かない")
check(L.shouldMove(now: 20, lastMove: 9, sameField: true, current: .zero, target: CGPoint(x: 91, y: 0)), "同じ欄で 90pt より離れたら動く")
check(L.sameField(small, small.offsetBy(dx: 1, dy: 0)) && !L.sameField(small, small.offsetBy(dx: 2, dy: 0)) && !L.sameField(nil, small), "同じ欄：1pt 以内")

// ---- 戻るか・保存する場所 ----
check(!L.shouldReturn(now: 129.9, lastTyped: 100, backOn: true), "29.9 秒は戻らない")
check(L.shouldReturn(now: 130, lastTyped: 100, backOn: true), "30 秒で戻る")
check(!L.shouldReturn(now: 999, lastTyped: 100, backOn: false), "戻るのを切ると戻らない")
check(L.stillPlaced(CGPoint(x: 101, y: 101), CGPoint(x: 100, y: 100)) && !L.stillPlaced(CGPoint(x: 103, y: 100), CGPoint(x: 100, y: 100)), "置いた場所のまま：2pt 以内")
let home = CGPoint(x: 1200, y: 0), placed = CGPoint(x: 716, y: 400)
check(L.saveOrigin(current: placed, home: home, placed: placed, flying: false) == home, "そばにいる間は、戻る先を保存する")
check(L.saveOrigin(current: CGPoint(x: 900, y: 200), home: home, placed: placed, flying: true) == home, "跳んでいる最中は、戻る先を保存する（途中の座標を保存しない）")
check(L.saveOrigin(current: CGPoint(x: 50, y: 50), home: home, placed: placed, flying: false) == CGPoint(x: 50, y: 50), "ほかの何かが動かしたら、いまの場所を保存する")
check(L.saveOrigin(current: CGPoint(x: 50, y: 50), home: nil, placed: nil, flying: false) == CGPoint(x: 50, y: 50), "そばにいなければ、いまの場所")

// ---- 打っているか（2 秒に 3 回） ----
var m = L.TypingMeter()
check(!m.feed(t: 0, count: 1000), "初回は基準を覚えるだけ")
check(!m.feed(t: 1, count: 1002), "1 秒で 2 回は、まだ打っていない（ショートカットなど）")
check(m.feed(t: 1.5, count: 1003), "2 秒のうちに合わせて 3 回で、打っている")
check(!m.feed(t: 3.6, count: 1003), "2 秒以上前の分は数えない")
check(!m.feed(t: 4, count: 5), "回数が戻った（ログアウトなど）ときは 0 として数える")
check(m.feed(t: 5, count: 9), "そこからまた数える（4 回）")
m.reset(); check(!m.feed(t: 6, count: 100), "reset のあとは初回と同じ")

// ---- 設定の説明 ----
check(TypeFollowText.detail(trusted: true) == TypeFollowText.base && TypeFollowText.detail(trusted: false).contains("いまは許可が無いので動きません"), "許可が無いときは、説明に一言足す")
check(TypeFollowText.base.contains("欄の中の文字は読みません") && TypeFollowText.base.contains("パスワード") && TypeFollowText.base.contains("「じっとしている」"), "説明に、読まないもの・パスワード欄・「じっとしている」では動かないことを書く")
let motionSrc = (try? String(contentsOfFile: srcDirPeek() + "/Motion.swift", encoding: .utf8)) ?? ""
check(motionSrc.contains("!app.typeFollow.holding") && motionSrc.contains("typeFollow.cancelFlight()"), "よける・歩く・画面を移る、が入力欄のそばの動きと書き合わない（休む・跳びを止める）")
let summonSrc = (try? String(contentsOfFile: srcDirPeek() + "/Summon.swift", encoding: .utf8)) ?? ""
check(summonSrc.contains("stopStroll()\n        typeFollow.cancelFlight()") && summonSrc.components(separatedBy: "typeFollow.cancelFlight()").count - 1 == 2,
      "呼ぶと、どの道でも（歩く・歩かずに置く・すでに近く）入力欄のそばへの跳びを止める")
func srcDirPeek() -> String { CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Sources" }

// ---- ソースの見張り：アクセシビリティで読む名前は許可リストの中だけ ----
let srcDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Sources"
let files = ((try? FileManager.default.contentsOfDirectory(atPath: srcDir)) ?? []).filter { $0.hasSuffix(".swift") }.sorted()
check(files.count > 20, "Sources を読めた（\(files.count) 本）")
var found = Set<String>(), apiHits: [String: Int] = [:]
let nameRx = try! NSRegularExpression(pattern: "\"(AX[A-Za-z]+)\"|kAX([A-Za-z]+?)(?:Attribute|ParameterizedAttribute|Role|Subrole)?\\b")
for f in files {
    let s = (try? String(contentsOfFile: srcDir + "/" + f, encoding: .utf8)) ?? ""
    for mm in nameRx.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
        for g in 1...2 { if let r = Range(mm.range(at: g), in: s) { found.insert(g == 1 ? String(s[r]) : "AX" + String(s[r])) } }
    }
    for api in ["AXUIElementCopyAttributeNames", "AXUIElementCopyMultipleAttributeValues", "AXUIElementCopyParameterizedAttributeNames", "AXObserver",
                "AXUIElementCopyParameterizedAttributeValue", "AXUIElementCopyAttributeValue", "AXUIElementSetAttributeValue", "AXUIElementPerformAction"] {
        apiHits[api, default: 0] += s.components(separatedBy: api).count - 1
    }
}
check(found.isSubset(of: L.axAllowed), "ソース全体の AX の名前が許可リストの中だけ（外れ: \(found.subtracting(L.axAllowed).sorted())）")
check(found.contains("AXBoundsForRange") && found.contains("AXSubrole"), "見張りが名前を拾えている（空の合格でない）")
check(!L.axAllowed.contains("AXValue") && !L.axAllowed.contains("AXSelectedText") && !L.axAllowed.contains("AXStringForRange"), "許可リストに、欄の中の文字を返す名前が無い")
for api in ["AXUIElementCopyAttributeNames", "AXUIElementCopyMultipleAttributeValues", "AXUIElementCopyParameterizedAttributeNames", "AXObserver", "AXUIElementSetAttributeValue", "AXUIElementPerformAction"] {
    check(apiHits[api] == 0, "\(api) を使わない（名前の一覧・まとめ読み・書き込み・操作）")
}
check(apiHits["AXUIElementCopyParameterizedAttributeValue"] == 1, "範囲を渡す読み取りは 1 か所だけ（打つ位置の四角）")
let tf = (try? String(contentsOfFile: srcDir + "/TypeFollow.swift", encoding: .utf8)) ?? ""
check(!tf.contains("AXIsProcessTrusted"), "この機能のファイルは、許可を調べる関数を直接呼ばない（ClockKeys.trusted を使う）")
check(tf.contains("IsSecureEventInputEnabled()") && tf.range(of: "IsSecureEventInputEnabled()")!.lowerBound < tf.range(of: "AXUIElementCreateSystemWide()")!.lowerBound,
      "入力が守られている最中かを、読む前に確かめる")
check(!tf.contains("testLog") && !tf.contains("print("), "入力欄の位置や種類を記録しない（testLog・print が無い）")

print(failed == 0 ? "OK test_type_follow \(total) 件" : "NG test_type_follow \(failed)/\(total) 件失敗")
exit(failed == 0 ? 0 : 1)
