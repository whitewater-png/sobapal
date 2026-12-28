// 画像ドロップ・クリップボード画像の完全ローカル OCR（Apple Vision）
import AppKit
import ImageIO
import Vision

// PURE-BEGIN 純粋な部分（拡張子判定・認識結果の整形・プレビュー生成・対象言語）
enum LocalOCRLogic {
    static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "webp", "heic", "heif", "tiff", "tif", "bmp", "gif"
    ]

    static func isImage(url: URL) -> Bool {
        imageExtensions.contains(url.pathExtension.lowercased())
    }

    /// 認識した行配列から空行を除き、各行の前後空白・連続改行を整えて上限文字数で切り詰める
    static func cleanRecognized(_ lines: [String], maxLength: Int = 4000) -> String {
        guard maxLength > 0 else { return "" }
        let cleanedLines = lines
            .flatMap {
                $0.replacingOccurrences(of: "\r\n", with: "\n")
                    .replacingOccurrences(of: "\r", with: "\n")
                    .components(separatedBy: "\n")
            }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let joined = cleanedLines.joined(separator: "\n")
        guard joined.count > maxLength else { return joined }
        return String(joined.prefix(maxLength))
    }

    /// 吹き出し表示用の短い 1 行プレビュー（改行をスペースにして省略）
    static func previewText(_ text: String, limit: Int = 70) -> String {
        guard limit > 0 else { return "" }
        let single = text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard single.count > limit else { return single }
        if limit == 1 { return "…" }
        return String(single.prefix(limit - 1)) + "…"
    }

    static func languages() -> [String] {
        ["ja-JP", "en-US"]
    }
}
// PURE-END

final class LocalOCRBox: NSObject {
    weak var app: App?
    private(set) var busy = false
    private let queue = DispatchQueue(label: "deskpet.local.ocr", qos: .userInitiated)

    init(app: App) {
        self.app = app
        super.init()
    }

    /// 画像ファイルから CGImage を読み込み、バックグラウンドでローカル OCR を実行する
    func recognize(url: URL) {
        guard !busy else {
            app?.speak("いま文字を読み取っています。少し待ってくださいね。")
            return
        }
        busy = true
        queue.async { [weak self] in
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cgImage = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.busy = false
                    self.app?.speak("画像を読み込めませんでした。")
                    self.app?.idle.wake()
                }
                return
            }
            var orientation: CGImagePropertyOrientation = .up
            if let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
               let raw = (props[kCGImagePropertyOrientation] as? NSNumber)?.uint32Value,
               let o = CGImagePropertyOrientation(rawValue: raw) {
                orientation = o
            }
            self?.runVision(on: cgImage, orientation: orientation)
        }
    }

    /// クリップボードに画像があればローカル OCR を実行する
    func recognizeClipboardImage() {
        guard !busy else {
            app?.speak("いま文字を読み取っています。少し待ってくださいね。")
            return
        }
        guard let image = NSImage(pasteboard: NSPasteboard.general),
              let cgImage = Self.makeCGImage(from: image) else {
            app?.speak("クリップボードに画像がありません。")
            app?.idle.wake()
            return
        }
        busy = true
        queue.async { [weak self] in
            self?.runVision(on: cgImage, orientation: .up)
        }
    }

    /// CGImage に対して Apple Vision で文字認識を実行する（同期・バックグラウンド呼び出し前提）
    static func performOCR(on cgImage: CGImage, orientation: CGImagePropertyOrientation = .up) throws -> [String] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = LocalOCRLogic.languages()
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
        try handler.perform([request])
        let observations = request.results ?? []
        return observations.compactMap { $0.topCandidates(1).first?.string }
    }

    private static func makeCGImage(from image: NSImage) -> CGImage? {
        if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            return cg
        }
        guard let tiff = image.tiffRepresentation,
              let src = CGImageSourceCreateWithData(tiff as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }

    private func runVision(on cgImage: CGImage, orientation: CGImagePropertyOrientation) {
        let lines: [String]
        do {
            lines = try Self.performOCR(on: cgImage, orientation: orientation)
        } catch {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.busy = false
                self.app?.speak("文字の読み取りに失敗しました。")
                self.app?.idle.wake()
            }
            return
        }
        let cleaned = LocalOCRLogic.cleanRecognized(lines)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.busy = false
            defer { self.app?.idle.wake() }
            guard !cleaned.isEmpty else {
                self.app?.speak("画像から文字が見つかりませんでした。")
                return
            }
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(cleaned, forType: .string)
            let preview = LocalOCRLogic.previewText(cleaned)
            self.app?.speak("文字を読み取ってコピーしました：\n\(preview)", hold: 10)
            if let bridge = self.app?.meltypeBridge, bridge.isMeltypeInstalled, !bridge.isMeltypeRunning {
                self.app?.bubbleActions.offer(.ocrMeltypeResult(text: cleaned))
            } else {
                self.app?.bubbleActions.offer(.aiReply(text: cleaned))
            }
        }
    }
}
