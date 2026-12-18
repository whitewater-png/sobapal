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
has   "P7 リセットの確認：コマンドの許可は消える（よく使うもの・クロックアクション共通。次から 1 本ずつ確認）" Studio.swift "「よく使うもの」とクロックアクションのコマンドの許可は消えます（次から、また 1 本ずつ確認します）"
has   "P7 リセットで消す許可の記録（alsoReset。クロックの clockApproved も）" Studio.swift 'static let alsoReset = ["launcherApproved", "launcherApprovedHash", "clockApproved"]'

# --- 設定の説明の数字が実装と合っているか（直さなかった説明も、値が動いたら気づけるように）---
awakeH=$(num Awake.swift 's/.*maxHold *= *\([0-9][0-9]*\.*[0-9]*\) *\* *3600.*/\1/p'); awakeH=${awakeH%.*}
has   "数字：眠らせない最長（実装 AwakePure.maxHold=${awakeH} 時間）が説明と同じ" GuardSettings.swift "（${awakeH:-?} 時間まで"
netS=$(num Net.swift 's/.*downAfter *= *\([0-9][0-9]*\).*/\1/p')
has   "数字：ネットの切断（実装 NetPure.downAfter=${netS} 秒）が説明と同じ" GuardSettings.swift "${netS:-?} 秒以上つながらない"
eyeM=$(num BreakCare.swift 's/.*eyeEvery = \([0-9][0-9]*\).*/\1/p')
has   "数字：目の休憩（実装 BreakLogic.eyeEvery=${eyeM} 分）が説明と同じ" AssistCards.swift "${eyeM:-?} 分ごとに"

# --- T07：クロックアクションの新しい画面の文言（設定ページ・許可の説明・メニュー・サブタイトル） ---
# 画面に出る文字（"…" と """…""" の中）だけを取り出す。コメントや名前（変数・関数）は対象にしない
# 文字列の中の文字列（"\(a ? "あなたの" : "")"）も取り出す：外側は、中身をそのまま（\(…) の中の引用符つきで）、内側は別の 1 つとして出す。
# コメント（// と /* */）は読み飛ばす。標準入力から読む
lits_text() { perl -0777 -ne '
  my $s = $_; my $n = length $s; my $i = 0;
  my @st = (["code", "", -1]);          # [種類, たまった文字, かっこの深さ（-1 は一番外側。閉じない）]
  while ($i < $n) {
    my $c = substr($s, $i, 1); my $two = substr($s, $i, 2); my $t = $st[-1];
    if ($t->[0] eq "code") {
      if ($two eq "//") { my $e = index($s, "\n", $i); $i = $e < 0 ? $n : $e; next }
      if ($two eq "/*") { my $e = index($s, "*/", $i + 2); $i = $e < 0 ? $n : $e + 2; next }
      if (substr($s, $i, 3) eq "\"\"\"") { push @st, ["mstr", "", 0]; $i += 3; next }
      if ($c eq "\"") { push @st, ["str", "", 0]; $i++; next }
      if ($t->[2] >= 0) {
        my $sink = $st[-2];
        if ($c eq "(") { $t->[2]++ }
        elsif ($c eq ")") { $t->[2]--; if ($t->[2] == 0) { $sink->[1] .= ")"; pop @st; $i++; next } }
        $sink->[1] .= $c;
      }
      $i++; next;
    }
    if ($two eq "\\(") { $t->[1] .= $two; push @st, ["code", "", 1]; $i += 2; next }
    if ($c eq "\\") { $t->[1] .= $two; $i += 2; next }
    my $closes = $t->[0] eq "str" ? ($c eq "\"") : (substr($s, $i, 3) eq "\"\"\"");
    if ($closes) {
      print $t->[1], "\n"; pop @st; $i += $t->[0] eq "str" ? 1 : 3;
      if ($st[-1][0] eq "code" && $st[-1][2] >= 0) { $st[-2][1] .= "\"" . $t->[1] . "\"" }
      next;
    }
    if ($t->[0] eq "str" && $c eq "\n") { pop @st; $i++; next }      # 閉じていない 1 行の文字列は捨てる
    $t->[1] .= $c; $i++;
  }'; }
lits() { case "$1" in
  Studio.swift|Desktop.swift) grep -iE 'clock|クロック|右ボタン' "Sources/$1" | lits_text ;;      # 大きなファイルは、クロック関連の行だけ
  *) lits_text < "Sources/$1" ;;
esac; }
has_lit()   { if lits "$2" | grep -qF -- "$3"; then pass "$1"; else fail "$1（Sources/$2 の画面の文字に「$3」が無い）"; fi; }
lacks_lit() { if lits "$2" | grep -qF -- "$3"; then fail "$1（Sources/$2 の画面の文字に「$3」が残っている）"; else pass "$1"; fi; }
has   "T07 設定ページ：許可は強い、と書く" StudioClock.swift "この許可は強いものです"
has   "T07 設定ページ：心配なときは、ほかの種類だけをお使いください" StudioClock.swift "ほかの種類だけをお使いください"
has   "T07 設定ページ：キーの定番を選ぶメニューの名前は「定番のキー」" StudioClock.swift 'Menu("定番のキー")'
lacks "T07 設定ページ：旧メニュー名「よく使う」（「よく使うもの」の近い言い換え）が無い" StudioClock.swift 'Menu("よく使う")'
has   "T07 設定ページ：キー欄の説明に書き方（cmd・ctrl・opt）を添える" StudioClock.swift "⌘（cmd）か ⌃（ctrl）を含む組み合わせ・Return などに ⌘（cmd）・⌃（ctrl）・⌥（opt）のどれか 1 つを付けた組み合わせ"
# コメントの中の文字では通らない確認（行の「//」より前に、その文字がある行だけを数える）。元の行をコメントに残して中身を差し替える壊し方を見逃さないため
# 見るのは「//」のコメントだけ。「/* */」・文字列の中・到達しない行（return のあと・#if false）は見えない（限界）。文字は環境変数で渡す（awk -v だと、バックスラッシュが解釈される）
code_has() { LIT="$2" awk '{ lit = ENVIRON["LIT"]; i = index($0, lit); if (i > 0 && substr($0, 1, i - 1) !~ /\/\//) f = 1 } END { exit f ? 0 : 1 }' "$1"; }   # $1 のファイルの、コメントでない所に、文字 $2 がある（0＝ある）
has_code() { if code_has "Sources/$2" "$3"; then pass "$1"; else fail "$1（Sources/$2 の、コメントでない所に「$3」が無い）"; fi; }
has_code "U01 実装：許可の問い合わせの既定は macOS の AXIsProcessTrusted()（許可が無いのに、あると答えない）" ClockLogic.swift "static var trusted: Bool { AXIsProcessTrusted() }"
has_code "U01 実装：ClockBox の許可の既定は ClockKeys.trusted（確認用アプリの試験は差し替えるので、既定がここで固まっていることを見る）" Clock.swift "var trusted: () -> Bool = { ClockKeys.trusted }"
has_code "U01 実装：キーを送る既定は ClockKeys.post" Clock.swift 'var sendKey: (ClockChord) -> Bool = { ClockKeys.post($0) }'
has_code "U01 実装：post は、ClockLayout.send（試験で確かめる）に、前にいる配列・キーボードの種類・実際の送り先（cghidEventTap）を渡す" ClockLogic.swift 'ClockLayout.send(c, layoutData: ClockLayout.currentLayoutData, currentLayoutData: ClockLayout.frontLayoutData, keyboardType: UInt32(LMGetKbdType()), post: { $0.post(tap: .cghidEventTap) })'
has_code "T10 実装：前にいるのが自分なら、キーを送らず、「Deskpet が前に出ているので送りませんでした。」と知らせる（コメントに残した行では通らない）" Clock.swift 'if self.selfIsFront() { self.notice("「\(e.name)」のキーは、Deskpet が前に出ているので送りませんでした。'
# has_code 自体の確認（一時ファイルで。本物のソースの言い回しに頼らない）：コメントの中だけにある文字は不合格、コードにある文字は合格、無い文字は不合格、バックスラッシュと $ を含む文字も見つける
hc_tmp=$(mktemp "${TMPDIR:-/tmp}/hc.XXXXXX")
printf '%s\n' 'let a = 1   // 元の行：let hidden = "Z1"' 'let note = "N(\(x)) $0"' '// let alone = "Z2"' 'let live = "Y(\(e.name))"   // 注' > "$hc_tmp"
code_has "$hc_tmp" 'let a = 1' && pass "Y02 has_code（自己確認）：コードにある文字は見つかる" || fail "Y02 has_code（自己確認）：コードにある文字が見つからない"
code_has "$hc_tmp" 'hidden' && fail "Y02 has_code（自己確認）：行の後ろのコメントにだけある文字（元の行を残す壊し方）を見つけてしまう" || pass "Y02 has_code（自己確認）：行の後ろのコメントにだけある文字は、見つからない"
code_has "$hc_tmp" 'alone' && fail "Y02 has_code（自己確認）：行ぜんぶがコメントの行を見つけてしまう" || pass "Y02 has_code（自己確認）：行ぜんぶがコメントの行は、見つからない"
code_has "$hc_tmp" 'ZZZ' && fail "Y02 has_code（自己確認）：どこにも無い文字を見つけてしまう（見つからなくても通す壊れ方）" || pass "Y02 has_code（自己確認）：どこにも無い文字は、見つからない"
code_has "$hc_tmp" 'let note = "N(\(x)) $0"' && pass "Y02 has_code（自己確認）：バックスラッシュと \$ を含む文字も、そのまま見つかる（awk -v にすると壊れる）" || fail "Y02 has_code（自己確認）：バックスラッシュと \$ を含む文字が見つからない"
code_has "$hc_tmp" 'Y(\(e.name))' && pass "Y02 has_code（自己確認）：行の途中までがコードで、後ろにコメントがある行の、コード側の文字は見つかる" || fail "Y02 has_code（自己確認）：コード側の文字が見つからない（行の後ろにコメントがあるとき）"
rm -f "$hc_tmp"
has_code "U01 実装：ASCII の配列は TISCopyCurrentASCIICapableKeyboardLayoutInputSource、前にいる配列は TISCopyCurrentKeyboardLayoutInputSource から取る（取り違えない）" ClockLogic.swift "guard let src = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),"
has_code "U01 実装：前にいる配列は、TISCopyCurrentKeyboardLayoutInputSource から取る" ClockLogic.swift "guard let src = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),"
# 5 件の判断（S-15・S-07・S-11・S-13・T06）の実装の要。コメントに残した行では通らない
has_code "S-11 実装：左ボタンでキャラをつかんでいる間（押している・ドラッグ中）の右ボタンは、クロックを始めない（今までどおりメニュー）" main.swift 'guard clockEnabled?() == true, !e.modifierFlags.contains(.control), !pressed, !dragging, onClockDown != nil else {'
has_code "S-13 実装：begin で、壊れた一覧の一言を出す（10 分に 1 回・出せたときだけ枠を使う）" Clock.swift 'if let msg = ClockLogic.brokenNotice(loaded), ClockLogic.noticeDue(last: lastBrokenNoticeAt, now: now()), notice(msg) { lastBrokenNoticeAt = now() }'
has_code "S-15 実装：クロックの確認の画面は、クロック用の文（fromClock: true）" Clock.swift 'var confirmScript: (LauncherEntry) -> Bool = { LauncherBox.askConfirm($0, fromClock: true) }'
has_code "S-15 実装：クロックからコマンドを動かすときは、クロックの記録と、クロック用の確認の画面を渡す" Clock.swift 'app?.launcher.run(e, approvalKey: ClockLogic.approvedKey, confirm: confirmScript)'
has_code "S-15 実装：Launcher は、許可の記録を、渡された置き場からだけ読む" Launcher.swift 'let approved = app?.defaults.stringArray(forKey: approvalKey) ?? []'
has_code "S-15 実装：Launcher は、許可の記録を、渡された置き場にだけ書く" Launcher.swift 'app?.defaults.set(LauncherLogic.approved(adding: mark, to: approved), forKey: approvalKey)'
has_code "S-15 実装：メニューの既定は launcherApproved（クロックの記録を使わない）" Launcher.swift 'func run(_ e: LauncherEntry, approvalKey: String = LauncherBox.approvedKey, confirm: ((LauncherEntry) -> Bool)? = nil) -> Bool {'
has_code "S-15 実装：クロックの記録の名前は clockApproved" ClockLogic.swift 'static let approvedKey = "clockApproved"'
has_code "B6-02 実装：クロック用の確認の本文は、クロックから出すときだけ（fromClock を本文へ渡す）" Launcher.swift 'a.informativeText = LauncherLogic.approvalMessage(e, fromClock: fromClock)'
has_code "R6-01 実装：吹き出しを出せるのは、邪魔しないモードでも、上書き禁止の知らせ中でもないときだけ" Clock.swift 'guard let app, ClockLogic.canNotice(quiet: app.quiet.holding, locked: app.bubble.locked) else { return false }'
has_code "R6-02 実装：一覧が読めないときは、入力欄も書きかけも触らない（最後に読めた内容と比べる）" StudioClock.swift 'if old != slots[selected] { loadDraft() }'
has_code "R6-02 実装：最後に読めた内容を覚える（読めないときは更新しない）" StudioClock.swift 'lastGood = l.slots'
has_code "R6-04 実装：方向を切り替える前に、読み直す（外から書き換えられた方向の古い書きかけを戻さない）" StudioClock.swift 'reload()                                              // ページを開いたまま'
has_code "R6-05 実装：最後に読めた内容が変わった方向の書きかけは捨てる" StudioClock.swift 'private func dropStaleDrafts() { drafts = drafts.filter { $0.value.base == lastGood[$0.key] } }'
has_code "8 回目 実装：入力欄の「保存済み」は、最後に読めた内容（読めない間に、空に見えて書きかけが消えない）" StudioClock.swift 'let s = lastGood[i]; return (s?.name ?? "", s?.kind ?? "", s?.target ?? "")'
has_code "8 回目 実装：書きかけの数も、最後に読めた内容を基準に数える" StudioClock.swift 'var otherDraftCount: Int { drafts.filter { $0.key != selected && $0.value.base == lastGood[$0.key] }.count }'
has_code "R8-01 実装：「この方向に設定」の元（dirty）は、入力欄と同じ、最後に読めた内容と比べる（読めない間に、触っていない入力欄で設定できない）" StudioClock.swift 'var dirty: Bool { check.entry != lastGood[selected] }'
has_code "R9-01 実装：「この方向に設定」のボタンは、入力が保存済みの内容とちがうときだけ押せる（読めない間に、触っていない入力欄で押せない配線）" StudioClock.swift '.disabled(r.entry == nil || !e.dirty)'
has_code "R9-04 実装：読めない間だけ、押せない理由をフォームの下に 1 行出す" StudioClock.swift 'if e.unreadable {'
has_code "R9-04 実装：その 1 行の言い方（入力欄は最後に読めたときの内容・変えて設定するとこの方向だけの一覧になる・元は別名で残る）" StudioClock.swift '一覧（clock.json）が読めないので、入力欄は、最後に読めたときの内容です（読めたことが無いときは空です）。変えるまでは「この方向に設定」は押せません。変えて設定すると、この方向だけの一覧になります（元のファイルは、別の名前で残します）。'
has_code "B6-06 実装：見本で入力の途中の内容が消えるときは、成功の知らせに書く" StudioClock.swift '。入力の途中だった内容は、見本に入れ替わりました'
has   "S-07 画面：書きかけの案内は、「まだ設定していません」と、戻ると続きから書けることを言う" StudioClock.swift "（まだ設定していません。その方向へ戻ると続きから書けます）"
has_code "T06 前提：ダイヤルのラベルの置き場所は、半径の 0.70 倍（試験の labelDist と同じ）" StudioClock.swift 'labelR = R * 0.70'
has_code "S-07 実装：方向を切り替えるとき、変えた入力は、最後に読めた内容を基準にして、書きかけとして取っておく" StudioClock.swift 'if fieldsChanged { drafts[selected] = Draft(base: lastGood[selected], name: name, kind: kind, target: target) } else { drafts[selected] = nil }'
has_code "S-07 実装：戻ってきたら、最後に読めた内容が変わっていないときだけ、書きかけを戻す" StudioClock.swift 'if let d = drafts.removeValue(forKey: selected), d.base == lastGood[selected] {'
has   "S-07 画面：ほかの方向にも書きかけがあることを知らせる" StudioClock.swift "ほかの方向にも、書きかけが"
has   "T07 許可の説明（最初に出す画面）も、設定ページと同じ書き方（cmd・ctrl・opt を添え、どれか 1 つと読める）" Clock.swift "⌘（cmd）か ⌃（ctrl）を含む組み合わせ・Return などに ⌘（cmd）・⌃（ctrl）・⌥（opt）のどれか 1 つを付けた組み合わせ"
lacks "T07 許可の説明に、「⌘⌃⌥ をぜんぶ付ける」とも読める旧い言い方が残っていない" Clock.swift "Return などに ⌘⌃⌥ を付けた組み合わせ"
has   "T07 許可の説明：英字と数字は、いまのキー配列で探して送る（見つからなければ送らない）" Clock.swift "英字と数字は、いま使っているキー配列で、その文字が出るキーを探して送ります（見つからないときは送りません）"
has   "T07 入力欄のエラー文：英字・数字は「⌘（cmd）か ⌃（ctrl）」と、書き方を添えて言う" ClockLogic.swift "⌘（cmd）か ⌃（ctrl）を含めてください"
has   "T07 入力欄のエラー文：Return などは「⌘（cmd）・⌃（ctrl）・⌥（opt）のどれか」と、書き方を添えて言う" ClockLogic.swift "⌘（cmd）・⌃（ctrl）・⌥（opt）のどれかを含めてください"
has   "T07 設定ページ：許可の手順は、いったん切って、もう一度入れる" StudioClock.swift "Deskpet のスイッチをいったん切って、もう一度入れてください"
has   "T07 設定ページ：許可は設定のリセットでは変わらない" StudioClock.swift "許可は macOS 側のものなので、設定のリセットでは変わりません"
has   "T07 許可の説明：ただし、この許可は強いものです" Clock.swift "ただし、この許可は強いものです"
has   "T07 許可の説明：許可しなくても、ほかの操作は使える" Clock.swift "許可しなくても、アプリ・フォルダ・ページ・コマンドの操作は使えます"
has   "T07 メニューの行は「クロックアクションを設定…」" Clock.swift 'withTitle: "クロックアクションを設定…"'
has   "T07 設定ページのサブタイトルは「右ボタンを押したまま 8 方向の操作」" Studio.swift '"右ボタンを押したまま 8 方向の操作"'
lacks "T07 旧サブタイトル「右ドラッグで 8 方向の操作」が無い" Studio.swift "右ドラッグで 8 方向の操作"
# U05：許可の説明（Clock.swift の askPermission）・吹き出し・設定ページ・一覧の注意の、安全・許可・データの文を固定する。偽や正反対への書き換えで赤になる
has_lit "U05 許可の説明：打ったキーの内容や画面の中身は読みません、という約束" Clock.swift "Deskpet はキーを送るだけで、打ったキーの内容や画面の中身は読みません。"
has_lit "U05 許可の説明：許可は、システム設定でいつでも外せる。許可しなくても、ほかの 4 種類の操作は使える（1 つの文）" Clock.swift "「許可を求める」を押すと、macOS の案内が出ます。許可は、システム設定の「プライバシーとセキュリティ」→「アクセシビリティ」でいつでも外せます。許可しなくても、アプリ・フォルダ・ページ・コマンドの操作は使えます。"
has_lit "U05 許可の説明：心配なときは、許可せずに、ほかの種類（アプリ・フォルダ・ページ・コマンド）だけをお使いください" Clock.swift "心配なときは、許可せずに、ほかの種類（アプリ・フォルダ・ページ・コマンド）だけをお使いください。"
if perl -0777 -ne 'exit(/a\.addButton\(withTitle: "許可を求める"\); a\.addButton\(withTitle: "あとで"\)\s*\n\s*return a\.runModal\(\) == \.alertFirstButtonReturn/ ? 0 : 1)' Sources/Clock.swift; then pass "U05 許可の説明：1 つ目のボタンは「許可を求める」、2 つ目は「あとで」。戻り値（許可を求めに行く）は 1 つ目のボタンのとき（順を入れ替えると、「あとで」で許可を求めに行く）"; else fail "U05 許可の説明のボタンの順と戻り値（alertFirstButtonReturn）の結びが崩れている（Sources/Clock.swift）"; fi
has_lit "U05 吹き出し：許可が無いとき、設定の「クロックアクション」から、と案内する" Clock.swift "キー操作には、macOS の「アクセシビリティ」の許可が要ります（設定の「クロックアクション」から）。"
has   "U05 吹き出しの「クロックアクション」は、設定のページの実際の名前" Studio.swift 'case .clock: return "クロックアクション"'
has_lit "U05 設定ページ：ほかの種類は、許可なしで動く" StudioClock.swift "ほかの種類は、許可なしで動きます"
has_lit "U05 設定ページ：許可の手順は、ふつうに使う Mac では、まだ確かめていない" StudioClock.swift "（この手順は、ふつうに使う Mac では、まだ確かめていません）"
has_lit "U05 設定ページ：見本を入れた知らせは、上＝コピー、下＝貼り付け" StudioClock.swift "見本を入れました（上＝コピー、下＝貼り付け）"
has_lit "U05 設定ページ：すでに設定があるときは、見本は入れない" StudioClock.swift "すでに設定があるので、見本は入れませんでした（いまの内容を表示しました）"
has_lit "U05 設定ページ：読めなかった中身は、同じフォルダの clock.broken-… に残してある" StudioClock.swift "。読めなかった中身は、同じフォルダの clock.broken-… に残してあります"
has_lit "U05 設定ページ：保存できなかったときは、そう言う" StudioClock.swift "保存できませんでした（"
has_lit "U05 一覧の注意：読めないとき、いま保存すると、元のファイルは別の名前で残す（消える、ではない）" ClockLogic.swift "クロックアクションの一覧を読めませんでした（大きすぎるか、書き方がちがいます）。いま保存すると、元のファイルは別の名前で残します"
has_lit "U05 危ない注意：⌘⌫ は、文章を書くアプリでは 1 行を消すことがある" ClockLogic.swift "Finder では選んだファイルをゴミ箱へ移します。文章を書くアプリでは 1 行を消すことがあります"
has_lit "U05 危ない注意：⌃D は、ターミナルの中の画面が閉じることがある" ClockLogic.swift "ターミナルでは、入力の終わりを送ります（ターミナルの中の画面が閉じることがあります）"
# U08・U10：キーの定番のメニューは、名前が切れない幅にする（固定の幅 90 では「定番の…」と切れた）
has   "U10 設定ページ：キーの定番のメニューは、中身に合わせた幅（.fixedSize()）" StudioClock.swift '}.fixedSize()'
lacks "U10 設定ページ：キーの定番のメニューに、固定の幅（.frame(width: 90)）が残っていない" StudioClock.swift '.frame(width: 90)'

# 取り出しが働いていること（働かないと、下の「無い」確認が何も見ないまま合格してしまう）
# U12：文字列の中の文字列に隠した語も拾う・コメントは拾わない・複数行の文字列を拾う（取り出しの道具そのものの確認）
if printf '%s\n' 'let a = "\(x ? "あなたの" : "")" // "コメントの語"' | lits_text | grep -qF -- "あなたの"; then pass "U12 取り出し：文字列の中の文字列（\"\\(a ? \"あなたの\" : \"\")\"）に隠した語を拾う"; else fail "U12 取り出しが、文字列の中の文字列に隠した語を拾えない"; fi
if printf '%s\n' 'let a = "\(x ? "あなたの" : "")" // "コメントの語"' | lits_text | grep -qF -- "コメントの語"; then fail "U12 取り出しが、コメントの中の語まで拾っている"; else pass "U12 取り出し：コメントの中の語は拾わない"; fi
if printf '%s\n' 'let a = """' '  1 行目' '  2 行目に「ふつうの語」' '  """' 'let b = "\(f("入れ子"))後ろ"' | lits_text | grep -qF -- "ふつうの語"; then pass "U12 取り出し：複数行の文字列（\"\"\"…\"\"\"）を拾う"; else fail "U12 取り出しが、複数行の文字列を拾えない"; fi
if printf '%s\n' 'let b = "\(f("入れ子"))後ろ"' | lits_text | grep -qF -- "後ろ"; then pass "U12 取り出し：文字列の中の \\(…) のあとの文字も拾う"; else fail "U12 取り出しが、\\(…) のあとの文字を拾えない"; fi
n=$(grep -ciE 'clock|クロック|右ボタン' Sources/Studio.swift); if [ "${n:-0}" -ge 5 ]; then pass "U12 Studio.swift のクロック関連の行（${n} 行）を、画面の文字の取り出しの対象にしている"; else fail "U12 Studio.swift のクロック関連の行が少なすぎる（${n} 行）。取り出しの対象が空になっていないか"; fi
n=$(grep -ciE 'clock|クロック|右ボタン' Sources/Desktop.swift); if [ "${n:-0}" -ge 1 ]; then pass "U12 Desktop.swift のクロック関連の行（${n} 行）を、画面の文字の取り出しの対象にしている"; else fail "U12 Desktop.swift のクロック関連の行が無い。取り出しの対象が空になっていないか"; fi
has_lit "U12 画面の文字の取り出し（Studio.swift のクロック関連の行）が働く" Studio.swift "右ボタンを押したまま 8 方向の操作"
has_lit "U12 画面の文字の取り出し（Studio.swift のリセットの確認）が働く" Studio.swift "「よく使うもの」とクロックアクションのコマンドの許可は消えます"
for spec in "Clock.swift:ただし、この許可は強いものです" "ClockLogic.swift:アプリを終了します" "StudioClock.swift:この許可は強いものです"; do
  f=${spec%%:*}; w=${spec#*:}; has_lit "T07 画面の文字の取り出し（${f}）が働く" "$f" "$w"
done
# 画面の文字に、内部の言い方・あなた・開発の言い方を混ぜない
for f in Clock.swift ClockLogic.swift StudioClock.swift Studio.swift Desktop.swift; do
  for w in "あなた" "fps" "hook" "キャッシュ" "プロセス" "タイマー" "ダイジェスト" "走ります" "走る" "描" "実機" "取りこぼし" "物理キー" "シェル"; do
    lacks_lit "T07 ${f} の画面の文字に「${w}」が無い" "$f" "$w"
  done
done

echo "ok=$ok ng=$ng"
[ "$ng" = 0 ]
