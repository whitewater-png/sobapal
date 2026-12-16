// 手で 1 回だけ本物の Open-Meteo に「東京」を問い合わせ、読み取れることを確かめる（試験では使わない）
// bash --noprofile tools/weather_once.sh
import Foundation
var out: String?? = .none
WeatherService.fetch(place: "東京") { s in out = .some(s); CFRunLoopStop(CFRunLoopGetMain()) }
DispatchQueue.main.asyncAfter(deadline: .now() + 8) { CFRunLoopStop(CFRunLoopGetMain()) }
CFRunLoopRun()
switch out {
case .some(.some(let s)): print("OK 天気:", s); exit(0)
case .some(.none): print("NG 取得できなかった（失敗・5 秒で諦め）"); exit(1)
case .none: print("NG 8 秒たっても返らない"); exit(2)
}
