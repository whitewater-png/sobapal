#!/bin/bash --noprofile
# 画面の文言の確認（最終査読の X1〜X17・S1・S6）。設定画面の文字は SwiftUI のソースの中にあるので、ソースを読んで
#   ・直した言い方が入っている／あってはいけない（誤解を生む・内部の）言い方が残っていない
#   ・説明の中の数字が、実装の値と合っている（値を変えたら文言も変える）
# ことを見る。文言を戻す・実装の値だけ変える、のどちらでも落ちる。
set -u
cd "$(dirname "$0")/.."
ok=0; ng=0
pass() { ok=$((ok + 1)); echo "OK $1"; }
fail() { ng=$((ng + 1)); echo "NG $1"; }
has()   { if grep -qF -- "$3" "Sources/$2"; then pass "$1"; else fail "$1（Sources/$2 に「$3」が無い）"; fi; }
lacks() { if grep -qF -- "$3" "Sources/$2"; then fail "$1（Sources/$2 に「$3」が残っている）"; else pass "$1"; fi; }
# 実装の値を読む（見つからなければ空）
num() { sed -n "$2" "Sources/$1" | head -1; }

# --- 中の文言 ---
has   "X1 なかよしの台詞：音ではなく、ようすを見ている" Bond.swift "お仕事をしているようすを見ていると、安心します。"
lacks "X1 なかよしの台詞に「お仕事の音」が無い" Bond.swift "お仕事の音"
has   "X3 かざり：Mac から音が出ているか・マイクやカメラが使われているかだけを見る" FxCards.swift "Mac から音が出ているか、マイクやカメラが使われているかだけを見ます（音も映像も読みません）"
lacks "X3 かざり：「スピーカー」と言わない" FxCards.swift "スピーカーが使われているかどうかだけ"
has   "X4 見出し「通話中も黙る」" GuardSettings.swift 'title: "通話中も黙る"'
lacks "X4 旧見出し「通話中は静かにする」が無い" GuardSettings.swift "通話中は静かにする"
has   "X4 説明：邪魔しないモードがオンのとき・まとめてお知らせ・音や映像は読みません" GuardSettings.swift "邪魔しないモードがオンのとき、マイクやカメラが"
has   "X4 説明：音や映像は読みません" GuardSettings.swift "音や映像は読みません"
has   "X4 邪魔しないモードの説明に通話中が入っている" Studio.swift "画面共有・全画面・集中モード・通話中は黙ります"
callSec=$(num Call.swift 's/.*startAfter = \([0-9][0-9]*\)\..*/\1/p')
has   "X4 数字：通話とみなす秒数（実装 CallPure.startAfter=${callSec}）が説明と同じ" GuardSettings.swift "${callSec:-?} 秒ほど続けて"
has   "X5 見出し「止まっている間は更新を休む」" Studio.swift 'title: "止まっている間は更新を休む"'
lacks "X5 旧見出し「止まっている間は描かない」が無い" Studio.swift 'title: "止まっている間は描かない"'
if grep -E 'key: "(petEco|petEcoBattery|petIdlePause)"' Sources/Studio.swift | grep -q '描'; then fail "X5 省エネ・電池・止まっている間の説明に「描」（内部の言い方）が残っている"; else pass "X5 省エネ・電池・止まっている間の説明に「描」が無い"; fi
has   "S6 かざり：電池で動いているときも省エネなら出さない" FxCards.swift "電池で動いているときも省エネです"
has   "X7 かざり：視差効果を減らす" FxCards.swift "macOS の「視差効果を減らす」"
has   "X7 さわったとき：省エネのときも傾きは出ない" StudioTouch.swift "省エネのときも、傾きは出ません"
has   "X6 打った回数：見出しは「ひとりごとを控える」" StudioBond.swift 'title: "たくさん打っている間は、ひとりごとを控える"'
busy=$(num KeyCount.swift 's/.*busyPerMinute *= *\([0-9][0-9]*\).*/\1/p')
has   "X6 数字：1 分の回数（実装 KeyCountLogic.busyPerMinute=${busy}）が説明と同じ" StudioBond.swift "1 分に ${busy:-?} 回を超える"
has   "X8 ひょっこり：クリックで戻る・Dock の側では使わない" StudioTouch.swift "クリックすると画面の中へ戻ります（隣の画面や Dock がある側では使いません）"
has   "X9 のせるだけ：次の予定も出ると書く" StudioTouch.swift "今日の作業時間や次の予定を小さく出します"
has   "X10 休憩の脚注：メニューの名前と同じ「今日はもう休憩を言わない」" AssistCards.swift "メニューの「今日はもう休憩を言わない」"
has   "X10 メニューの名前" Desktop.swift "今日はもう休憩を言わない"
has   "S1 休憩の脚注：邪魔しないモード中は終わってからお知らせする" AssistCards.swift "邪魔しないモード中は、終わってからお知らせします"
lacks "S1 旧文「邪魔しないモード中は言いません」が無い" AssistCards.swift "邪魔しないモード中は言いません"
lacks "X12 天気の脚注：内部の事情（「市」「都」を付けて探す）を書かない" AssistCards.swift "「市」「都」"
has   "X12 天気の脚注：「ときどき話しかける」がオンのとき" AssistCards.swift "「ときどき話しかける」がオンのとき"
lacks "X13 眠らせない：「止めるのをやめました」が無い" Awake.swift "止めるのをやめました"
has   "X13 眠らせない：「Mac が眠れるようにしました」" Awake.swift "Mac が眠れるようにしました"
lacks "X14 確認の題：「スクリプトを実行しますか」が無い（名前を入れる）" Launcher.swift "スクリプトを実行しますか"
has   "X14 確認の題：「名前」を実行しますか？" Launcher.swift '「\(e.name)」を実行しますか？'
has   "X14 確認の本文：「実行する」を押すと…" Launcher.swift "「実行する」を押すと"
has   "X15 よく使うもの：書き方を見る" Launcher.swift '"書き方を見る"'
has   "X16 誕生日：（設定しなくても大丈夫です）" StudioBond.swift "（設定しなくても大丈夫です）"
has   "X16 誕生日：通話中は言わない" StudioBond.swift "集中モード中・通話中は言わず"
has   "X17 Hermes の完了：おつかれさまです" HermesHook.swift "の作業が終わりました。おつかれさまです。"
if grep -nE '"[^"]*(一緒に|仲良)' Sources/Bond.swift Sources/BondBox.swift | grep -v '^\S*:\s*//' | grep -q .; then fail "X17 なかよしの台詞・メニューをひらがなに揃える（「一緒に」「仲良」が文字列に残っている）"; else pass "X17 なかよしの台詞・メニューはひらがな（いっしょに・なかよく）"; fi

# --- 配線（S2）：1 回きりの空き容量の知らせは、メモ・予定の吹き出しが出ていても捨てられない（lock: true） ---
has   "S2 空き容量の知らせは lock: true（1 回きりなので捨てられない）" Drop.swift 'disk_low5", "保存先の空きが 5 GB を切りました。") ?? ""), hold: 12, lock: true)'

# --- P7：リセットの確認の本文に、スクリプトの許可も消えることを書く（消えるキーは StudioPrefs.alsoReset） ---
has   "P7 リセットの確認：スクリプトの許可は消える（次から 1 本ずつ確認）" Studio.swift "「よく使うもの」のスクリプトの許可は消えます（次から、また 1 本ずつ確認します）"
has   "P7 リセットで消す許可の記録（alsoReset）" Studio.swift 'static let alsoReset = ["launcherApproved", "launcherApprovedHash"]'

# --- 設定の説明の数字が実装と合っているか（直さなかった説明も、値が動いたら気づけるように）---
awakeH=$(num Awake.swift 's/.*maxHold *= *\([0-9][0-9]*\.*[0-9]*\) *\* *3600.*/\1/p'); awakeH=${awakeH%.*}
has   "数字：眠らせない最長（実装 AwakePure.maxHold=${awakeH} 時間）が説明と同じ" GuardSettings.swift "（${awakeH:-?} 時間まで"
netS=$(num Net.swift 's/.*downAfter *= *\([0-9][0-9]*\).*/\1/p')
has   "数字：ネットの切断（実装 NetPure.downAfter=${netS} 秒）が説明と同じ" GuardSettings.swift "${netS:-?} 秒以上つながらない"
eyeM=$(num BreakCare.swift 's/.*eyeEvery = \([0-9][0-9]*\).*/\1/p')
has   "数字：目の休憩（実装 BreakLogic.eyeEvery=${eyeM} 分）が説明と同じ" AssistCards.swift "${eyeM:-?} 分ごとに"

echo "ok=$ok ng=$ng"
[ "$ng" = 0 ]
