// Sec I（ホバー作業進捗・AI 全文履歴・ドロッププリセット）の純粋部分の試験
import Foundation
var ok = 0, ng = 0
func check(_ t: String, _ c: Bool) { if c { ok += 1; print("OK \(t)") } else { ng += 1; print("NG \(t)") } }

// ===== HoverPure: 作業進捗 & ポモドーロ =====
check("Hover 後方互換：引数省略は既存と同じ",
      HoverPure.sentence(workSec: 3600, pomodoro: 1, keys: 500, keysOn: true, next: nil)
      == "作業 1 時間・ポモドーロ 1 回・キーを打った回数 500 回")

check("Hover pomoText のみ追加",
      HoverPure.sentence(workSec: 1500, pomodoro: 1, keys: 0, keysOn: true, next: nil, pomoText: "集中 残り 14:20")
      == "作業 25 分・ポモドーロ 1 回\n集中 残り 14:20")

check("Hover activeJob のみ追加",
      HoverPure.sentence(workSec: 1500, pomodoro: 0, keys: 0, keysOn: true, next: nil, activeJob: "見張り中: ffmpeg")
      == "作業 25 分\n見張り中: ffmpeg")

check("Hover pomoText と activeJob の両方は 1 行にまとめる",
      HoverPure.sentence(workSec: 1500, pomodoro: 0, keys: 0, keysOn: true, next: nil, activeJob: "見張り中: ffmpeg", pomoText: "集中 残り 14:20")
      == "作業 25 分\n集中 残り 14:20・見張り中: ffmpeg")

check("Hover 記録ゼロでも進捗があれば出せる",
      HoverPure.sentence(workSec: 0, pomodoro: 0, keys: 0, keysOn: true, next: nil, activeJob: "ドロップ：見張り 1")
      == "ドロップ：見張り 1")

check("Hover 進捗の下に次の予定を並べる",
      HoverPure.sentence(workSec: 1500, pomodoro: 1, keys: 0, keysOn: true, next: .init(time: "15:00", title: "会議"), activeJob: "見張り中: ffmpeg", pomoText: "集中 残り 14:20")
      == "作業 25 分・ポモドーロ 1 回\n集中 残り 14:20・見張り中: ffmpeg\n次の予定 15:00 会議")

check("Hover 空白だけの activeJob / pomoText は無視",
      HoverPure.sentence(workSec: 0, pomodoro: 0, keys: 0, keysOn: true, next: nil, activeJob: "  \n ", pomoText: "\t") == nil)

check("Hover formatPomo：停止中は nil",
      HoverPure.formatPomo(running: false, paused: false, isFocus: false, barTitle: " 14:20", menuTitle: nil) == nil)
check("Hover formatPomo：集中中",
      HoverPure.formatPomo(running: true, paused: false, isFocus: true, barTitle: " 14:20", menuTitle: nil) == "集中 残り 14:20")
check("Hover formatPomo：休憩中",
      HoverPure.formatPomo(running: true, paused: false, isFocus: false, barTitle: " 休 4:10", menuTitle: nil) == "休憩 残り 4:10")
check("Hover formatPomo：一時停止中",
      HoverPure.formatPomo(running: true, paused: true, isFocus: false, barTitle: " ⏸ 14:20", menuTitle: nil) == "集中・停止中 残り 14:20")
check("Hover formatPomo：バー文字が無いときは menuTitle から補完",
      HoverPure.formatPomo(running: true, paused: false, isFocus: true, barTitle: "", menuTitle: "ポモドーロを止める（作業 残り 15 分）") == "作業 残り 15 分")

check("Hover firstNonEmpty：最初の非空を返す",
      HoverPure.firstNonEmpty([nil, "   ", "自動見張り中：ffmpeg", "ドロップ：見張り 1"]) == "自動見張り中：ffmpeg")
check("Hover firstNonEmpty：全部空なら nil",
      HoverPure.firstNonEmpty([nil, "", " \n "]) == nil)

// ===== AIHistoryLogic =====
let t0 = Date(timeIntervalSince1970: 1_700_000_000)
var hist: [AIHistoryLogic.Entry] = []
hist = AIHistoryLogic.append(hist, prompt: "こんにちは", reply: "こんにちは！お手伝いします。", id: "1", now: t0)
check("AIHistory 1 件追加", hist.count == 1 && hist[0].id == "1" && hist[0].prompt == "こんにちは" && hist[0].reply == "こんにちは！お手伝いします。")

hist = AIHistoryLogic.append(hist, prompt: "空返答テスト", reply: "   \n  ", id: "2", now: t0.addingTimeInterval(1))
check("AIHistory 空の reply は追加しない", hist.count == 1 && hist[0].id == "1")

hist = AIHistoryLogic.append(hist, prompt: "2 つ目", reply: "1行目\n2行目", id: "3", now: t0.addingTimeInterval(2))
check("AIHistory 新しいものが先頭・改行を保持", hist.count == 2 && hist[0].id == "3" && hist[0].reply == "1行目\n2行目" && hist[1].id == "1")

var many: [AIHistoryLogic.Entry] = []
for i in 1...35 {
    many = AIHistoryLogic.append(many, prompt: "q\(i)", reply: "r\(i)", id: "\(i)", now: t0.addingTimeInterval(Double(i)))
}
check("AIHistory 上限 maxEntries(30) で古いものから落とす",
      many.count == AIHistoryLogic.maxEntries && many.first?.id == "35" && many.last?.id == "6")

let e1 = AIHistoryLogic.Entry(id: "s1", prompt: "とても長い質問テキストがここにありまして、二十八文字を超える場合は切られます", reply: "返答", createdAt: t0)
check("AIHistory summaryLine：prompt 優先・limit で切る",
      AIHistoryLogic.summaryLine(e1).count == 28 && AIHistoryLogic.summaryLine(e1, limit: 10) == "とても長い質問テキス")

let e2 = AIHistoryLogic.Entry(id: "s2", prompt: "  \n ", reply: "返答1行目\n返答2行目", createdAt: t0)
check("AIHistory summaryLine：prompt が空なら reply から 1 行化",
      AIHistoryLogic.summaryLine(e2) == "返答1行目返答2行目")

check("AIHistory summaryLine：limit 0 は空文字",
      AIHistoryLogic.summaryLine(e1, limit: 0) == "")

// ===== DropAction.sampleJSON =====
let presets = DropAction.parse(Data(DropAction.sampleJSON.utf8))
check("Drop プリセットが 6 件以上パースできる", presets.count >= 6)
check("Drop 既存プリセット（長さを調べる・縮小コピー）を維持",
      presets.contains { $0.name == "長さを調べる" } && presets.contains { $0.name == "縮小コピーを作る（横 1280）" })
if let wav = presets.first(where: { $0.name == "音声を WAV で抽出" }) {
    check("Drop 音声 WAV 抽出プリセット：mp4 に合い png に合わない", wav.matches(ext: "mp4", isFolder: false) && !wav.matches(ext: "png", isFolder: false))
} else {
    check("Drop 音声 WAV 抽出プリセットが存在", false)
}
if let png = presets.first(where: { $0.name == "画像を PNG に変換" }) {
    check("Drop 画像 PNG 変換プリセット：heic/jpg に合い mp4 に合わない", png.matches(ext: "heic", isFolder: false) && png.matches(ext: "jpg", isFolder: false) && !png.matches(ext: "mp4", isFolder: false))
} else {
    check("Drop 画像 PNG 変換プリセットが存在", false)
}
check("Drop 音量（LUFS）を調べるプリセットが存在", presets.contains { $0.name == "音量（LUFS）を調べる" })
check("Drop 音声を MP3 に変換プリセットが存在", presets.contains { $0.name == "音声を MP3 に変換（192k）" })

print("TOTAL ok=\(ok) ng=\(ng)")
if ng > 0 { exit(1) }
