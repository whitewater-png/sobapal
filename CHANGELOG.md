# Changelog

All notable changes to **Sobapal（そばパル）for Mac** (formerly Deskpet) are documented in this file.

## [1.2.0] - 2026-12-27

正式公開に向けたブランド名 **Sobapal（そばパル）** の採用とともに、Meltype 連携・操作性・実用機能・省電力性を大幅に強化しました。

### ✨ Added
* **Meltype と一緒に動く（`withMeltype`）**: Meltype が起動している間だけキャラが現れ、使っていない間はそっと隠れる連動モード（[`docs/WITH_MELTYPE.md`](docs/WITH_MELTYPE.md)）。
* **入力モード表示（`InputModeBadge`）**: 入力ソース切替時（Meltype / かな / 英数 / ATOK 等）にキャラの頭頂位置・サイズに合わせてピル型バッジを 1.6 秒表示（`deliverImmediately`・2 段確認・権限不要）。
* **トラックパッド 2 本指スライド対応（クロックアクション）**: 物理押し込み不要で 2 本指スライドから 8 方向クロックアクションを起動可能（ナチュラルスクロール自動判定）。
* **クロックアクションの拡張**:
  * 内蔵アクション 11 種（`chat`, `keep-clipboard`, `keep-paste`, `pomodoro`, `memo`, `hide`, `ai-clipboard`, `ai-polish`, `ai-translate`, `ocr-clipboard`, `pocket`）を追加。
  * 前面アプリ別プロファイル（`clock.json` の `"apps"`）と、設定画面（`StudioClock`）からの GUI 編集に対応。
* **選択文の 1 振り AI 変換 → 1 クリック差し替え**: 吹き出し下の「差し替え」「コピー」「キープ」ボタンから入力欄を直接書き換え可能。クリップボード AI 依頼（要約・翻訳・校正）および直近 30 件の **AI 返答全文履歴ウィンドウ** を追加。
* **キャラの「ポケット」**: ファイルを最大 10 件まで一時預かりし、フローティング小窓から別アプリへ直接ドラッグアウト可能（「全部ドラッグ」ハンドル付き）。
* **完全ローカル OCR（Apple Vision）**: ドロップ画像・クリップボード画像から日本語・英語をオフラインで文字起こししてコピー。
* **頭上マルチドット＆足元アンビエント進捗リング**: 複数セッション（Claude Code / Hermes / 見張り）の色ドット並列表示＆クリック復帰、ポモドーロ／5 分前メモの足元リング表示。
* **キープ強化**: 「クリップボードからキープ」および各キープの「すぐ貼り付け」を追加。
* **ホバー情報＆ドロッププリセット拡充**: ホバーにポモドーロ残り時間・見張り進捗を追加。ドロップ見本に WAV/MP3 抽出・LUFS 計測・PNG 変換を追加。

### ⚡ Performance & Optimization
* **窓乗り（Perch）中の描画休止（`IdlePause`）対応**: SpriteKit 毎フレームフックから独立したアダプティブタイマー（静止中 5Hz / 移動直後 30Hz）へ移行し、常駐 CPU を大幅削減。
* **待機・非表示タイマーの省電力化**: `backupTimer` の動的減速、`AwayWatch` の起床中 10 秒化、`MeltypeLink` の `NSWorkspace` 通知併用、`Quiet` のアプリ/Space 切替通知による走査間引き、非表示中の `TypeFollow` / `Effects` スキップを実装。

### 🐛 Fixed
* 入力モードバッジ・頭上マルチドットの配置を `petHeadTopY`（実際の頭頂座標）と `petScale` に連動。
* 非アクティブ常駐時の TIS 通知欠落や ATOK 半角英字誤判定を修正。
* `Quiet` 状態変化時の頭上ドット表示更新・非表示化時の残像消去を修正。

## [1.1.0] - 2026-12-14
* マルチプロバイダ AI 会話対応（OpenRouter / OpenAI / Gemini / Anthropic / DeepSeek / Groq / NVIDIA NIM / LM Studio / Ollama / カスタム）、ログインキーチェーンでの API キー管理、概算料金・予算ガード・代替先フォールバックを追加（[`docs/DESKPET_1_1.md`](docs/DESKPET_1_1.md)）。
* 30 の改善（省エネ・通話中自動ミュート・スリープ抑止・ネット監視・充電器反応・吹き出しボタン・よく使うもの・ひょっこり・投げ・季節小物・表情など）を追加（[`docs/CHANGES_30.md`](docs/CHANGES_30.md)）。
* クロックアクション（8 方向ジェスチャ）と入力欄のそばへ行く（Type Follow）を追加。

## [1.0.0] - 2026-12-12
* 設定画面（Studio）、通知履歴（Inbox）、性格・台詞・キャラ管理、グローバルショートカット、基本検証テスト群を整備（[`docs/DESKPET_1.md`](docs/DESKPET_1.md)）。

## [0.4.0] - 2026-12-11
* 60fps/30fps なめらか描画、16 列コマ補間、邪魔しないモード、離席スリープ、ファイルドロップ見張り、自動見守り、カレンダー通知を追加。

## [0.3.0] - 2026-12-10
* 視線追従、Claude Code フック連携、ポモドーロ、Mac の調子監視、窓乗り（Perch）、メモ、キープ、ローカル LLM 会話を追加。
