// perf レーンの純粋部分の試験（tools/test_perf.sh から実行）
import Foundation

var failed = 0, total = 0
func check(_ c: Bool, _ m: String, line: Int = #line) { total += 1; if !c { failed += 1; print("FAIL(\(line)): \(m)") } }

// ---- 案 6 電池のときも省エネ ----
check(MotionPure.ecoActive(setting: true, lowPower: false, thermalHigh: false, onBattery: true, batterySetting: true), "電池で、電池設定オンなら省エネ")
check(!MotionPure.ecoActive(setting: true, lowPower: false, thermalHigh: false, onBattery: true, batterySetting: false), "電池でも、電池設定オフなら省エネにしない")
check(!MotionPure.ecoActive(setting: true, lowPower: false, thermalHigh: false, onBattery: false, batterySetting: true), "電源につながっていれば省エネにしない")
check(!MotionPure.ecoActive(setting: false, lowPower: true, thermalHigh: true, onBattery: true, batterySetting: true), "省エネ（自動）がオフなら、電池でも低電力でも省エネにしない")
check(MotionPure.ecoActive(setting: true, lowPower: true, thermalHigh: false, onBattery: false, batterySetting: false), "低電力モードは今まで通り")
check(MotionPure.ecoActive(setting: true, lowPower: false, thermalHigh: true, onBattery: false, batterySetting: false), "高温は今まで通り")
check(MotionPure.ecoActive(setting: true, lowPower: true, thermalHigh: false), "引数を省くと今までの呼び方と同じ（低電力）")
check(!MotionPure.ecoActive(setting: true, lowPower: false, thermalHigh: false), "引数を省くと電池は見ない")
check(PowerPure.onBattery(providingType: "Battery Power"), "Battery Power は電池")
check(!PowerPure.onBattery(providingType: "AC Power"), "AC Power は電池ではない")
check(!PowerPure.onBattery(providingType: "UPS Power"), "UPS Power は電池ではない扱い")
check(!PowerPure.onBattery(providingType: nil), "取れなかったときは電源につながっている扱い")
check(!PowerPure.onBattery(providingType: "battery power") && !PowerPure.onBattery(providingType: ""), "知らない文字列は電源扱い")
// 描く回数の値は変えない
check(MotionPure.fps(active: false, eco: false) == 20 && MotionPure.fps(active: false, eco: true) == 15
      && MotionPure.fps(active: true, eco: false) == 60 && MotionPure.fps(active: true, eco: true) == 30, "描く回数 20/15/60/30 のまま")

print(failed == 0 ? "OK test_perf \(total) 件" : "NG test_perf \(failed)/\(total) 件失敗")
exit(failed == 0 ? 0 : 1)
