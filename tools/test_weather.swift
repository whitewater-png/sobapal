// WeatherService の流れの試験（通信は差し替えた偽物。本物には送らない）。 bash tools/test_weather.sh
import Foundation
var ok = 0, ng = 0
func check(_ t: String, _ c: Bool, _ d: String = "") { if c { ok += 1; print("OK \(t)") } else { ng += 1; print("NG \(t) \(d)") } }
func spin(_ s: Double) { let end = Date().addingTimeInterval(s); while Date() < end { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01)) } }

let geoOK = Data(#"{"results":[{"latitude":35.6895,"longitude":139.69171}]}"#.utf8)
let geoNone = Data(#"{"generationtime_ms":0.1}"#.utf8)
let fc = Data(#"{"daily":{"time":["2026-12-16"],"weather_code":[0],"temperature_2m_max":[12.3]}}"#.utf8)

/// 偽の通信：呼ばれた URL を記録し、answers の順に答える（nil なら答えない＝止まったまま）。取り消された回数も数える
final class Fake {
    var urls: [URL] = []
    var cancels = 0
    var pending: [(Data?) -> Void] = []
    var answers: [Data??]            // .none → 答えない／.some(nil) → 失敗／.some(data)
    init(_ a: [Data??]) { answers = a }
    func transport() -> WeatherService.Transport {
        return { [self] url, done in
            urls.append(url)
            let i = urls.count - 1
            if i < answers.count, let a = answers[i] { DispatchQueue.main.async { done(a) } } else { pending.append(done) }
            return { [self] in cancels += 1 }
        }
    }
}
func run(_ place: String, _ fake: Fake, timeout: Double = 1, wait: Double = 0.4) -> (result: String??, calls: Int) {
    var result: String?? = .none
    var calls = 0
    WeatherService.fetch(place: place, timeout: timeout, transport: fake.transport()) { s in calls += 1; result = .some(s) }
    spin(wait)
    return (result, calls)
}

// 1) ふつうの流れ：「東京」→ 東京市（なし）→ 東京都（あり）→ 予報
do {
    let f = Fake([.some(geoNone), .some(geoOK), .some(fc)])
    let r = run("東京", f)
    check("東京：結果は「晴れ、最高気温は 12 度」で 1 回だけ返る", r.result == .some("晴れ、最高気温は 12 度") && r.calls == 1, "\(String(describing: r.result)) \(r.calls)")
    check("東京：問い合わせは 3 回（市→都→予報）", f.urls.count == 3, "\(f.urls)")
    let names = f.urls.prefix(2).map { URLComponents(url: $0, resolvingAgainstBaseURL: false)!.queryItems!.first { $0.name == "name" }!.value! }
    check("東京：送った地名は 東京市・東京都 の順", names == ["東京市", "東京都"], "\(names)")
    check("東京：送り先は 2 つのホストだけ", Set(f.urls.map { $0.host! }) == ["geocoding-api.open-meteo.com", "api.open-meteo.com"])
}
// 2) どの候補も見つからない → nil（1 回）、予報は聞かない
do {
    let f = Fake([.some(geoNone), .some(geoNone), .some(geoNone)])
    let r = run("東京", f)
    check("見つからない：天気なし（nil）を 1 回返す", r.result == .some(nil) && r.calls == 1)
    check("見つからない：問い合わせは地名の 3 回だけ（予報は聞かない）", f.urls.count == 3 && f.urls.allSatisfy { $0.host == "geocoding-api.open-meteo.com" })
}
// 3) 通信が止まったまま → 時間で諦めて nil を 1 回。動いていた通信は取り消す
do {
    let f = Fake([.none])
    let r = run("東京", f, timeout: 0.3, wait: 0.7)
    check("止まったまま：時間で諦めて nil を 1 回返す", r.result == .some(nil) && r.calls == 1, "\(String(describing: r.result)) \(r.calls)")
    check("止まったまま：動いていた通信を取り消した", f.cancels >= 1, "cancels=\(f.cancels)")
    // 諦めたあとに遅れて答えが来ても、次の問い合わせを始めない・もう一度返さない（査読 A8）
    let before = f.urls.count
    f.pending.forEach { $0(geoNone) }
    spin(0.2)
    check("諦めたあとに遅れた答えが来ても、次の候補を問い合わせない", f.urls.count == before && r.calls == 1, "urls \(before)→\(f.urls.count)")
}
// 4) 地名の途中で時間切れ（2 番目の候補の答えが遅い）
do {
    let f = Fake([.some(geoNone), .none])
    let r = run("東京", f, timeout: 0.3, wait: 0.7)
    check("2 番目で止まる：nil を 1 回、3 回目は問い合わせない", r.result == .some(nil) && r.calls == 1 && f.urls.count == 2, "calls \(r.calls) urls \(f.urls.count)")
    f.pending.forEach { $0(geoOK) }
    spin(0.2)
    check("2 番目で止まる：諦めたあとに答えが来ても、予報を問い合わせない", f.urls.count == 2)
}
// 5) 地名が空・長すぎる → 何も送らず nil
do {
    let f = Fake([])
    let r = run("  ", f)
    check("地名が空：何も送らず nil", r.result == .some(nil) && f.urls.isEmpty)
    let f2 = Fake([])
    let r2 = run(String(repeating: "あ", count: 60), f2)
    check("地名が長すぎる：何も送らず nil", r2.result == .some(nil) && f2.urls.isEmpty)
}
// 6) 予報が失敗 → nil
do {
    let f = Fake([.some(geoOK), .some(nil)])
    let r = run("Tokyo", f)
    check("予報が失敗：nil を 1 回", r.result == .some(nil) && r.calls == 1 && f.urls.count == 2)
}
print("\(ok) 件 OK / \(ng) 件 NG")
exit(ng == 0 ? 0 : 1)
