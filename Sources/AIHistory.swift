// AI 返答の全文履歴ビュー：直近のやり取りをメモリ内にだけ保持し、別ウィンドウで全文確認・コピーできる
import AppKit
import SwiftUI

// PURE-BEGIN
enum AIHistoryLogic {
    struct Entry: Equatable, Identifiable {
        let id: String
        let prompt: String
        let reply: String
        let createdAt: Date
    }

    static let maxEntries = 30

    /// 新しいものを先頭に追加。上限 maxEntries を超えた古いものから落とす。空の reply は追加しない
    static func append(_ entries: [Entry], prompt: String, reply: String, id: String, now: Date) -> [Entry] {
        let trimmedReply = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedReply.isEmpty else { return entries }
        let trimmedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let entry = Entry(id: id, prompt: trimmedPrompt, reply: trimmedReply, createdAt: now)
        return Array(([entry] + entries).prefix(maxEntries))
    }

    /// 1 行の要約（質問があれば質問、無ければ返答から）
    static func summaryLine(_ e: Entry, limit: Int = 28) -> String {
        guard limit > 0 else { return "" }
        let base = e.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let src = base.isEmpty ? e.reply : base
        return Lines.clean(src, limit: limit)
    }
}
// PURE-END

private final class AIHistoryStore: ObservableObject {
    @Published var entries: [AIHistoryLogic.Entry] = []
    @Published var copiedID: String? = nil
}

private struct AIHistoryView: View {
    @ObservedObject var store: AIHistoryStore
    let onCopy: (AIHistoryLogic.Entry) -> Void
    let onClear: () -> Void

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP")
        f.dateFormat = "HH:mm"
        return f
    }()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("AI の返答履歴（\(store.entries.count) 件）")
                    .font(.headline)
                Spacer()
                Button("履歴を消す") { onClear() }
                    .disabled(store.entries.isEmpty)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()

            if store.entries.isEmpty {
                VStack(spacing: 8) {
                    Text("まだ履歴がありません。")
                        .foregroundColor(.secondary)
                    Text("AI と話した直近 \(AIHistoryLogic.maxEntries) 件がここに表示されます（アプリを閉じると消えます）。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(store.entries) { entry in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(Self.timeFormatter.string(from: entry.createdAt))
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    Spacer()
                                    Button(store.copiedID == entry.id ? "コピーしました" : "返答をコピー") {
                                        onCopy(entry)
                                    }
                                    .controlSize(.small)
                                }
                                if !entry.prompt.isEmpty {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("質問")
                                            .font(.caption2)
                                            .foregroundColor(.secondary)
                                        Text(entry.prompt)
                                            .font(.callout)
                                            .textSelection(.enabled)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("返答")
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                    Text(entry.reply)
                                        .font(.body)
                                        .textSelection(.enabled)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            .padding(12)
                            .background(
                                RoundedRectangle(cornerRadius: 8)
                                    .fill(Color(nsColor: .controlBackgroundColor))
                            )
                        }
                    }
                    .padding(16)
                }
            }
        }
        .frame(minWidth: 460, minHeight: 360)
    }
}

final class AIHistoryBox: NSObject {
    weak var app: App?
    private(set) var entries: [AIHistoryLogic.Entry] = []
    private let store = AIHistoryStore()
    private var window: NSWindow?

    init(app: App) {
        self.app = app
        super.init()
    }

    func record(prompt: String, reply: String) {
        entries = AIHistoryLogic.append(entries, prompt: prompt, reply: reply, id: UUID().uuidString, now: Date())
        store.entries = entries
    }

    func clear() {
        entries = []
        store.entries = []
        store.copiedID = nil
    }

    func showWindow() {
        store.entries = entries
        if window == nil {
            let w = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 540, height: 480),
                styleMask: [.titled, .closable, .resizable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            w.title = "AI の返答履歴"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: AIHistoryView(
                store: store,
                onCopy: { [weak self] entry in self?.copyReply(entry) },
                onClear: { [weak self] in self?.clear() }
            ))
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func fillMenu(_ menu: NSMenu) {
        let item = NSMenuItem(
            title: "AI の返答履歴（\(entries.count) 件）",
            action: #selector(openWindow),
            keyEquivalent: ""
        )
        item.target = self
        menu.addItem(item)
    }

    @objc private func openWindow() {
        showWindow()
    }

    private func copyReply(_ entry: AIHistoryLogic.Entry) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(entry.reply, forType: .string)
        store.copiedID = entry.id
    }
}
