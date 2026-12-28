# Meltype for Mac × Sobapal 連携ガイド

Meltype for Mac の入力メニューで「補助アプリとの連携」を ON にすると（既定は OFF）、両方が動いている間だけ連携します。OFF のとき・片方だけのときは、単体の動きになります。

## 渡すもの・渡さないもの

通り道は macOS の `DistributedNotificationCenter` です。送り主を確かめられず、中身は同じ利用者のほかのアプリも受け取れます。だから、**打った文字・選んだ文字・登録する語は、どちらの向きにも渡しません。**

- Meltype から受け取るもの: 入力欄の位置、変換中かどうか、使っているアプリの種類とバンドル ID、入力モード、確定した文字の数、Zenzai とライブ変換の状態
- Sobapal から送るもの: Sobapal がいること（`ping`）と、状態の問い合わせ（`health_ping`）
- 一覧は `Sources/MeltypeBridgeLogic.swift` の `MeltypeBridgePolicy` にあります。足すときは、文字を載せないこと、受け取った知らせで窓・AI への送信を起こさないことを確かめてください。

## 使えるもの

| 機能 | 実装 |
|---|---|
| 入力欄の横への移動、候補の窓をよける | `TypeFollow.swift`、`MeltypeBridgeGeometry` |
| 入力モードの表示 | `MeltypeTrueMode`、`InputModeBadgeBox` |
| Zenzai の変換中にキャラの描画を休む | `IdleGovernor.setMeltypeYield` |
| 執筆リズムに合わせて声かけを控える（文字は受け取らない） | `MeltypeFlowState` |
| Meltype と一緒に動く、Zenzai の取得の進み具合 | `MeltypeLink.swift`、`zenzai.json` の監視 |
| キープを Meltype の専門用語集のファイルに書く | `MeltypeKeepSyncLogic`。初めは Meltype 辞書の「専門用語集」で「Sobapal キープ」を ON にする |

## いまは使えないもの

直前に打った文の AI 変換と差し替え、吹き出しでの意味・書き間違い・登録提案、小窓での語句登録、学習、再変換、差し戻し、設定の切り替え、専門用語集の自動切り替え、Zenzai の自動セーフモード、貼り付け前の自動確定、動いている Meltype への用語集の取り込み。Meltype の入力メニューか Meltype 辞書から操作してください。文章を選んでからの AI 変換は使えます（アクセシビリティの許可が要ります）。
