# Meltype for Mac × Sobapal 連携ガイド（20 機能）

Meltype for Mac と Sobapal の **両方が起動している間だけ自動でパワーアップ** し、**片方だけ起動・片方だけインストールしているときは設定を触らずに綺麗な単体動作へ戻る** ローカル連携システムです。

## 設計原則

- **設定切替不要の自動フォールバック**:
  - Meltype 不在時・別 IME 切替時：Sobapal は自動で標準の AX 版 `TypeFollow`・TIS 版 `InputModeBadge`・通常 `IdlePause`・通常の選択/クリップボード AI 変換へ戻ります。
  - Sobapal 不在時・強制終了時：Meltype は通知生成をスキップし、一時上書き（Zenzai バイパス・アプリ別一時専門用語集）を即座に解除。UI 委譲は 180〜200ms の Ack タイムアウトで Meltype 標準 UI（`AnnotationPanel` / `SuggestionHint` / `osascript`）へ自動フォールバックします。
- **プライバシー絶対遵守**:
  - ネットワーク・ローカルポートは一切使用せず、同一ユーザー内の macOS `DistributedNotificationCenter` と `0600` / `flock` ファイル共有のみを使います。
  - パスワード欄（`IsSecureEventInputEnabled()`）では座標・状態・文字を一切送受信しません。
  - 常時イベント（キャレット・障害物・モード・執筆リズム）に打った文字列は含めません。

## 実装済み 20 連携機能一覧

| # | 機能 | 主な実装箇所 |
|---|---|---|
| 1 | IMK イベント駆動キャレット座標配信（AX 不要・Chrome/Electron 対応） | `MeltypeIME/CompanionBridge.swift`, `Sources/TypeFollow.swift` |
| 2 | 候補バー・5列格子・意味・ヒントの障害物矩形回避 | `MeltypeBridgeGeometry.bestTarget`, `InputController.currentObstacleFrames` |
| 3 | Zenzai GPU 推論 × SpriteKit `IdlePause` 協調休止 | `Converter.onZenzaiInferring`, `IdleGovernor.setMeltypeYield` |
| 4 | システム負荷・バッテリー・離席連動 Zenzai 自動セーフモード＆復帰先読み | `MeltypeLoadPolicy`, `Converter.setZenzaiBypass`, `Away.noteAwayWoke` |
| 5 | `withMeltype` の完全イベント駆動化（セッション＆ライフサイクル連動） | `MeltypeLinkBox.notifyBridgeLifecycle` / `notifyBridgeSession` |
| 6 | 実効入力モードバッジ（コード自動英数・アプリ別 OFF・かな・Zenzai 状態） | `MeltypeTrueMode.toBadge`, `InputModeBadgeBox.showMeltypeTrueMode` |
| 7 | Zenzai モデル取得＆Meltype 更新の足元リング＆頭上ドット表示 | `AmbientRingLogic.Kind.meltypeDownload`, `SessionDots`, `zenzai.json` 監視 |
| 8 | 日英自動修正（確定し直し）リアクション＆ワンクリック差し戻し | `BubbleNotice.meltypeRecommit`, `InputController.handleBridgeUndoRecommit` |
| 9 | 候補の意味・書き間違い（「もしかして」）のキャラ吹き出し統合（180ms Ack 保証） | `CompanionBridge.offerMeaning` / `offerMisspelling`, `BubbleNotice.meltypeMisspelling` |
| 10 | 脱 `osascript`！Sobapal ネイティブ小窓での高速「クイック語句登録」 | `MeltypeQuickAddController`, `CompanionBridge.offerQuickAdd` |
| 11 | 前面アプリ連動「専門用語集（`EnabledTermDomains`）」実行時一時切替 | `TermDomains.SetRuntimeExtraDomains`, `MeltypeDomainRouterLogic` |
| 12 | ローカル OCR → AI 固有名詞抽出 → Meltype 自作専門用語集インポート | `LocalOCRBox`, `MeltypeOCRTermsLogic`, `MeltypeBridgeBox.extractAndImportOCRTerms` |
| 13 | Meltype 辞書の登録提案の区切りお知らせ＆吹き出し 1 クリック承認 | `BubbleNotice.meltypeSuggestion`, `MeltypeBridgeBox.maybeOfferPendingSuggestion` |
| 14 | 2 本指クロック／メニューで日英強制学習＆「判定を調べる（⌘4）」起動 | `meltype-learn-en`, `meltype-learn-jp`, `meltype-judge`, `MeltypeDictionary` 外部タブ切替 |
| 15 | Meltype 専用内蔵クロックアクションパック（10 種） | `ClockLogic.deskpetActions`, `MeltypeBridgeBox.performClockAction` |
| 16 | AI 差し替え＆Keep すぐ貼り付けの未確定文字衝突ガード | `MeltypeBridgeBox.prepareForPaste`, `InputController.handleBridgePreparePaste` |
| 17 | ドラッグ選択なしで「いま打った 1 文」を AI 変換 → IMK 直接差し替え | `Chat.transformSelection`, `InputController.handleBridgeRecentText` / `ReplaceRecentText` |
| 18 | Sobapal `Keep` 定型文 × Meltype 自作専門用語集（`terms-user-50ba0001.txt`）自動同期 | `MeltypeKeepSyncLogic`, `MeltypeBridgeBox.syncKeeps` |
| 19 | 執筆リズム連動の集中フロー保護＆休憩ケア延期（文字内容ゼロ） | `WritingRhythmTracker`, `MeltypeFlowState`, `DailyStats.typingBusy`, `Companion.breakCheck` |
| 20 | Studio 設定「一般」内 Meltype 連携ヘルスチェック＆一括メンテナンス | `StudioMeltype.swift`, `MeltypeBridgeCard` |
