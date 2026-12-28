// MeltypeBridgeLogic（Meltype for Mac × Sobapal 20 連携機能）の純粋ロジックテスト
import Foundation
import CoreGraphics

var ok = 0, ng = 0
func check(_ name: String, _ c: Bool, _ detail: String = "") {
    if c { ok += 1 } else { ng += 1; print("NG:", name, detail) }
}

// 1. 設定の既定値と JSON ラウンドトリップ（既定で全自動連携オン）
do {
    let def = MeltypeBridgeConfig()
    check("既定で全自動連携オン", def.autoZenzaiSafeMode && def.autoDomainRouting && def.bubbleHints && def.nativeQuickAdd && def.ambientSuggestions && def.recommitReaction && def.keepDictionarySync && def.flowProtection && def.zenzaiGpuYield)
    let encoded = def.encode()
    check("エンコード・デコード一致", encoded != nil && MeltypeBridgeConfig.decode(encoded) == def)
    check("壊れた JSON は既定へフォールバック", MeltypeBridgeConfig.decode(Data("{broken".utf8)) == def)
}

// 2. キャレット鮮度（#1）と障害物回避（#2）
do {
    let snap = MeltypeCaretSnapshot(rect: CGRect(x: 500, y: 600, width: 1, height: 18), obstacles: [], typing: true, composing: true, zenzaiActive: true, bundleID: "com.google.Chrome", receivedAt: 100)
    check("キャレット鮮度内", snap.isFresh(now: 103.5))
    check("キャレット鮮度切れ", !snap.isFresh(now: 104.5))

    let screen = CGRect(x: 0, y: 0, width: 1440, height: 875)
    let pet = CGSize(width: 120, height: 130)
    let caret = CGRect(x: 500, y: 600, width: 1, height: 18)
    let field = CGRect(x: 0, y: 100, width: 1440, height: 700)
    let basePos = TypeFollowLogic.target(field: field, caret: caret, size: pet, visible: screen)
    let noObsPos = MeltypeBridgeGeometry.bestTarget(field: field, caret: caret, size: pet, visible: screen, obstacles: [])
    check("障害物なしは TypeFollowLogic.target と完全一致", basePos == noObsPos)

    // 右下位置（545, 446）に候補ウィンドウ（520, 420, 260, 170）を置くと別象限へ回避する
    let candBar = CGRect(x: 520, y: 420, width: 260, height: 170)
    let avoided = MeltypeBridgeGeometry.bestTarget(field: field, caret: caret, size: pet, visible: screen, obstacles: [candBar])
    check("候補バーと重ならない位置へ回避", avoided != nil && avoided != basePos)
    if let p = avoided {
        let petRect = CGRect(origin: p, size: pet)
        check("回避後のキャラ矩形は候補バーと交差しない", !petRect.intersects(candBar), "\(petRect) vs \(candBar)")
    }
}

// 3. 実効モードバッジ（#6）
do {
    let codeEn = MeltypeTrueMode(effectiveMode: "codeAutoRoman", zenzaiState: "off", zenzaiBypassed: false, bundleID: "com.microsoft.VSCode").toBadge()
    check("コード自動英数は A / Meltype コード英数", codeEn.glyph == "A" && !codeEn.isJapanese && codeEn.isMeltype && codeEn.label.contains("コード"))
    let offApp = MeltypeTrueMode(effectiveMode: "disabled", zenzaiState: "off", zenzaiBypassed: false, bundleID: "com.game").toBadge()
    check("アプリ別 OFF は — / Meltype OFF", offApp.glyph == "—" && offApp.label.contains("OFF"))
    let zReady = MeltypeTrueMode(effectiveMode: "jp", zenzaiState: "ready", zenzaiBypassed: false, bundleID: nil).toBadge()
    check("Zenzai ON 稼働中は あ / Meltype Z", zReady.glyph == "あ" && zReady.isJapanese && zReady.label.contains("Z"))
    let zBypass = MeltypeTrueMode(effectiveMode: "jp", zenzaiState: "bypass", zenzaiBypassed: true, bundleID: nil).toBadge()
    check("Zenzai 高負荷退避中は省電力表示", zBypass.label.contains("省電力"))
    let zSusp = MeltypeTrueMode(effectiveMode: "jp", zenzaiState: "suspended", zenzaiBypassed: false, bundleID: nil).toBadge()
    check("Zenzai 安全弁停止中は警告表示", zSusp.label.contains("Z停止"))
}

// 4. zenzai.json / update.json 読み取り（#7）
do {
    let dl = MeltypeZenzaiFileState.decode(Data(#"{"state":"downloading","progress":64}"#.utf8))
    check("downloading 64% -> 0.64", dl?.downloadFraction() == 0.64)
    let ready = MeltypeZenzaiFileState.decode(Data(#"{"state":"ready"}"#.utf8))
    check("ready -> downloadFraction nil", ready?.downloadFraction() == nil && ready?.isSuspendedOrFailed == false)
    let slow = MeltypeZenzaiFileState.decode(Data(#"{"state":"slow","error":"遅い"}"#.utf8))
    check("slow -> isSuspendedOrFailed true", slow?.isSuspendedOrFailed == true)
    let upd = MeltypeUpdateFileState.decode(Data(#"{"enabled":true,"notifiedVersion":"1.6.0"}"#.utf8))
    check("update.json 読み取り", upd?.enabled == true && upd?.notifiedVersion == "1.6.0")
}

// 5. システム負荷 → Zenzai 自動セーフモード判定（#4）
do {
    check("通常時はバイパスしない", !MeltypeLoadPolicy.evaluate(memPressure: 1, memUsage: 0.5, cpu: 0.2, battery: 80, onBattery: false, heavyJobActive: false).shouldBypass)
    check("重い処理（Premiere/ffmpeg）中はバイパス", MeltypeLoadPolicy.evaluate(memPressure: 1, memUsage: 0.4, cpu: 0.2, battery: 100, onBattery: false, heavyJobActive: true).shouldBypass)
    check("メモリ逼迫（>=2）はバイパス", MeltypeLoadPolicy.evaluate(memPressure: 2, memUsage: 0.6, cpu: 0.2, battery: 100, onBattery: false, heavyJobActive: false).shouldBypass)
    check("電池駆動 20% 以下はバイパス", MeltypeLoadPolicy.evaluate(memPressure: 1, memUsage: 0.5, cpu: 0.1, battery: 18, onBattery: true, heavyJobActive: false).shouldBypass)
    check("充電中 18% はバイパスしない", !MeltypeLoadPolicy.evaluate(memPressure: 1, memUsage: 0.5, cpu: 0.1, battery: 18, onBattery: false, heavyJobActive: false).shouldBypass)
}

// 6. 前面アプリ → 専門用語集分野ルーティング（#11）
do {
    let rules = MeltypeDomainRouterLogic.defaultRules
    check("Premiere Pro バージョン付き ID -> video", MeltypeDomainRouterLogic.domains(for: "com.adobe.PremierePro.26", rules: rules) == ["video"])
    check("VS Code -> ai, it", MeltypeDomainRouterLogic.domains(for: "com.microsoft.VSCode", rules: rules) == ["ai", "it"])
    check("Mail -> business", MeltypeDomainRouterLogic.domains(for: "com.apple.mail", rules: rules) == ["business"])
    check("無関係アプリ -> 空", MeltypeDomainRouterLogic.domains(for: "com.apple.TextEdit", rules: rules).isEmpty)
    check("ワイルドカードルール", MeltypeDomainRouterLogic.domains(for: "com.mycorp.cad.pro", rules: ["com.mycorp.cad*": ["civil"]]) == ["civil"])
}

// 7. Keep → Meltype 自作専門用語集変換（#18）
do {
    let t = Date(timeIntervalSince1970: 1_000_000)
    let keeps = [
        Keep(id: "1", text: "めーる:ryo@example.com", created: t),
        Keep(id: "2", text: "お疲れさまです。", created: t),
        Keep(id: "3", text: "複数行の\nメモはスキップ", created: t),
    ]
    let entries = MeltypeKeepSyncLogic.entries(from: keeps)
    check("明示読みと自動読みきーぷいちの両方が出る", entries.contains { $0.reading == "めーる" && $0.word == "ryo@example.com" } && entries.contains { $0.reading == "きーぷいち" && $0.word == "ryo@example.com" })
    check("2 件目はきーぷにで登録", entries.contains { $0.reading == "きーぷに" && $0.word == "お疲れさまです。" })
    check("複数行は安全にスキップ", !entries.contains { $0.word.contains("複数行") })
    let rendered = MeltypeKeepSyncLogic.renderTermFile(entries: entries)
    check("ヘッダ形式が Meltype 自作専門用語集と一致", rendered.hasPrefix("# 名称: Sobapal キープ\n# 出典: 自作\n"))
}

// 8. OCR テキスト → 専門用語抽出パース（#12）
do {
    check("プロンプト生成", MeltypeOCRTermsLogic.extractionPrompt(ocrText: "Sobapal と Meltype の連携") != nil && MeltypeOCRTermsLogic.extractionPrompt(ocrText: "   ") == nil)
    let aiReply = """
    <think>思考過程は除去される</think>
    ソバパル\tSobapal
    めるたいぷ:Meltype
    あ\t1文字読みは除外
    # コメント行は除外
    めるたいぷ\tMeltype
    """
    let pairs = MeltypeOCRTermsLogic.parsePairs(aiReply)
    check("カタカナ読みをひらがな化し重複・不正行を除外", pairs.count == 2 && pairs[0].reading == "そばぱる" && pairs[0].word == "Sobapal" && pairs[1].reading == "めるたいぷ" && pairs[1].word == "Meltype", "\(pairs)")
    let doc = MeltypeOCRTermsLogic.renderDomainFile(title: "会議資料", pairs: pairs)
    check("用語集ファイル出力", doc.contains("# 名称: 会議資料\n# 出典: 自作\nそばぱる\tSobapal\n"))
}

// 9. 執筆リズム・フロー保護（#19）
do {
    var flow = MeltypeFlowState()
    let now = Date()
    let p1 = flow.update(phase: .flowing, commits: 4, chars: 20, now: now)
    check("flowing 開始時は paused 遷移でない & isFlowingNow true", !p1 && flow.isFlowingNow)
    let p2 = flow.update(phase: .paused, commits: 0, chars: 0, now: now.addingTimeInterval(5))
    check("flowing -> paused 遷移を検知 & isFlowingNow false", p2 && !flow.isFlowingNow)
}

// 10. 分散通知で送るもの・受けるもの（ほかのアプリも受け取れるので、文字を載せない）
do {
    check("送る命令は health_ping だけ", MeltypeBridgePolicy.sentCommands == ["health_ping"])
    check("吹き出し・登録の窓を引き受けると名乗らない", !MeltypeBridgePolicy.capabilities.contains("bubbleHints") && !MeltypeBridgePolicy.capabilities.contains("quickAdd"))
    for kind in ["recent_text_reply", "replace_recent_result", "suggestions_ready", "hint_meaning", "hint_misspelling", "quick_add_request", "command_result", "recommit", "paste_ready", "update_offer"] {
        check("知らせ \(kind) は受けない", !MeltypeBridgePolicy.acceptedEvents.contains(kind))
    }
    check("版は数字と点だけ", MeltypeBridgePolicy.version("1.5.0") == "1.5.0" && MeltypeBridgePolicy.version("偽の案内") == nil && MeltypeBridgePolicy.version("5\u{301}") == nil && MeltypeBridgePolicy.version(String(repeating: "1", count: 21)) == nil && MeltypeBridgePolicy.version(nil) == nil)
    check("判定の強さは決まった 4 つだけ", MeltypeBridgePolicy.detectionLevel("Balanced") == "Balanced" && MeltypeBridgePolicy.detectionLevel("偽の案内") == nil)
    check("受ける知らせは 8 種類", MeltypeBridgePolicy.acceptedEvents.count == 8)
}

// 11. AI 変換は、⌘C で新しく読めた選択だけを送る（前からのクリップボードは送らない）
do {
    check("選択を読めたら送る", ChatLogic.selectionToTransform(copied: "本文", changed: true) == "本文")
    check("クリップボードが変わらなければ送らない", ChatLogic.selectionToTransform(copied: "前からある中身", changed: false) == nil)
    check("空・空白だけなら送らない", ChatLogic.selectionToTransform(copied: nil, changed: true) == nil && ChatLogic.selectionToTransform(copied: " \n", changed: true) == nil)
}

print("meltype_bridge: ok=\(ok) ng=\(ng)")
exit(ng == 0 ? 0 : 1)
