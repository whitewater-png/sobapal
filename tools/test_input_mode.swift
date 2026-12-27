// InputModeLogic（入力モード表示）の純粋ロジックテスト
var ok = 0, ng = 0
func check(_ name: String, _ cond: Bool) {
    if cond { ok += 1 } else { ng += 1; print("NG:", name) }
}

// 1. Meltype
let meltypeDefault = InputModeLogic.classify(
    sourceID: "io.github.yksr-melt.inputmethod.Meltype",
    localizedName: "Meltype"
)
check("Meltype デフォルトは あ / Meltype / isJapanese / isMeltype",
      meltypeDefault == InputModeLogic.Badge(glyph: "あ", label: "Meltype", isJapanese: true, isMeltype: true))

let meltypeHiragana = InputModeLogic.classify(
    sourceID: "io.github.yksr-melt.inputmethod.Meltype.Hiragana",
    localizedName: "Meltype ひらがな"
)
check("Meltype ひらがなは あ / Meltype / isJapanese / isMeltype",
      meltypeHiragana == InputModeLogic.Badge(glyph: "あ", label: "Meltype", isJapanese: true, isMeltype: true))

let meltypeCase = InputModeLogic.classify(
    sourceID: "IO.GITHUB.YKSR-MELT.INPUTMETHOD.MELTYPE.JAPANESE",
    localizedName: nil
)
check("Meltype 大文字小文字無視で日本語判定",
      meltypeCase == InputModeLogic.Badge(glyph: "あ", label: "Meltype", isJapanese: true, isMeltype: true))

let meltypeASCII = InputModeLogic.classify(
    sourceID: "io.github.yksr-melt.inputmethod.Meltype.ASCII",
    localizedName: "Meltype ASCII"
)
check("Meltype ASCII は A / Meltype 英数 / !isJapanese / isMeltype",
      meltypeASCII == InputModeLogic.Badge(glyph: "A", label: "Meltype 英数", isJapanese: false, isMeltype: true))

let meltypeRoman = InputModeLogic.classify(
    sourceID: "io.github.yksr-melt.inputmethod.Meltype.Roman",
    localizedName: "Meltype Roman"
)
check("Meltype Roman は A / Meltype 英数 / !isJapanese / isMeltype",
      meltypeRoman == InputModeLogic.Badge(glyph: "A", label: "Meltype 英数", isJapanese: false, isMeltype: true))

let meltypeAlpha = InputModeLogic.classify(
    sourceID: "io.github.yksr-melt.inputmethod.Meltype.Alphanumeric",
    localizedName: nil
)
check("Meltype Alphanumeric は A / Meltype 英数 / !isJapanese / isMeltype",
      meltypeAlpha == InputModeLogic.Badge(glyph: "A", label: "Meltype 英数", isJapanese: false, isMeltype: true))

// 2. Kotoeri
let kotoeriHiragana = InputModeLogic.classify(
    sourceID: "com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese",
    localizedName: "ひらがな"
)
check("Kotoeri ひらがな",
      kotoeriHiragana == InputModeLogic.Badge(glyph: "あ", label: "ひらがな", isJapanese: true, isMeltype: false))

let kotoeriKatakana = InputModeLogic.classify(
    sourceID: "com.apple.inputmethod.Kotoeri.RomajiTyping.Japanese.Katakana",
    localizedName: "カタカナ"
)
check("Kotoeri カタカナは ア",
      kotoeriKatakana == InputModeLogic.Badge(glyph: "ア", label: "カタカナ", isJapanese: true, isMeltype: false))

let kotoeriRoman = InputModeLogic.classify(
    sourceID: "com.apple.inputmethod.Kotoeri.RomajiTyping.Roman",
    localizedName: "英字"
)
check("Kotoeri 英字 (Roman) は A / !isJapanese",
      kotoeriRoman == InputModeLogic.Badge(glyph: "A", label: "英字", isJapanese: false, isMeltype: false))

// 3. Google 日本語入力 / ATOK
let googleJa = InputModeLogic.classify(
    sourceID: "com.google.inputmethod.Japanese.base",
    localizedName: "ひらがな (Google)"
)
check("Google IME ひらがな",
      googleJa == InputModeLogic.Badge(glyph: "あ", label: "ひらがな (Google)", isJapanese: true, isMeltype: false))

let googleKatakana = InputModeLogic.classify(
    sourceID: "com.google.inputmethod.Japanese.Katakana",
    localizedName: "カタカナ (Google)"
)
check("Google IME カタカナは ア",
      googleKatakana == InputModeLogic.Badge(glyph: "ア", label: "カタカナ (Google)", isJapanese: true, isMeltype: false))

let googleRoman = InputModeLogic.classify(
    sourceID: "com.google.inputmethod.Japanese.Roman",
    localizedName: "英数 (Google)"
)
check("Google IME 英数 (Roman) は A",
      googleRoman == InputModeLogic.Badge(glyph: "A", label: "英数 (Google)", isJapanese: false, isMeltype: false))

let atokJa = InputModeLogic.classify(
    sourceID: "com.justsystems.inputmethod.atok34.Japanese",
    localizedName: "ATOK"
)
check("ATOK 日本語は あ",
      atokJa == InputModeLogic.Badge(glyph: "あ", label: "ATOK", isJapanese: true, isMeltype: false))

// 4. ABC / US / English
let abc = InputModeLogic.classify(
    sourceID: "com.apple.keylayout.ABC",
    localizedName: "ABC"
)
check("ABC は A / !isJapanese",
      abc == InputModeLogic.Badge(glyph: "A", label: "ABC", isJapanese: false, isMeltype: false))

let us = InputModeLogic.classify(
    sourceID: "com.apple.keylayout.US",
    localizedName: "U.S."
)
check("US は A / !isJapanese",
      us == InputModeLogic.Badge(glyph: "A", label: "U.S.", isJapanese: false, isMeltype: false))

// 5. その他（中国語・韓国語・名前なし）
let chinese = InputModeLogic.classify(
    sourceID: "com.apple.inputmethod.SCIM.ITABC",
    localizedName: "拼音 - 简体"
)
check("中国語は先頭1文字 拼 / !isJapanese",
      chinese == InputModeLogic.Badge(glyph: "拼", label: "拼音 - 简体", isJapanese: false, isMeltype: false))

let korean = InputModeLogic.classify(
    sourceID: "com.apple.inputmethod.Korean.2SetKorean",
    localizedName: "한글"
)
check("韓国語は先頭1文字 한 / !isJapanese",
      korean == InputModeLogic.Badge(glyph: "한", label: "한글", isJapanese: false, isMeltype: false))

let unknownNil = InputModeLogic.classify(
    sourceID: "com.example.unknown.layout",
    localizedName: nil
)
check("その他かつ localizedName なしは 🌐",
      unknownNil == InputModeLogic.Badge(glyph: "🌐", label: "IME", isJapanese: false, isMeltype: false))

// 6. displayDuration
check("displayDuration は 1.6 秒", InputModeLogic.displayDuration == 1.6)

// 7. shouldShow
check("shouldShow: 通常かつ変更あり -> true",
      InputModeLogic.shouldShow(concealed: false, quiet: false, changed: true))
check("shouldShow: 変更なし -> false",
      !InputModeLogic.shouldShow(concealed: false, quiet: false, changed: false))
check("shouldShow: concealed -> false",
      !InputModeLogic.shouldShow(concealed: true, quiet: false, changed: true))
check("shouldShow: quiet -> false",
      !InputModeLogic.shouldShow(concealed: false, quiet: true, changed: true))
check("shouldShow: concealed && quiet -> false",
      !InputModeLogic.shouldShow(concealed: true, quiet: true, changed: true))

// 8. panelOrigin（キャラの頭頂位置＋サイズ連動）
let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
let panelSize = CGSize(width: 100, height: 28)

let centerPet = CGRect(x: 650, y: 300, width: 140, height: 150)
let centerOrigin = InputModeLogic.panelOrigin(petFrame: centerPet, panelSize: panelSize, visibleFrame: screen)
let expectedCenterY = centerPet.minY + centerPet.height * InputModeLogic.defaultHeadRatio + max(2, InputModeLogic.headGap * InputModeLogic.pillScale(for: centerPet.height / 180.0))
check("panelOrigin: キャラ頭頂位置（defaultHeadRatio）のすぐ上中央に配置",
      abs(centerOrigin.x - (centerPet.midX - panelSize.width / 2)) < 0.01 &&
      abs(centerOrigin.y - expectedCenterY) < 0.01)

let customHeadOrigin = InputModeLogic.panelOrigin(petFrame: centerPet, panelSize: panelSize, visibleFrame: screen, headTopY: 410)
check("panelOrigin: 明示 headTopY 指定時はそのすぐ上に配置",
      customHeadOrigin.y > 410 && customHeadOrigin.y <= 416)

// ATOK HalfWidthEiji・inputModeID 判定
let atokEiji = InputModeLogic.classify(
    sourceID: "com.justsystems.inputmethod.atok36.Japanese.HalfWidthEiji",
    localizedName: "半角英字（ATOK）",
    inputModeID: "com.justsystems.inputmethod.atok36.Japanese.HalfWidthEiji"
)
check("ATOK 半角英字は A として判定される", !atokEiji.isJapanese && atokEiji.glyph == "A")

let meltypeModeRoman = InputModeLogic.classify(
    sourceID: "io.github.yksr-melt.inputmethod.Meltype",
    localizedName: "Meltype for Mac",
    inputModeID: "com.apple.inputmethod.Roman"
)
check("Meltype + Roman inputModeID は Meltype 英数として判定される",
      meltypeModeRoman == InputModeLogic.Badge(glyph: "A", label: "Meltype 英数", isJapanese: false, isMeltype: true))

check("shouldShow(sharing): 全画面等でも非共有・表示中・変化ありなら表示",
      InputModeLogic.shouldShow(concealed: false, sharing: false, changed: true)
      && !InputModeLogic.shouldShow(concealed: false, sharing: true, changed: true))

check("pillScale: 0.75〜1.20 にクランプされる",
      InputModeLogic.pillScale(for: 0.5) == 0.75
      && InputModeLogic.pillScale(for: 0.85) == 0.85
      && InputModeLogic.pillScale(for: 2.0) == 1.20)

let leftEdgePet = CGRect(x: -20, y: 300, width: 60, height: 150)
let leftOrigin = InputModeLogic.panelOrigin(petFrame: leftEdgePet, panelSize: panelSize, visibleFrame: screen)
check("panelOrigin: 左端クランプ",
      leftOrigin.x == screen.minX + InputModeLogic.screenMargin)

let rightEdgePet = CGRect(x: 1400, y: 300, width: 60, height: 150)
let rightOrigin = InputModeLogic.panelOrigin(petFrame: rightEdgePet, panelSize: panelSize, visibleFrame: screen)
check("panelOrigin: 右端クランプ",
      rightOrigin.x == screen.maxX - panelSize.width - InputModeLogic.screenMargin)

let topEdgePet = CGRect(x: 650, y: 780, width: 140, height: 150)
let topOrigin = InputModeLogic.panelOrigin(petFrame: topEdgePet, panelSize: panelSize, visibleFrame: screen)
check("panelOrigin: 上端クランプ",
      topOrigin.y == screen.maxY - panelSize.height - InputModeLogic.screenMargin)

let bottomEdgePet = CGRect(x: 650, y: -200, width: 140, height: 150)
let bottomOrigin = InputModeLogic.panelOrigin(petFrame: bottomEdgePet, panelSize: panelSize, visibleFrame: screen)
check("panelOrigin: 下端クランプ",
      bottomOrigin.y == screen.minY + InputModeLogic.screenMargin)

print("input_mode: ok=\(ok) ng=\(ng)")
exit(ng == 0 ? 0 : 1)
