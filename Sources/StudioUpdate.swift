// 設定画面「一般」のアップデートカード（Studio.swift から 1 行で呼ぶ。App には依存せず StudioModel だけを使う）
import SwiftUI

struct UpdateCard: View {
    @ObservedObject var m: StudioModel

    private static let dateFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ja_JP")
        f.dateStyle = .short
        f.timeStyle = .short
        return f
    }()

    var body: some View {
        let snap = m.updateSnapshot?() ?? UpdaterSnapshot(
            currentVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.3.0",
            phase: .idle,
            lastChecked: nil,
            canInstallInPlace: false
        )
        Card("アップデート", footer: "GitHub（\(UpdaterLogic.repo)）の公開リリースを確認します。SHA-256 を検証してから入れ替えます。個人情報は送りません。") {
            KeyToggleRow(m: m, key: UpdaterLogic.settingKey, title: "アップデートを自動で確認",
                         detail: "起動時と 1 日 1 回、新しいバージョンがないか確認します")
            Row(title: "現在のバージョン", detail: statusDetail(snap), last: true) {
                actionControls(snap)
            }
        }
    }

    private func statusDetail(_ snap: UpdaterSnapshot) -> String {
        let ver = "v\(snap.currentVersion)"
        switch snap.phase {
        case .idle:
            if let d = snap.lastChecked { return "\(ver)（最終確認: \(Self.dateFmt.string(from: d))）" }
            return ver
        case .checking:
            return "\(ver) ・確認中…"
        case .upToDate:
            if let d = snap.lastChecked { return "\(ver) ・最新です（\(Self.dateFmt.string(from: d))）" }
            return "\(ver) ・最新です"
        case .available(let newVer, _, _):
            return "\(ver) → v\(newVer) が公開されています"
        case .downloading(let newVer, let p):
            return "v\(newVer) をダウンロード中… \(Int((p * 100).rounded()))%"
        case .installing(let newVer):
            return "v\(newVer) を検証して入れ替えています…"
        case .error(let msg):
            return "\(ver) ・\(msg)"
        }
    }

    @ViewBuilder
    private func actionControls(_ snap: UpdaterSnapshot) -> some View {
        HStack(spacing: 8) {
            switch snap.phase {
            case .checking:
                ProgressView().controlSize(.small)
                Text("確認中").font(.system(size: 12)).foregroundColor(.secondary)
            case .downloading(_, let p):
                ProgressView(value: p).frame(width: 96)
                Text("\(Int((p * 100).rounded()))%").font(.system(size: 11).monospacedDigit()).foregroundColor(.secondary)
            case .installing:
                ProgressView().controlSize(.small)
                Text("準備中").font(.system(size: 12)).foregroundColor(.secondary)
            case .available(let newVer, _, _):
                Button("v\(newVer) にアップデート…") { m.installUpdate?() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                Button("リリース") { m.openReleases?() }
                    .controlSize(.small)
            case .idle, .upToDate, .error:
                Button("今すぐ確認") { m.checkUpdates?() }
                    .controlSize(.small)
                    .disabled(m.checkUpdates == nil)
                Button("リリース") { m.openReleases?() }
                    .controlSize(.small)
                    .disabled(m.openReleases == nil)
            }
        }
    }
}
