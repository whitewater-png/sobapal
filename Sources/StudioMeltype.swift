// Studio 設定画面「一般」ページの Meltype 連携ヘルスチェック＆ルール設定カード（#20）。
// App には直接依存せず StudioModel の口（meltypeStudio）だけを使う（UpdateCard と同じ設計）。
import SwiftUI
import AppKit

/// StudioMeltypeCard へ渡す軽量スナップショット＆操作口（Studio 単体テストでもそのまま描画可能）。
struct MeltypeStudioState {
    var installed = false
    var running = false
    var bridgeLive = false
    var meltypeVersion: String?
    var zenzaiEnabled = false
    var zenzaiStateText = "未確認"
    var zenzaiSuspended = false
    var zenzaiBypassed = false
    var liveConversion: Bool?
    var detectionLevel: String?
    var runtimeDomains: [String] = []
    var suggestionsCount = 0
    var updateVersion: String?

    var autoZenzaiSafeMode = true
    var zenzaiGpuYield = true
    var autoDomainRouting = true
    var bubbleHints = true
    var nativeQuickAdd = true
    var ambientSuggestions = true
    var recommitReaction = true
    var keepDictionarySync = true
    var flowProtection = true
    var appDomainRuleCount = 0
}

struct MeltypeStudioActions {
    var readState: () -> MeltypeStudioState
    var setFlag: (String, Bool) -> Void
    var addDomainRule: (String, String) -> Void
    var refreshHealth: () -> Void
    var restartMeltype: () -> Void
    var openDictionary: () -> Void
    var openDataFolder: () -> Void
    var checkUpdate: () -> Void
}

final class MeltypeCardDraft: ObservableObject {
    static let shared = MeltypeCardDraft()
    @Published var bundleID = ""
    @Published var domainID = "video"
}

struct MeltypeBridgeCard: View {
    @ObservedObject var m: StudioModel
    @ObservedObject var draft = MeltypeCardDraft.shared

    private static let domainChoices: [(id: String, name: String)] = [
        ("ai", "AI"),
        ("business", "ビジネス"),
        ("civil", "土木"),
        ("it", "IT"),
        ("medical", "医療"),
        ("netslang", "ネットスラング"),
        ("video", "映像"),
    ]

    var body: some View {
        let actions = m.meltypeStudio
        let st = actions?.readState() ?? MeltypeStudioState()

        Card(
            "Meltype for Mac 連携",
            footer: "設定を切り替えなくても、Meltype と Sobapal の両方が起動している間だけ自動で連携が有効になります。片方だけのときは単体動作へ戻ります。"
        ) {
            if !st.installed {
                Row(
                    title: "Meltype for Mac は未検出です",
                    detail: "~/Library/Input Methods/Meltype.app を導入すると、キャレット追従・Zenzai 協調・辞書連携が自動で使えます",
                    last: true
                ) {
                    Text("単体動作中")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                }
            } else {
                Row(
                    title: st.bridgeLive ? "連携中（双方向ブリッジ有効）" : (st.running ? "Meltype 起動中（待機）" : "インストール済み（未起動）"),
                    detail: statusDetail(st)
                ) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(st.bridgeLive ? Color.green : (st.running ? Color.orange : Color.gray.opacity(0.5)))
                            .frame(width: 8, height: 8)
                        Button("再確認") { actions?.refreshHealth() }
                            .controlSize(.small)
                    }
                }

                Row(
                    title: "Zenzai ニューラル変換",
                    detail: "状態：\(st.zenzaiStateText)" + (st.zenzaiBypassed ? "（高負荷のため一時退避中）" : "")
                ) {
                    if st.zenzaiSuspended {
                        Button("Meltype 再起動で復帰") { actions?.restartMeltype() }
                            .controlSize(.small)
                    } else {
                        Text(st.zenzaiEnabled ? "ON" : "OFF")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(st.zenzaiEnabled ? .green : .secondary)
                    }
                }

                bridgeToggle(
                    title: "高負荷・省電力時の Zenzai 自動セーフモード",
                    detail: "書き出し・メモリ逼迫・電池低下時に一時退避し、離席復帰時に先回り読み込みします",
                    isOn: st.autoZenzaiSafeMode
                ) { actions?.setFlag("autoZenzaiSafeMode", $0) }

                bridgeToggle(
                    title: "変換中の GPU 協調休止（IdlePause）",
                    detail: "Zenzai 推論中はキャラ更新を控え、変換レスポンスを安定させます",
                    isOn: st.zenzaiGpuYield
                ) { actions?.setFlag("zenzaiGpuYield", $0) }

                bridgeToggle(
                    title: "前面アプリ別の専門用語集自動切替",
                    detail: runtimeDomainsText(st),
                    isOn: st.autoDomainRouting
                ) { actions?.setFlag("autoDomainRouting", $0) }

                bridgeToggle(
                    title: "候補の意味・書き間違いを吹き出し表示",
                    detail: "不在・応答なしの場合は自動で Meltype 標準パネルへ戻ります",
                    isOn: st.bubbleHints
                ) { actions?.setFlag("bubbleHints", $0) }

                bridgeToggle(
                    title: "ネイティブ高速「クイック語句登録」",
                    detail: "Ctrl+Shift+A を Sobapal の軽量小窓で受けます（不在時は標準ダイアログ）",
                    isOn: st.nativeQuickAdd
                ) { actions?.setFlag("nativeQuickAdd", $0) }

                bridgeToggle(
                    title: "辞書の登録提案＆日英自動修正リアクション",
                    detail: "作業の区切りに登録提案を吹き出しで案内し、誤修正もワンクリックで戻せます",
                    isOn: st.ambientSuggestions && st.recommitReaction
                ) { v in
                    actions?.setFlag("ambientSuggestions", v)
                    actions?.setFlag("recommitReaction", v)
                }

                bridgeToggle(
                    title: "Keep 定型文を Meltype 専門用語集へ自動同期",
                    detail: "「きーぷいち」〜「きーぷなな」または「読み:本文」形式で予測変換から貼れます",
                    isOn: st.keepDictionarySync
                ) { actions?.setFlag("keepDictionarySync", $0) }

                bridgeToggle(
                    title: "執筆リズム連動の集中フロー保護",
                    detail: "連続入力中は雑談・休憩声かけを控え、ひと段落したタイミングで案内します",
                    isOn: st.flowProtection
                ) { actions?.setFlag("flowProtection", $0) }

                if st.autoDomainRouting {
                    Row(
                        title: "アプリ別専門用語集ルール（現在 \(st.appDomainRuleCount) 件）",
                        detail: "バンドル ID と分野を追加できます（config.json は書き換えず実行時のみ適用）"
                    ) {
                        HStack(spacing: 6) {
                            TextField("com.example.app", text: $draft.bundleID)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 130)
                            Picker("", selection: $draft.domainID) {
                                ForEach(Self.domainChoices, id: \.id) { d in
                                    Text(d.name).tag(d.id)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 90)
                            Button("追加") {
                                let bid = draft.bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !bid.isEmpty else { return }
                                actions?.addDomainRule(bid, draft.domainID)
                                draft.bundleID = ""
                            }
                            .controlSize(.small)
                        }
                    }
                }

                Row(
                    title: "メンテナンス・ショートカット",
                    detail: st.updateVersion.map { "Meltype v\($0) の更新があります" } ?? "アクセシビリティ：\(ClockKeys.trusted ? "許可済み" : "未許可（Meltype 連携時は権限なしでも追従可）")",
                    last: true
                ) {
                    HStack(spacing: 6) {
                        Button("辞書を開く") { actions?.openDictionary() }.controlSize(.small)
                        Button("データフォルダ") { actions?.openDataFolder() }.controlSize(.small)
                        Button("更新確認") { actions?.checkUpdate() }.controlSize(.small)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func bridgeToggle(title: String, detail: String, isOn: Bool, onChange: @escaping (Bool) -> Void) -> some View {
        Row(title: title, detail: detail) {
            Toggle("", isOn: Binding(get: { isOn }, set: onChange))
                .labelsHidden()
                .toggleStyle(.switch)
        }
    }

    private func statusDetail(_ st: MeltypeStudioState) -> String {
        var parts: [String] = []
        if let ver = st.meltypeVersion { parts.append("Meltype v\(ver)") }
        if let live = st.liveConversion { parts.append("ライブ変換 \(live ? "ON" : "OFF")") }
        if let lvl = st.detectionLevel { parts.append("判定 \(lvl)") }
        if st.suggestionsCount > 0 { parts.append("登録提案 \(st.suggestionsCount) 件") }
        return parts.isEmpty ? "ローカル通知ブリッジ待機中" : parts.joined(separator: "・")
    }

    private func runtimeDomainsText(_ st: MeltypeStudioState) -> String {
        if !st.runtimeDomains.isEmpty {
            return "現在の一時有効分野：\(st.runtimeDomains.joined(separator: ", "))（config.json は変更しません）"
        }
        return "Premiere → 映像、VS Code / ターミナル → IT・AI、メール → ビジネス等を自動で一時有効化"
    }
}
