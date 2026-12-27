import Foundation
import CoreGraphics

var ok = 0, ng = 0
func check(_ title: String, _ cond: Bool) {
    if cond {
        ok += 1
        print("OK \(title)")
    } else {
        ng += 1
        print("NG \(title)")
    }
}

let now = Date(timeIntervalSince1970: 1_800_000_000)
var seq = 0
func nextID() -> String {
    seq += 1
    return "p\(seq)"
}

// 1. add 基本
let r1 = PocketLogic.add([], paths: ["/tmp/a.mp4", "/tmp/b.png"], now: now, idGen: nextID)
check("add: 2件追加できる", r1.items.count == 2 && r1.added == 2 && r1.skippedFull == 0)
check("add: 順序・パス・id・時刻が保持される",
      r1.items[0] == PocketLogic.Item(id: "p1", path: "/tmp/a.mp4", addedAt: now) &&
      r1.items[1] == PocketLogic.Item(id: "p2", path: "/tmp/b.png", addedAt: now))

// 2. 重複・空パス
let r2 = PocketLogic.add(r1.items, paths: ["", "   \n\t ", "/tmp/a.mp4", "/tmp/c.txt", "/tmp/c.txt"], now: now, idGen: nextID)
check("add: 空パスと重複パスをスキップし新規のみ追加", r2.items.count == 3 && r2.added == 1 && r2.skippedFull == 0)
check("add: 新規パスが末尾に追加される", r2.items.last?.path == "/tmp/c.txt")

// 3. 上限 (maxItems == 10)
check("maxItems は 10", PocketLogic.maxItems == 10)
let morePaths = (1...12).map { "/tmp/file_\($0).mov" }
let r3 = PocketLogic.add(r2.items, paths: morePaths, now: now, idGen: nextID)
check("add: 上限10件まで追加し超過分は skippedFull",
      r3.items.count == 10 && r3.added == 7 && r3.skippedFull == 5)

let rFull = PocketLogic.add(r3.items, paths: ["/tmp/a.mp4", "/tmp/overflow1.mov", "/tmp/overflow2.mov"], now: now, idGen: nextID)
check("add: 満杯時は重複をスキップし新規のみ skippedFull",
      rFull.items.count == 10 && rFull.added == 0 && rFull.skippedFull == 2)

// 4. remove
let removed = PocketLogic.remove(r3.items, id: "p2")
check("remove: 指定IDのみ削除され他は順序維持",
      removed.count == 9 && !removed.contains(where: { $0.id == "p2" }) && removed.first?.id == "p1")
let removedMissing = PocketLogic.remove(removed, id: "no-such-id")
check("remove: 存在しないIDは何も変えない", removedMissing == removed)
let reAdded = PocketLogic.add(removed, paths: ["/tmp/b.png"], now: now, idGen: nextID)
check("remove: 削除後は同じパスを上限内で再追加できる", reAdded.items.count == 10 && reAdded.added == 1)

// 5. pruneMissing
let existingSet: Set<String> = ["/tmp/a.mp4", "/tmp/c.txt", "/tmp/file_1.mov"]
let pruned = PocketLogic.pruneMissing(r3.items) { existingSet.contains($0) }
check("pruneMissing: 存在するパスのみ残る",
      pruned.map(\.path) == ["/tmp/a.mp4", "/tmp/c.txt", "/tmp/file_1.mov"])
let prunedAll = PocketLogic.pruneMissing(r3.items) { _ in false }
check("pruneMissing: 全件消滅なら空", prunedAll.isEmpty)

// 6. displayName
check("displayName: 短いファイル名はそのまま",
      PocketLogic.displayName(path: "/Users/ryo/Movies/clip01.mp4", limit: 22) == "clip01.mp4")
check("displayName: 末尾スラッシュのフォルダ名も取得できる",
      PocketLogic.displayName(path: "/Users/ryo/Movies/Export/", limit: 22) == "Export")
let exact22 = String(repeating: "a", count: 18) + ".mp4"
check("displayName: ちょうど上限文字数は省略しない",
      PocketLogic.displayName(path: "/tmp/" + exact22, limit: 22) == exact22)
let longName = "/Users/ryo/Movies/GMEC_interview_2026_final_cut_v3.mp4"
let dispLong = PocketLogic.displayName(path: longName, limit: 22)
check("displayName: 長い名前は上限22字で省略し拡張子側を残す",
      dispLong.count == 22 && dispLong.contains("…") && dispLong.hasSuffix(".mp4"))
check("displayName: 制御文字を除去する",
      PocketLogic.displayName(path: "/tmp/a\nb\tc.txt", limit: 22) == "abc.txt")
check("displayName: limit=1 は …", PocketLogic.displayName(path: "/tmp/abcdef.txt", limit: 1) == "…")
check("displayName: limit=0 は空文字", PocketLogic.displayName(path: "/tmp/abcdef.txt", limit: 0) == "")

// 7. badgeText
check("badgeText: 3件", PocketLogic.badgeText(count: 3) == "ポケット (3)")
check("badgeText: 0件", PocketLogic.badgeText(count: 0) == "ポケット (0)")
check("badgeText: 負数は0扱い", PocketLogic.badgeText(count: -2) == "ポケット (0)")

// 8. panelOrigin
let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
let panelSize = CGSize(width: 256, height: 180)

// キャラが左寄り → 右横に配置
let petLeft = CGRect(x: 100, y: 300, width: 140, height: 150)
let oRight = PocketLogic.panelOrigin(petFrame: petLeft, panelSize: panelSize, visibleFrame: screen)
check("panelOrigin: 余裕があればキャラの右側",
      oRight.x >= petLeft.maxX && oRight.x + panelSize.width <= screen.maxX &&
      oRight.y >= screen.minY && oRight.y + panelSize.height <= screen.maxY)

// キャラが右端 → 左側に配置
let petRight = CGRect(x: 1280, y: 300, width: 140, height: 150)
let oLeft = PocketLogic.panelOrigin(petFrame: petRight, panelSize: panelSize, visibleFrame: screen)
check("panelOrigin: 右端に収まらなければキャラの左側",
      oLeft.x + panelSize.width <= petRight.minX && oLeft.x >= screen.minX &&
      oLeft.y >= screen.minY && oLeft.y + panelSize.height <= screen.maxY)

// 画面が狭く左右どちらも入らない → 上に配置
let narrowScreen = CGRect(x: 0, y: 0, width: 320, height: 600)
let petCenterLow = CGRect(x: 90, y: 100, width: 140, height: 150)
let oAbove = PocketLogic.panelOrigin(petFrame: petCenterLow, panelSize: panelSize, visibleFrame: narrowScreen)
check("panelOrigin: 左右に収まらなければキャラの上",
      oAbove.y >= petCenterLow.maxY && oAbove.y + panelSize.height <= narrowScreen.maxY &&
      oAbove.x >= narrowScreen.minX && oAbove.x + panelSize.width <= narrowScreen.maxX)

// 上も狭ければ下へ配置
let petCenterHigh = CGRect(x: 90, y: 420, width: 140, height: 150)
let oBelow = PocketLogic.panelOrigin(petFrame: petCenterHigh, panelSize: panelSize, visibleFrame: narrowScreen)
check("panelOrigin: 左右も上も収まらなければキャラの下",
      oBelow.y + panelSize.height <= petCenterHigh.minY && oBelow.y >= narrowScreen.minY &&
      oBelow.x >= narrowScreen.minX && oBelow.x + panelSize.width <= narrowScreen.maxX)

// 下端付近でも画面内にクランプ
let petBottom = CGRect(x: 100, y: 0, width: 140, height: 150)
let oClampY = PocketLogic.panelOrigin(petFrame: petBottom, panelSize: panelSize, visibleFrame: screen)
check("panelOrigin: 画面下端からはみ出さない",
      oClampY.y >= screen.minY && oClampY.y + panelSize.height <= screen.maxY)

// 9. Codable 往復
let encoded = try! JSONEncoder().encode(r1.items)
let decoded = try! JSONDecoder().decode([PocketLogic.Item].self, from: encoded)
check("Item: Codable 往復一致", decoded == r1.items)

print("RESULT: ok=\(ok) ng=\(ng)")
exit(ng == 0 ? 0 : 1)
