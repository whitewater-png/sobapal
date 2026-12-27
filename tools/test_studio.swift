// Studio のテスト：設定の仕様・リセット・実 UI のオフスクリーン描画（ライト/ダーク）
import AppKit
import SwiftUI

var failed = 0
func check(_ c: Bool, _ m: String) { if !c { failed += 1; print("FAIL: \(m)") } else { print("ok: \(m)") } }

// 1 キーと既定値・範囲（BRIEF の共通契約）
let d: [String: Any] = StudioPrefs.defaultValues
check(d.count >= 19, "新規キー 19 個以上（30 案の追加分を含む） (\(d.count))")
check(d["keyCount"] as? Bool == true && d["typingQuiet"] as? Bool == true, "既定値 keyCount/typingQuiet（案 13）")
for k in ["petEcoBattery", "petIdlePause"] { check(d[k] as? Bool == true && StudioPrefs.kind(k) != nil, "perf レーンの新規キー \(k) が既定値 true で入っている") }   // 個数でなく名前で見る（他レーンの分が増えても動く）
check(d["petScale"] as? Double == 1 && d["petTop"] as? Bool == true && d["petEco"] as? Bool == true, "既定値 scale/top/eco")
check(d["bubbleSeconds"] as? Double == 6 && d["bubbleFont"] as? Double == 14 && d["workMinutes"] as? Int == 25 && d["restMinutes"] as? Int == 5, "既定値 bubble/work/rest")
check(StudioPrefs.clamp("petScale", 5.0) as? Double == 1.8 && StudioPrefs.clamp("petOpacity", 0.0) as? Double == 0.25, "clamp double")
check(StudioPrefs.clamp("workMinutes", 500) as? Int == 90 && StudioPrefs.clamp("restMinutes", 0) as? Int == 1 && StudioPrefs.clamp("petMood", 9) as? Int == 5, "clamp int")
check(StudioPrefs.moodNames.count == 6 && StudioPrefs.moodNames[0] == "いつも通り" && StudioPrefs.moodNames[5] == "無口", "気質名")
check(StudioPrefs.walkSpeedSteps.count == 5 && StudioPrefs.walkSpeedLevel(for: 1.0) == 2 && StudioPrefs.walkSpeedLevel(for: 0.5) == 0 && StudioPrefs.walkSpeedLevel(for: 2.0) == 4, "歩く速さ 5 段階")
check(StudioPrefs.walkSpeedLevel(for: 1.35) == 3 && StudioPrefs.walkSpeedValue(forLevel: 0) == 0.5 && StudioPrefs.walkSpeedValue(forLevel: 4) == 2.0, "歩く速さの丸め・変換")

// 2 リセットは新規キーだけ
let suite = "deskpet.studio.test.\(getpid())"
let u = UserDefaults(suiteName: suite)!
u.set(2.0, forKey: "walkSpeed"); u.set("みけ", forKey: "petName"); u.set("keep", forKey: "chatModel"); u.set(true, forKey: "perch"); u.set("a.webp", forKey: "character")
u.set(["abc123"], forKey: "launcherApproved"); u.set("old", forKey: "launcherApprovedHash")      // F3：スクリプトの許可の記録
u.set(["def456"], forKey: "clockApproved")                                                       // クロックアクションから許可したコマンドの記録（S-15）
StudioPrefs.reset(u)
check(u.object(forKey: "walkSpeed") == nil && u.object(forKey: "petName") == nil, "リセットで新規キーが消える")
check(u.object(forKey: "launcherApproved") == nil && u.object(forKey: "launcherApprovedHash") == nil, "リセットでスクリプトの許可の記録も消える（また 1 本ずつ確認する。F3）")
check(u.object(forKey: "clockApproved") == nil, "リセットでクロックアクションの許可の記録も消える（また 1 本ずつ確認する。S-15）")
check(u.string(forKey: "chatModel") == "keep" && u.bool(forKey: "perch") && u.string(forKey: "character") == "a.webp", "既存キーは保持")
u.removePersistentDomain(forName: suite)

// 3 オフスクリーン描画
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : NSTemporaryDirectory()
if CommandLine.arguments.count > 2 { Studio.sheetOverride = URL(fileURLWithPath: CommandLine.arguments[2]) }
func stats(_ img: NSImage) -> (mean: Double, spread: Double)? {
    guard let t = img.tiffRepresentation, let r = NSBitmapImageRep(data: t) else { return nil }
    var sum = 0.0, sq = 0.0, n = 0.0
    for y in stride(from: 0, to: r.pixelsHigh, by: 7) { for x in stride(from: 0, to: r.pixelsWide, by: 7) {
        guard let c = r.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
        let l = Double(c.redComponent + c.greenComponent + c.blueComponent) / 3
        sum += l; sq += l * l; n += 1 } }
    let m = sum / n
    return (m, (sq / n - m * m).squareRoot())
}
var means: [String: Double] = [:]
for page in StudioPage.allCases {
    for dark in [false, true] {
        let name = "studio_\(page.rawValue)_\(dark ? "dark" : "light")"
        guard let img = Studio.render(page: page, dark: dark, size: CGSize(width: 780, height: 560)) else { check(false, "\(name) 描画"); continue }
        let s = stats(img)
        check(img.size.width == 780 && (s?.spread ?? 0) > 0.03, "\(name) 描画できて単色でない (spread \(String(format: "%.3f", s?.spread ?? 0)))")
        means[name] = s?.mean
        check(Studio.writePNG(img, to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png")), "\(name) PNG 保存")
    }
}
for page in StudioPage.allCases {
    let l = means["studio_\(page.rawValue)_light"] ?? 0, k = means["studio_\(page.rawValue)_dark"] ?? 1
    check(l - k > 0.25, "\(page.rawValue) ライトはダークより明るい (\(String(format: "%.2f", l)) vs \(String(format: "%.2f", k)))")
}
print(failed == 0 ? "ALL PASS" : "\(failed) FAILED")
exit(failed == 0 ? 0 : 1)
