// 案 20 朝のひとこと：天気（既定オフ）。Open-Meteo（https://open-meteo.com ・キー不要）へ、地名だけを送る
// ネットに送るのはこのファイルの 2 か所（地名 → 緯度経度、緯度経度 → 今日の天気）だけ
import Foundation

// PURE-BEGIN 純粋な部分（URL・答えの読み取り・日本語の文）
enum WeatherLogic {
    static let credit = "天気: Open-Meteo.com（CC BY 4.0）"
    static let sendNotice = "地名を天気のサービスに送ります"
    static let placeLimit = 40, maxResponse = 100_000

    /// 地名 → 緯度経度の問い合わせ。送るのは地名（name）と、件数・言語・形式だけ
    static func geocodeURL(place: String) -> URL? {
        let p = Lines.clean(place, limit: 1000)
        guard !p.isEmpty, p.count <= placeLimit else { return nil }
        var c = URLComponents()
        c.scheme = "https"; c.host = "geocoding-api.open-meteo.com"; c.path = "/v1/search"
        c.queryItems = [URLQueryItem(name: "name", value: p), URLQueryItem(name: "count", value: "1"),
                        URLQueryItem(name: "language", value: "ja"), URLQueryItem(name: "format", value: "json")]
        return c.url
    }

    /// 問い合わせる地名の候補（順に試す）。この問い合わせ先は「東京」「福岡」だけでは見つからない・別の土地に当たることがあるので、
    /// 日本語の地名には「市」「都」を付けた形を先に試す。市・区・町・村・都・道・府・県で終わっていればそのまま
    static func placeCandidates(_ place: String) -> [String] {
        let p = Lines.clean(place, limit: 1000)
        guard !p.isEmpty else { return [] }
        let japanese = p.unicodeScalars.allSatisfy { (0x3040...0x30FF).contains($0.value) || (0x4E00...0x9FFF).contains($0.value) }
        guard japanese, let last = p.last, !"市区町村都道府県".contains(last) else { return [p] }
        return [p + "市", p + "都", p]
    }

    /// 緯度経度 → 今日の天気コードと最高気温
    static func forecastURL(lat: Double, lon: Double) -> URL? {
        guard (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
        var c = URLComponents()
        c.scheme = "https"; c.host = "api.open-meteo.com"; c.path = "/v1/forecast"
        c.queryItems = [URLQueryItem(name: "latitude", value: String(format: "%.4f", lat)), URLQueryItem(name: "longitude", value: String(format: "%.4f", lon)),
                        URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max"),
                        URLQueryItem(name: "timezone", value: "auto"), URLQueryItem(name: "forecast_days", value: "1")]
        return c.url
    }

    static func parseGeocode(_ data: Data) -> (lat: Double, lon: Double)? {
        guard data.count <= maxResponse, let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let r = (o["results"] as? [Any])?.first as? [String: Any],
              let lat = (r["latitude"] as? NSNumber)?.doubleValue, let lon = (r["longitude"] as? NSNumber)?.doubleValue,
              (-90...90).contains(lat), (-180...180).contains(lon) else { return nil }
        return (lat, lon)
    }

    static func parseForecast(_ data: Data) -> (code: Int, max: Double)? {
        guard data.count <= maxResponse, let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let d = o["daily"] as? [String: Any],
              let code = ((d["weather_code"] as? [Any])?.first as? NSNumber)?.intValue,
              let mx = ((d["temperature_2m_max"] as? [Any])?.first as? NSNumber)?.doubleValue else { return nil }
        return (code, mx)
    }

    /// WMO の天気コード → やさしい日本語（知らないコードは空）
    static func codeJa(_ code: Int) -> String {
        switch code {
        case 0: return "晴れ"
        case 1: return "おおむね晴れ"
        case 2: return "晴れ時々くもり"
        case 3: return "くもり"
        case 45, 48: return "霧"
        case 51, 53, 55: return "霧雨"
        case 56, 57: return "冷たい霧雨"
        case 61: return "小雨"
        case 63: return "雨"
        case 65: return "強い雨"
        case 66, 67: return "冷たい雨"
        case 71: return "小雪"
        case 73: return "雪"
        case 75, 77: return "大雪"
        case 80, 81: return "にわか雨"
        case 82: return "強いにわか雨"
        case 85, 86: return "にわか雪"
        case 95: return "雷雨"
        case 96, 99: return "雷雨（ひょうをともなう）"
        default: return ""
        }
    }

    /// 例「晴れ、最高気温は 12 度」（吹き出しでは「今日の天気は晴れ、最高気温は 12 度です。」。氷点下は「マイナス 3 度」）。コードが分からない・気温が変なときは nil（天気なし）
    static func text(code: Int, max: Double) -> String? {
        let ja = codeJa(code)
        guard !ja.isEmpty, max.isFinite, (-80...60).contains(max) else { return nil }
        let n = Int(max.rounded())
        return "\(ja)、最高気温は \(n < 0 ? "マイナス \(-n)" : "\(n)") 度"
    }
}
// PURE-END

/// 実際に問い合わせる部分。fetch は **メインスレッドから呼ぶ**。completion はメインスレッドで必ず 1 回だけ。
/// 5 秒で諦めて nil。諦めたあとは、動いている通信を取り消し、次の地名候補や予報の問い合わせは始めない
enum WeatherService {
    static let timeout: TimeInterval = 5
    /// 1 回の問い合わせ。done はメインスレッドで呼ぶ。戻り値は取り消し。試験では差し替えて本物に送らない
    typealias Transport = (URL, @escaping (Data?) -> Void) -> (() -> Void)

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral               // cookie も保存しない
        c.timeoutIntervalForRequest = timeout; c.timeoutIntervalForResource = timeout
        c.httpCookieStorage = nil; c.urlCache = nil
        return URLSession(configuration: c)
    }()

    static var transport: Transport = { url, done in
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: timeout)
        r.httpShouldHandleCookies = false
        let task = session.dataTask(with: r) { data, resp, _ in
            let ok = (resp as? HTTPURLResponse)?.statusCode == 200 && (data?.count ?? Int.max) <= WeatherLogic.maxResponse
            DispatchQueue.main.async { done(ok ? data : nil) }
        }
        task.resume()
        return { task.cancel() }
    }

    static func fetch(place: String, timeout: TimeInterval = WeatherService.timeout, transport: Transport? = nil, completion: @escaping (String?) -> Void) {
        let send = transport ?? Self.transport
        var finished = false
        var cancel: (() -> Void)?
        func finish(_ s: String?) { guard !finished else { return }; finished = true; cancel?(); cancel = nil; completion(s) }
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { finish(nil) }
        func request(_ url: URL, _ next: @escaping (Data?) -> Void) {
            guard !finished else { return }
            cancel = send(url) { data in guard !finished else { return }; next(data) }
        }
        // 地名の候補を順に（見つかった時点で止める）。全体で timeout 秒
        func lookup(_ rest: [String]) {
            guard !finished else { return }
            guard let name = rest.first, let gu = WeatherLogic.geocodeURL(place: name) else { finish(nil); return }
            request(gu) { data in
                guard let data, let ll = WeatherLogic.parseGeocode(data) else { lookup(Array(rest.dropFirst())); return }
                guard let fu = WeatherLogic.forecastURL(lat: ll.lat, lon: ll.lon) else { finish(nil); return }
                request(fu) { data in
                    guard let data, let w = WeatherLogic.parseForecast(data) else { finish(nil); return }
                    finish(WeatherLogic.text(code: w.code, max: w.max))
                }
            }
        }
        lookup(WeatherLogic.placeCandidates(place))
    }
}
