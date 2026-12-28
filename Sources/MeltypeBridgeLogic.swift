// Meltype for Mac × Sobapal 連携の純粋ロジック（設定・障害物回避・実効モード・負荷判定・分野ルーティング・Keep 同期・OCR 用語抽出・執筆フロー）。
// 片方だけ起動・片方だけインストールでも単体動作へ綺麗にフォールバックする設計。
import Foundation
import CoreGraphics

// PURE-BEGIN
/// Meltype との分散通知で、送るもの・受けるもの。
/// 分散通知は送り主を確かめられず、中身は同じ利用者のほかのアプリも受け取れる。だから、文字を載せず、
/// 受け取った知らせで窓・吹き出し・AI への送信を起こさない。足すときは、この 2 つに当たらないかを先に確かめる。
enum MeltypeBridgePolicy {
    static let sentCommands: Set<String> = ["health_ping"]
    static let capabilities = ["caret", "mode", "rhythm"]
    static let acceptedEvents: Set<String> = [
        "lifecycle", "secure", "session", "mode", "caret", "rhythm", "zenzai_inferring", "health_reply",
    ]
    /// 送り主を確かめられないので、画面に出す値は決まった形だけを通す。
    static func version(_ value: Any?) -> String? {
        guard let text = value as? String, (1...20).contains(text.count), text.allSatisfy({ $0.isASCII && ($0 == "." || $0.isNumber) }) else { return nil }
        return text
    }
    static func detectionLevel(_ value: Any?) -> String? {
        guard let text = value as? String, ["Aggressive", "Balanced", "Conservative", "Manual"].contains(text) else { return nil }
        return text
    }
    static let unavailableMessage = "いまは使えません。Meltype の入力メニューか、Meltype 辞書から操作してください。"
}

enum MeltypeBridgeProtocol {
    static let bundleID = "io.github.yksr-melt.inputmethod.Meltype"
    static let dictionaryBundleID = "io.github.yksr-melt.Meltype.Dictionary"
    static let eventNotification = Notification.Name("io.github.yksr-melt.Meltype.companion.event")
    static let commandNotification = Notification.Name("io.github.yksr-melt.Meltype.companion.command")
    static let pingNotification = Notification.Name("io.github.yksr-melt.Meltype.companion.ping")
    static let protocolVersion = 1
    static let keepSyncDomainID = "user-50ba0001"
    static let keepSyncFileName = "terms-user-50ba0001.txt"
    static let keepSyncDomainName = "Sobapal キープ"
}

/// 連携機能の個別設定（すべて既定オン＝両方動いているときだけ自動パワーアップ、片方だけのときは自動で単体動作へ戻る）。
/// 保存先は ~/Library/Application Support/deskpet/meltype_bridge.json（StudioPrefs とは独立）。
struct MeltypeBridgeConfig: Codable, Equatable {
    var autoZenzaiSafeMode: Bool = true
    var autoDomainRouting: Bool = true
    var bubbleHints: Bool = true
    var nativeQuickAdd: Bool = true
    var ambientSuggestions: Bool = true
    var recommitReaction: Bool = true
    var keepDictionarySync: Bool = true
    var flowProtection: Bool = true
    var zenzaiGpuYield: Bool = true
    var appDomains: [String: [String]] = MeltypeDomainRouterLogic.defaultRules

    static func decode(_ data: Data?) -> MeltypeBridgeConfig {
        guard let data, let cfg = try? JSONDecoder().decode(MeltypeBridgeConfig.self, from: data) else {
            return MeltypeBridgeConfig()
        }
        return cfg
    }

    func encode() -> Data? {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? enc.encode(self)
    }
}

/// Meltype から届いたキャレット座標・障害物矩形のスナップショット（文字内容は一切含まない）。
struct MeltypeCaretSnapshot: Equatable {
    var rect: CGRect?
    var obstacles: [CGRect]
    var typing: Bool
    var composing: Bool
    var zenzaiActive: Bool
    var bundleID: String?
    var receivedAt: Double

    static let freshTTL: Double = 4.0

    func isFresh(now: Double, ttl: Double = freshTTL) -> Bool {
        now - receivedAt >= 0 && now - receivedAt <= ttl
    }
}

/// Meltype の実効モード情報（コード自動英数・アプリ別 OFF・Zenzai 状態まで含む）。
struct MeltypeTrueMode: Equatable {
    var effectiveMode: String
    var zenzaiState: String
    var zenzaiBypassed: Bool
    var bundleID: String?

    func toBadge() -> InputModeLogic.Badge {
        let zSuffix: String
        switch zenzaiState {
        case "ready": zSuffix = " Z"
        case "bypass": zSuffix = " 省電力"
        case "suspended": zSuffix = " ⚠Z停止"
        default: zSuffix = ""
        }
        switch effectiveMode {
        case "disabled":
            return InputModeLogic.Badge(glyph: "—", label: "Meltype OFF", isJapanese: false, isMeltype: true)
        case "codeAutoRoman":
            return InputModeLogic.Badge(glyph: "A", label: "Meltype コード英数", isJapanese: false, isMeltype: true)
        case "roman":
            return InputModeLogic.Badge(glyph: "A", label: "Meltype 英数", isJapanese: false, isMeltype: true)
        case "kana":
            return InputModeLogic.Badge(glyph: "か", label: "Meltype かな" + zSuffix, isJapanese: true, isMeltype: true)
        default:
            return InputModeLogic.Badge(glyph: "あ", label: "Meltype" + zSuffix, isJapanese: true, isMeltype: true)
        }
    }
}

/// ~/Library/Application Support/Meltype/zenzai.json の読み取り表現。
struct MeltypeZenzaiFileState: Codable, Equatable {
    var state: String
    var progress: Int?
    var error: String?
    var updatedAt: String?

    static func decode(_ data: Data?) -> MeltypeZenzaiFileState? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(MeltypeZenzaiFileState.self, from: data)
    }

    /// ダウンロード中・確認中の進捗割合（0.0〜1.0）。それ以外は nil。
    func downloadFraction() -> Double? {
        switch state {
        case "downloading":
            let pct = Double(min(max(progress ?? 0, 0), 100))
            return pct / 100.0
        case "checking":
            return 0.05
        default:
            return nil
        }
    }

    var isSuspendedOrFailed: Bool {
        state == "slow" || state == "loadFailed" || state == "failed"
    }

    var summaryText: String {
        switch state {
        case "ready": return "準備完了"
        case "downloading": return "モデル取得中（\(min(max(progress ?? 0, 0), 100))%）"
        case "checking": return "モデル確認中"
        case "slow": return "遅いため一時停止中（再起動で復帰）"
        case "loadFailed": return "読込失敗で一時停止中（再起動で復帰）"
        case "failed": return error.map { "取得失敗：\($0)" } ?? "取得失敗"
        case "off": return "OFF"
        default: return state
        }
    }
}

/// ~/Library/Application Support/Meltype/update.json の読み取り表現。
struct MeltypeUpdateFileState: Codable, Equatable {
    var enabled: Bool?
    var lastCheck: String?
    var notifiedVersion: String?

    static func decode(_ data: Data?) -> MeltypeUpdateFileState? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(MeltypeUpdateFileState.self, from: data)
    }
}

/// システム負荷・バッテリー・重い処理から Zenzai 一時セーフモード（バイパス）を判定する純粋ロジック。
enum MeltypeLoadPolicy {
    struct Decision: Equatable {
        var shouldBypass: Bool
        var reason: String?
    }

    static func evaluate(
        memPressure: Int32?,
        memUsage: Double?,
        cpu: Double?,
        battery: Int?,
        onBattery: Bool,
        heavyJobActive: Bool
    ) -> Decision {
        if heavyJobActive {
            return Decision(shouldBypass: true, reason: "重い処理を実行中")
        }
        if let p = memPressure, p >= 2 {
            return Decision(shouldBypass: true, reason: "メモリ逼迫")
        }
        if let u = memUsage, u.isFinite, u >= 0.90 {
            return Decision(shouldBypass: true, reason: "メモリ高使用率")
        }
        if let c = cpu, c.isFinite, c >= 0.85 {
            return Decision(shouldBypass: true, reason: "CPU 高負荷")
        }
        if onBattery, let b = battery, b <= 20 {
            return Decision(shouldBypass: true, reason: "バッテリー残量低下（\(b)%）")
        }
        return Decision(shouldBypass: false, reason: nil)
    }
}

/// 前面アプリのバンドル ID → 一時有効化する専門用語集分野（ID 配列）のルーティング。
enum MeltypeDomainRouterLogic {
    static let availableBuiltinDomains: [(id: String, name: String)] = [
        ("ai", "AI"),
        ("business", "ビジネス"),
        ("civil", "土木"),
        ("it", "IT"),
        ("medical", "医療"),
        ("netslang", "ネットスラング"),
        ("video", "映像"),
    ]

    static let defaultRules: [String: [String]] = [
        "com.adobe.PremierePro": ["video"],
        "com.adobe.AfterEffects": ["video"],
        "com.adobe.ame": ["video"],
        "com.blackmagic-design.DaVinciResolve": ["video"],
        "com.apple.FinalCut": ["video"],
        "com.microsoft.VSCode": ["it", "ai"],
        "com.todesktop.230313mzl4w4u92": ["it", "ai"],     // Cursor
        "com.apple.dt.Xcode": ["it"],
        "com.apple.Terminal": ["it"],
        "com.googlecode.iterm2": ["it"],
        "dev.warp.Warp-Stable": ["it"],
        "com.google.antigravity": ["it", "ai"],
        "com.apple.mail": ["business"],
        "com.microsoft.Word": ["business"],
        "com.microsoft.Outlook": ["business"],
        "com.tinyspeck.slackmacgap": ["business"],
        "com.microsoft.teams2": ["business"],
    ]

    /// 完全一致またはプレフィックス一致（例: com.adobe.PremierePro.26 などバージョン付き ID 対応）で対象分野を返す。
    static func domains(for bundleID: String?, rules: [String: [String]]) -> [String] {
        guard let raw = bundleID?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return [] }
        if let exact = rules[raw] {
            return normalize(exact)
        }
        let low = raw.lowercased()
        var matched: [String] = []
        for (pattern, list) in rules {
            let p = pattern.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !p.isEmpty else { continue }
            if p.hasSuffix("*") {
                let prefix = String(p.dropLast())
                if !prefix.isEmpty && low.hasPrefix(prefix) { matched.append(contentsOf: list) }
            } else if low == p || low.hasPrefix(p + ".") {
                matched.append(contentsOf: list)
            }
        }
        return normalize(matched)
    }

    static func normalize(_ list: [String]) -> [String] {
        Array(Set(list.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })).sorted()
    }
}

/// 障害物矩形（候補バー・格子・意味パネル・ヒント）を避けて最適なキャラ配置を求める純粋ジオメトリ。
enum MeltypeBridgeGeometry {
    static let obstacleMargin: CGFloat = 10

    /// obstacles が空なら TypeFollowLogic.target と完全一致。障害物がある場合は重ならない候補を優先し、
    /// すべて重なる場合は重なり面積が最小の候補を選ぶ。
    static func bestTarget(
        field f: CGRect,
        caret c: CGRect?,
        size s: CGSize,
        visible v: CGRect,
        obstacles: [CGRect]
    ) -> CGPoint? {
        let validObstacles = obstacles.filter {
            $0.origin.x.isFinite && $0.origin.y.isFinite && $0.width.isFinite && $0.height.isFinite && $0.width > 0 && $0.height > 0
        }
        if validObstacles.isEmpty {
            return TypeFollowLogic.target(field: f, caret: c, size: s, visible: v)
        }
        guard s.width > 0, s.height > 0, v.width >= s.width, v.height >= s.height else { return nil }
        func fits(_ p: CGPoint) -> Bool {
            p.x >= v.minX && p.x + s.width <= v.maxX && p.y >= v.minY && p.y + s.height <= v.maxY
        }
        func overlapArea(_ p: CGPoint) -> CGFloat {
            let petRect = CGRect(origin: p, size: s)
            var total: CGFloat = 0
            for ob in validObstacles {
                let padded = ob.insetBy(dx: -obstacleMargin, dy: -obstacleMargin)
                let inter = petRect.intersection(padded)
                if !inter.isNull && !inter.isEmpty {
                    total += inter.width * inter.height
                }
            }
            return total
        }

        var candidates: [CGPoint] = []
        if let c {
            let belowY = c.minY - TypeFollowLogic.caretBelowGap - s.height
            let aboveY = c.maxY + TypeFollowLogic.caretBelowGap
            let sideY = min(max(c.minY, v.minY), v.maxY - s.height)
            candidates.append(contentsOf: [
                CGPoint(x: c.maxX + TypeFollowLogic.caretRightGap, y: belowY),           // 1. キャレット右下
                CGPoint(x: c.maxX + TypeFollowLogic.caretRightGap, y: sideY),            // 2. キャレット右横
                CGPoint(x: c.minX - TypeFollowLogic.caretRightGap - s.width, y: belowY), // 3. キャレット左下
                CGPoint(x: c.minX - TypeFollowLogic.caretRightGap - s.width, y: sideY),  // 4. キャレット左横
                CGPoint(x: c.maxX + TypeFollowLogic.caretRightGap, y: aboveY),           // 5. キャレット右上
                CGPoint(x: c.minX - TypeFollowLogic.caretRightGap - s.width, y: aboveY), // 6. キャレット左上
            ])
            // 障害物すべての右・左へ退避する候補も追加
            let unionObs = validObstacles.dropFirst().reduce(validObstacles[0]) { $0.union($1) }
            candidates.append(contentsOf: [
                CGPoint(x: unionObs.maxX + obstacleMargin, y: sideY),
                CGPoint(x: unionObs.minX - obstacleMargin - s.width, y: sideY),
                CGPoint(x: unionObs.maxX + obstacleMargin, y: min(max(unionObs.minY, v.minY), v.maxY - s.height)),
                CGPoint(x: unionObs.minX - obstacleMargin - s.width, y: min(max(unionObs.minY, v.minY), v.maxY - s.height)),
            ])
        }
        if f.width > 0, f.height > 0 {
            let y = min(max(c?.minY ?? f.minY, v.minY), v.maxY - s.height)
            candidates.append(CGPoint(x: f.maxX + TypeFollowLogic.gap, y: y))
            candidates.append(CGPoint(x: f.minX - TypeFollowLogic.gap - s.width, y: y))
        }

        let fitting = candidates.filter(fits)
        if let clean = fitting.first(where: { overlapArea($0) == 0 }) {
            return clean
        }
        return fitting.min { overlapArea($0) < overlapArea($1) }
    }
}

/// Sobapal の Keep（最大 7 件）を Meltype の自作専門用語集形式（# 名称 + 読み\t語）へ変換する純粋ロジック。
enum MeltypeKeepSyncLogic {
    static let maxWordLength = 100

    static func isValidHiraganaReading(_ s: String) -> Bool {
        let t = s.precomposedStringWithCanonicalMapping
        guard t.count >= 2 && t.count <= 32 else { return false }
        return t.unicodeScalars.allSatisfy { (0x3041...0x3096).contains($0.value) || $0.value == 0x30FC }
    }

    /// 1 件の Keep から `(reading, word)` の一覧を抽出する。
    /// ・1 行で 100 文字以内・タブなしが対象。
    /// ・先頭が「ひらがな読み:本文」または「ひらがな読み：本文」ならその読み＋自動読み（きーぷN）を両方登録。
    static func entries(from keeps: [Keep]) -> [(reading: String, word: String)] {
        var out: [(String, String)] = []
        var seen = Set<String>()
        let indexReadings = ["きーぷいち", "きーぷに", "きーぷさん", "きーぷよん", "きーぷご", "きーぷろく", "きーぷなな"]

        for (i, k) in keeps.prefix(indexReadings.count).enumerated() {
            let raw = k.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty, !raw.contains(where: { $0.isNewline || $0 == "\t" }) else { continue }
            var customReading: String?
            var word = raw
            if let sep = raw.firstIndex(where: { $0 == ":" || $0 == "：" }) {
                let head = String(raw[..<sep]).trimmingCharacters(in: .whitespaces)
                let tail = String(raw[raw.index(after: sep)...]).trimmingCharacters(in: .whitespaces)
                if isValidHiraganaReading(head), !tail.isEmpty {
                    customReading = head.precomposedStringWithCanonicalMapping
                    word = tail
                }
            }
            guard !word.isEmpty, word.count <= maxWordLength else { continue }
            let normalizedWord = word.precomposedStringWithCanonicalMapping
            if let r = customReading {
                let key = "\(r)\t\(normalizedWord)"
                if seen.insert(key).inserted { out.append((r, normalizedWord)) }
            }
            let autoR = indexReadings[i]
            let autoKey = "\(autoR)\t\(normalizedWord)"
            if seen.insert(autoKey).inserted { out.append((autoR, normalizedWord)) }
        }
        return out
    }

    static func renderTermFile(entries: [(reading: String, word: String)]) -> String {
        var lines = [
            "# 名称: \(MeltypeBridgeProtocol.keepSyncDomainName)",
            "# 出典: 自作",
            "# Sobapal のキープから自動同期された定型文です。",
        ]
        for (r, w) in entries {
            lines.append("\(r)\t\(w)")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

/// ローカル OCR テキストから AI で固有名詞・専門用語の「読み\t語」を抽出・検証する純粋ロジック。
enum MeltypeOCRTermsLogic {
    static func extractionPrompt(ocrText: String) -> String? {
        let trimmed = ocrText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let body = String(trimmed.prefix(2000))
        return """
        次のテキストから、日本語入力の辞書に登録すると便利な固有名詞・製品名・人名・専門用語だけを最大 20 個抽出し、1 行に「ひらがなの読み<TAB>単語」の形式だけで出力してください。
        前置き・番号・説明・Markdown のコードブロックは書かないでください。日常語や助詞は除いてください。
        テキスト:
        \(body)
        """
    }

    /// AI 応答から安全な (reading, word) ペアのみを抽出して重複除去する。
    static func parsePairs(_ raw: String) -> [(reading: String, word: String)] {
        var out: [(String, String)] = []
        var seen = Set<String>()
        let stripped = ChatLogic.stripThink(raw)
        for lineRaw in stripped.components(separatedBy: .newlines) {
            let line = lineRaw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix("#"), !line.hasPrefix("```") else { continue }
            let parts: [String]
            if line.contains("\t") {
                parts = line.split(separator: "\t", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
            } else if line.contains("：") {
                parts = line.split(separator: "：", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
            } else if line.contains(":") {
                parts = line.split(separator: ":", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
            } else {
                continue
            }
            guard parts.count == 2 else { continue }
            let reading = katakanaToHiragana(parts[0]).precomposedStringWithCanonicalMapping
            let word = parts[1].precomposedStringWithCanonicalMapping
            guard MeltypeKeepSyncLogic.isValidHiraganaReading(reading),
                  !word.isEmpty, word.count <= MeltypeKeepSyncLogic.maxWordLength,
                  !word.contains(where: { $0.isNewline || $0 == "\t" }) else { continue }
            let key = "\(reading)\t\(word)"
            if seen.insert(key).inserted {
                out.append((reading, word))
            }
        }
        return out
    }

    static func katakanaToHiragana(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for u in s.unicodeScalars {
            if (0x30A1...0x30F6).contains(u.value), let h = UnicodeScalar(u.value - 0x60) {
                out.append(h)
            } else {
                out.append(u)
            }
        }
        return String(out)
    }

    static func renderDomainFile(title: String, pairs: [(reading: String, word: String)]) -> String {
        let safeTitle = Lines.clean(title, limit: 40)
        var lines = [
            "# 名称: \(safeTitle.isEmpty ? "OCR 用語集" : safeTitle)",
            "# 出典: 自作",
        ]
        for (r, w) in pairs {
            lines.append("\(r)\t\(w)")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

/// 執筆リズム・フロー保護の状態管理（文字内容ゼロ）。
struct MeltypeFlowState: Equatable {
    enum Phase: String, Equatable { case idle, flowing, paused }
    var phase: Phase = .idle
    var commitsInWindow: Int = 0
    var charsInWindow: Int = 0
    var updatedAt: Date = .distantPast
    var deferredBreakMessage: String?

    var isFlowingNow: Bool {
        phase == .flowing && Date().timeIntervalSince(updatedAt) < 18
    }

    mutating func update(phase next: Phase, commits: Int, chars: Int, now: Date) -> Bool {
        let prev = self.phase
        self.phase = next
        self.commitsInWindow = commits
        self.charsInWindow = chars
        self.updatedAt = now
        return prev == .flowing && next == .paused
    }
}

/// Studio のヘルスチェック表示用スナップショット。
struct MeltypeHealthSnapshot: Equatable {
    var installed: Bool = false
    var running: Bool = false
    var bridgeLive: Bool = false
    var meltypeVersion: String?
    var zenzaiEnabled: Bool = false
    var zenzaiStateText: String = "未確認"
    var zenzaiSuspended: Bool = false
    var zenzaiBypassed: Bool = false
    var liveConversion: Bool?
    var detectionLevel: String?
    var enabledDomains: [String] = []
    var runtimeDomains: [String] = []
    var suggestionsCount: Int = 0
    var updateVersion: String?
    var lastUpdated: Date?
}
// PURE-END
