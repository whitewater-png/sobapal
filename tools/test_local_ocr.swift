// LocalOCRLogic と Apple Vision ローカル OCR のテスト
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

var failures = 0
func check(_ cond: Bool, _ msg: String, line: Int = #line) {
    if !cond {
        print("FAIL [L\(line)]: \(msg)")
        failures += 1
    }
}

// 1. isImage(url:)
for ext in ["png", "PNG", "jpg", "jpeg", "JPEG", "webp", "heic", "HEIF", "tiff", "tif", "bmp", "gif"] {
    let url = URL(fileURLWithPath: "/tmp/sample.\(ext)")
    check(LocalOCRLogic.isImage(url: url), "isImage should be true for .\(ext)")
}
for ext in ["txt", "pdf", "mp4", "mov", "swift", "json", ""] {
    let url = URL(fileURLWithPath: ext.isEmpty ? "/tmp/noext" : "/tmp/sample.\(ext)")
    check(!LocalOCRLogic.isImage(url: url), "isImage should be false for .\(ext)")
}

// 2. languages()
check(LocalOCRLogic.languages() == ["ja-JP", "en-US"], "languages should be [ja-JP, en-US]")

// 3. cleanRecognized(_:maxLength:)
check(
    LocalOCRLogic.cleanRecognized(["  Hello  ", "", "   ", "\tWorld\n\n  Deskpet  \r\n"]) == "Hello\nWorld\nDeskpet",
    "cleanRecognized should trim whitespace, drop blank lines, and normalize newlines"
)
check(
    LocalOCRLogic.cleanRecognized(["", "   ", "\n\r\n"]) == "",
    "cleanRecognized should return empty string for blank input"
)
check(
    LocalOCRLogic.cleanRecognized(["abcdefghij"], maxLength: 5) == "abcde",
    "cleanRecognized should truncate to maxLength"
)
check(
    LocalOCRLogic.cleanRecognized(["abc"], maxLength: 0) == "",
    "cleanRecognized with maxLength 0 should return empty"
)

// 4. previewText(_:limit:)
check(
    LocalOCRLogic.previewText("1行目\n2行目\n\n  3行目  ", limit: 70) == "1行目 2行目 3行目",
    "previewText should collapse newlines and spaces into single spaces"
)
let longText = String(repeating: "あ", count: 80)
let prev = LocalOCRLogic.previewText(longText, limit: 20)
check(prev.count == 20 && prev.hasSuffix("…"), "previewText should truncate to limit with ellipsis: got \(prev.count)")
check(LocalOCRLogic.previewText("abc", limit: 3) == "abc", "previewText should not truncate exact limit")
check(LocalOCRLogic.previewText("abcd", limit: 1) == "…", "previewText limit=1 should return ellipsis")
check(LocalOCRLogic.previewText("abcd", limit: 0) == "", "previewText limit=0 should return empty")

// 5. プログラム生成した文字画像に対する Apple Vision OCR テスト
func renderTextImage(_ text: String, width: Int = 800, height: Int = 200) -> CGImage? {
    let cs = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }
    // 白背景
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

    // 黒文字を CoreText で描画
    let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 64, nil)
    let attrs: [CFString: Any] = [
        kCTFontAttributeName: font,
        kCTForegroundColorAttributeName: CGColor(red: 0, green: 0, blue: 0, alpha: 1)
    ]
    let attrStr = CFAttributedStringCreate(nil, text as CFString, attrs as CFDictionary)!
    let line = CTLineCreateWithAttributedString(attrStr)
    ctx.textMatrix = .identity
    ctx.textPosition = CGPoint(x: 40, y: 76)
    CTLineDraw(line, ctx)
    return ctx.makeImage()
}

if let cgImage = renderTextImage("HELLO DESKPET 2026") {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    request.recognitionLanguages = LocalOCRLogic.languages()
    let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
    do {
        try handler.perform([request])
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        let cleaned = LocalOCRLogic.cleanRecognized(lines)
        check(cleaned.uppercased().contains("HELLO"), "Vision OCR should recognize HELLO (got: '\(cleaned)')")
        check(cleaned.uppercased().contains("DESKPET"), "Vision OCR should recognize DESKPET (got: '\(cleaned)')")
        check(cleaned.contains("2026"), "Vision OCR should recognize 2026 (got: '\(cleaned)')")
    } catch {
        check(false, "Vision OCR threw error: \(error)")
    }
} else {
    check(false, "Failed to generate test CGImage")
}

// 6. 空（真っ白）画像に対して文字が見つからないこと
if let blank = renderTextImage("") {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    request.recognitionLanguages = LocalOCRLogic.languages()
    let handler = VNImageRequestHandler(cgImage: blank, options: [:])
    do {
        try handler.perform([request])
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        let cleaned = LocalOCRLogic.cleanRecognized(lines)
        check(cleaned.isEmpty, "Blank image should yield empty OCR text (got: '\(cleaned)')")
    } catch {
        check(false, "Vision OCR on blank image threw error: \(error)")
    }
}

if failures > 0 {
    print("FAIL: \(failures) test(s) failed")
    exit(1)
}
print("PASS: test_local_ocr")
