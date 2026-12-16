// 案 16 文字をキャラに落としてキープ：選んだ文章（NSPasteboard の .string）をキャラに落とすと、キープ（Keep.swift）に 1 件足す。
// ・ファイルのドロップは今まで通り（Drop.swift）。ファイルが入っていないドロップだけが文字として扱われる
// ・落とした文字は吹き出し・通知履歴に出さない（返事は「キープしました」などの定型文だけ）
// ・暗号化しないで保存されることを、最初の 1 回だけ添える
import AppKit

// PURE-BEGIN 純粋な部分（長さ・いっぱい・空の判定と、返事の文）
enum TextDropLogic {
    /// これより大きい文字は読み込んで整える前に「長すぎる」とする（巨大な文字を落とされても固まらない）
    static let maxBytes = 200_000

    /// 落とされた文字のデータの大きさ（バイト）が上限を超えているか。超えていれば、String にせずに断る
    static func dataTooLarge(bytes: Int) -> Bool { bytes > maxBytes }

    enum Outcome: Equatable {
        case keep(String)       // 足してよい（整えた文）
        case empty              // 空・空白だけ・制御文字だけ
        case tooLong            // 500 字を超える（切らずに断る）
        case full               // 7 個いっぱい
    }

    /// 落とされた文字をどう扱うか。すでにあるキープの数（existing）も見る。文が悪いときは、いっぱいより文のほうを先に言う
    static func judge(_ raw: String, existing count: Int) -> Outcome {
        if raw.utf8.count > maxBytes { return .tooLong }
        let t = KeepLogic.clean(raw, limit: Int.max)               // 改行は残し、危ない制御文字は除く（Keep の消毒そのまま）
        if t.isEmpty { return .empty }
        if t.count > KeepLogic.textLimit { return .tooLong }
        if !KeepLogic.canAdd(count: count) { return .full }
        return .keep(t)
    }

    /// 返事の文。台詞キー（lines.json で差し替えられる）と既定の文の組を並べる。落とした文字そのものは入れない
    static func pieces(for o: Outcome, first: Bool) -> [(key: String, fallback: String)] {
        switch o {
        case .keep:
            var p = [(key: "keep_ok", fallback: "キープしました。")]
            if first { p.append((key: "keep_drop_note", fallback: "暗号化はしないので、パスワードは入れないでくださいね。")) }
            return p
        case .empty: return [(key: "keep_drop_empty", fallback: "文字が入っていなかったので、キープしませんでした。")]
        case .tooLong: return [(key: "keep_drop_long", fallback: "長すぎるので、キープできませんでした（\(KeepLogic.textLimit) 字まで）。")]
        case .full: return [(key: "keep_drop_full", fallback: "キープがいっぱいです（\(KeepLogic.maxCount) 個）。どれか消してから、もう一度落としてくださいね。")]
        }
    }
}
// PURE-END

final class TextDropBox {
    weak var app: App?
    static let noticedKey = "keepDropNoticed"                      // 「暗号化しない」を言ったか（状態。設定ではない）
    init(app: App) { self.app = app }

    /// キャラに落とされた文字。返事は speak（通知履歴に残る）だが、文字そのものは入れない。戻り値は確認用
    @discardableResult
    func handle(_ raw: String) -> TextDropLogic.Outcome {
        guard let app else { return .empty }
        let outcome = app.keeps.addDropped(raw)
        let first = !app.defaults.bool(forKey: Self.noticedKey)
        let text = TextDropLogic.pieces(for: outcome, first: first).map { app.line($0.key, $0.fallback) }.joined()
        if case .keep = outcome, first { app.defaults.set(true, forKey: Self.noticedKey) }
        app.speak(text)
        return outcome
    }

    /// 大きすぎて読まずに断った（PetView が大きさを先に見た）。返事は「長すぎる」と同じ
    func rejectTooLarge() {
        guard let app else { return }
        app.speak(TextDropLogic.pieces(for: .tooLong, first: false).map { app.line($0.key, $0.fallback) }.joined())
    }
}
