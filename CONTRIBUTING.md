# Contributing to Sobapal（そばパル）for Mac

開発への参加・バグ報告・改善提案を歓迎します！

## 開発環境

* macOS 13 (Ventura) 以降 / Apple Silicon（arm64）
* Xcode Command Line Tools（`swiftc`）
* 任意: Python 3 + `ffmpeg`（キャラシート補間・生成ツール使用時）

## ビルドと起動

```bash
# アプリを build/deskpet.app にビルド
./build.sh

# ~/Applications/deskpet.app へ入れ替えて起動
./build.sh install
```

## テストの実行

本プロジェクトは「画面や OS 状態から切り離した純粋ロジック（`// PURE-BEGIN` 〜 `// PURE-END`）」を中心に単体テストを整備しています。変更を加えたら関連テストと `test_changes_doc.sh` を必ず実行してください。

```bash
# 主要テストスイート一括実行
for t in \
  test_input_mode test_pocket test_local_ocr test_session_dots test_ambient_ring \
  test_quiet_opt test_hover_history test_perf test_motion test_clock test_clock_editor \
  test_assist test_keep test_ai test_guard test_fx test_touch test_work \
  test_type_follow test_meltype_link test_changes_doc test_lines
do
  echo "=== $t ==="
  bash "tools/${t}.sh" || exit 1
done
```

## 設計・PR ガイドライン

1. **プライバシー・最小権限の厳守**: 画面収録・入力監視・不要なネットワーク通信を増やさないこと。
2. **純粋ロジックの分離**: 判定・座標計算・状態遷移は `// PURE-BEGIN` 〜 `// PURE-END` 内に切り出し、対応するテストを追加すること。
3. **ドキュメント整合テストの遵守**: `StudioPrefs` の設定キーや `docs/`・`README.md` の安全表現を変更する場合は、必ず `bash tools/test_changes_doc.sh` が通ることを確認すること。
4. **個人素材の除外**: `work/` 配下の個人用キャラ絵や `build/` 成果物はコミットしないでください（`.gitignore` 対象）。
