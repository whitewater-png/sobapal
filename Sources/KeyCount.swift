// 案 13 打った回数を数えて応援。キーを押した「回数」だけを数える（何を打ったかは読まない）。
// CGEventSource.counterForEventType は、ログインしてからのキー押下の回数を返すだけの読み取り（入力監視には切り替えない）。
// 1 分おきに Stats の tick から読み、前回との差を今日の合計に足す。日ごとの合計だけを保存し、いつ打ったかは残さない
import AppKit

// PURE-BEGIN
enum KeyCountLogic {
    /// 1 分でこれを超える差は異常として捨てる
    static let maxPerMinute = 20_000
    /// 直近 1 分でこれを超えたら「たくさん打っている」
    static let busyPerMinute = 150

    /// 前回のカウンタと今回の差。初回（前回なし）・負（ログアウトなどで 0 に戻った）・異常（2 万超）は 0
    static func delta(prev: UInt32?, now: UInt32) -> Int {
        guard let prev, now >= prev else { return 0 }
        let d = Int(now - prev)
        return d > maxPerMinute ? 0 : d
    }

    /// たくさん打っているか（直近 1 分が 150 回を超えた）
    static func isBusy(recent: Int) -> Bool { recent > busyPerMinute }

    /// 3 けたごとにコンマ（ロケールに左右されない）
    static func grouped(_ n: Int) -> String {
        let s = String(max(0, n))
        var out = "", count = 0
        for ch in s.reversed() {
            if count > 0 && count % 3 == 0 { out.append(",") }
            out.append(ch); count += 1
        }
        return String(out.reversed())
    }

    /// 表示：1 万未満はそのまま「3,456 回」、以上は小数 1 けたの「1.2 万回」（切り捨て・.0 は省く）
    static func amount(_ n: Int) -> String {
        let n = max(0, n)
        guard n >= 10_000 else { return "\(grouped(n)) 回" }
        let tenths = n / 1000                       // 0.1 万 = 1000 回
        let whole = tenths / 10, frac = tenths % 10
        return (frac == 0 ? "\(whole)" : "\(whole).\(frac)") + " 万回"
    }
}
// PURE-END

/// 画面側：カウンタを読んで差を返す。保存は DailyStats が日ごとの合計に足す
final class KeyCounter {
    private var prev: UInt32?
    private(set) var recent = 0                      // 直前の 1 分の差
    private var recentAt = Date.distantPast
    private let source: () -> UInt32

    /// source は確認用に差し替えられる（ふだんは回数だけを返す OS の読み取り）
    init(source: @escaping () -> UInt32 = { CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown) }) {
        self.source = source
    }

    private func read() -> UInt32 { source() }

    /// 1 分おきに呼ぶ。今日に足す回数を返す（初回は基準を覚えるだけで 0）
    @discardableResult
    func sample(now: Date = Date()) -> Int {
        let c = read()
        let d = KeyCountLogic.delta(prev: prev, now: c)
        prev = c; recent = d; recentAt = now
        return d
    }

    /// オフにしたとき：基準を捨てる（オンに戻したとき、あいだの分を数えないため）
    func forget() { prev = nil; recent = 0 }

    /// 直近 1 分でたくさん打っているか。前回の測りからの途中経過も見る（2 分以上測っていなければ当てにしない）
    func busy(now: Date = Date()) -> Bool {
        guard prev != nil, now.timeIntervalSince(recentAt) < 120 else { return false }
        let partial = KeyCountLogic.delta(prev: prev, now: read())
        return KeyCountLogic.isBusy(recent: max(recent, partial))
    }
}
