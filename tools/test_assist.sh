#!/bin/bash --noprofile
# assist 担当（案 14 休憩・15 吹き出しボタン・17 よく使うもの・18 呼ぶと来る・20 朝のひとこと）の純粋部分のテスト
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/assist
{ echo "import Foundation"; echo "import CryptoKit"
  for f in Companion BreakCare Summon Launcher BubbleActions Morning Weather Chat; do
    [ -f Sources/$f.swift ] && awk '/PURE-BEGIN/{p=1;next}/PURE-END/{p=0}p' Sources/$f.swift
  done
  awk '/PURE-BEGIN/{p=1;next}/PURE-END/{p=0}p' Sources/Memo.swift
  sed -n '/^struct Memo: Codable/,/^}/p' Sources/Memo.swift
  cat tools/test_assist.swift; } > build/assist/main.swift
swiftc -O Sources/Lines.swift build/assist/main.swift -o build/assist/test_assist 2>&1 | head -40
build/assist/test_assist
# 配線の確認（S1）：Companion の声かけが、試験した預かりの判定（BreakLogic.route）を通り、邪魔しないモード中・隠れている間を held に渡していること
grep -q 'BreakLogic.route(action: r.action' Sources/Companion.swift && grep -q 'held: app.quiet.holding || app.mo.concealed' Sources/Companion.swift \
  && echo "OK 14 Companion は BreakLogic.route を通っている（邪魔しないモード中は預かる）" \
  || { echo "NG 14 Companion が BreakLogic.route を通っていない"; exit 1; }
# 配線の確認：Desktop.swift の PetKeys が、試験した判定の関数を通っていること（元の「ちょうど 3 つ」に戻っていないこと）
grep -q 'SummonLogic.keysActive(registered: refs.count)' Sources/Desktop.swift && grep -q 'SummonLogic.summonReady(registered: refs.count)' Sources/Desktop.swift \
  && grep -q 'SummonLogic.mustRegister(index: i)' Sources/Desktop.swift && echo "OK 18 PetKeys は SummonLogic の判定を通っている" \
  || { echo "NG 18 PetKeys が SummonLogic の判定を通っていない（Desktop.swift）"; exit 1; }
grep -q 'app.bubbleActions.offer(.aiReply(text: reply))' Sources/Chat.swift \
  && grep -q 'BubbleActionLogic.bubbleMatches(notice: n' Sources/BubbleActions.swift \
  && grep -q 'BubbleActionLogic.canReplace(current: cur, with: n)' Sources/BubbleActions.swift \
  && echo "OK sec3 AI返答の吹き出しボタン配線が通っている" \
  || { echo "NG sec3 AI返答の吹き出しボタン配線が抜けている"; exit 1; }
grep -q 'app.bubbleActions.offer(.aiTransform(text: reply))' Sources/Chat.swift \
  && grep -q 'case .replaceSelection(let text):' Sources/BubbleActions.swift \
  && echo "OK secD 選択テキストAI変換・差し替え配線が通っている" \
  || { echo "NG secD 選択テキストAI変換・差し替え配線が抜けている"; exit 1; }
