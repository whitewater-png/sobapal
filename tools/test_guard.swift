var ok = 0, ng = 0
func check(_ t: String, _ c: Bool) { if c { ok += 1; print("OK \(t)") } else { ng += 1; print("NG \(t)") } }

// ===== 案 7 通話中は静かに =====
/// (秒, 使用中か) の列を順に流して、各時点の「通話中か」を返す
func runCall(_ seq: [(Double, Bool?)]) -> [Bool] {
    var s = CallPure.State()
    return seq.map { CallPure.step(&s, using: $0.1, now: $0.0) }
}
// 4 秒おきに 60 秒使用 → 45 秒を超えた時点から通話中
let useSeq: [(Double, Bool?)] = stride(from: 0.0, through: 60, by: 4).map { ($0, true) }
let r1 = runCall(useSeq)
check("通話: 44 秒まで通話中でない", zip(useSeq, r1).filter { $0.0.0 < 45 }.allSatisfy { !$0.1 })
check("通話: 45 秒以上続いたら通話中", zip(useSeq, r1).filter { $0.0.0 >= 48 }.allSatisfy { $0.1 })
check("通話: ちょうど 45 秒で通話中", runCall([(0, true), (45, true)]) == [false, true])
check("通話: 44.9 秒ではまだ", runCall([(0, true), (44.9, true)]) == [false, false])
// 途中で止まると数え直し
check("通話: 30 秒で止まって再開 → 数え直し", runCall([(0, true), (30, true), (32, false), (36, true), (70, true), (82, true)]) == [false, false, false, false, false, true])
// 解除は止まって 20 秒
let r2 = runCall([(0, true), (50, true), (52, false), (60, false), (71.9, false), (72, false), (80, false)])
check("通話: 止まって 20 秒未満はまだ通話中", r2[2] && r2[3] && r2[4])
check("通話: 止まって 20 秒で解除", !r2[5] && !r2[6])
check("通話: 20 秒以内に再開すれば続く", runCall([(0, true), (50, true), (52, false), (60, true), (75, false), (90, false), (96, true)]) == [false, true, true, true, true, true, true])
// 4 時間以上
let long = runCall([(0, true), (50, true), (4 * 3600 - 4, true), (4 * 3600, true), (4 * 3600 + 8, true), (5 * 3600, true)])
check("通話: 4 時間までは通話中", long[1] && long[2])
check("通話: 4 時間以上ずっと使用中なら当てにしない", !long[3] && !long[4] && !long[5])
check("通話: 当てにしない後に止まれば、また新しい通話を数える", runCall([(0, true), (50, true), (4 * 3600, true), (4 * 3600 + 4, false), (4 * 3600 + 10, true), (4 * 3600 + 60, true)]) == [false, true, false, false, false, true])
// 不明は通話中とみなさない
check("通話: 不明は通話中でない", runCall([(0, true), (50, true), (54, nil), (58, true)]) == [false, true, false, false])
check("通話: 不明のあとは数え直し", runCall([(0, nil), (10, nil)]) == [false, false])
// 仮想の機器
check("仮想: transport virtual", CallPure.isVirtual(name: "なにか", transport: 0x7669_7274))
check("仮想: transport aggregate", CallPure.isVirtual(name: "なにか", transport: 0x6772_7570))
for n in ["BlackHole 2ch", "ZoomAudioDevice", "Loopback Audio", "Krisp Microphone", "Microsoft Teams Audio", "複数出力装置", "OBS Virtual Camera"] {
    check("仮想: 名前 \(n)", CallPure.isVirtual(name: n, transport: nil))
}
check("実機: 内蔵マイクは仮想でない", !CallPure.isVirtual(name: "MacBook Proのマイク", transport: 0x626C_746E))
check("実機: FaceTime HD カメラは仮想でない", !CallPure.isVirtual(name: "FaceTime HDカメラ", transport: nil))
typealias D = CallPure.Device
check("集計: 仮想だけが使用中なら使用中でない", CallPure.anyInUse([D(name: "BlackHole 2ch", transport: nil, running: true), D(name: "MacBook Proのマイク", transport: nil, running: false)]) == false)
check("集計: 実機が使用中なら使用中", CallPure.anyInUse([D(name: "BlackHole 2ch", transport: nil, running: false), D(name: "USB Mic", transport: nil, running: true)]) == true)
check("集計: 全部読めなければ不明", CallPure.anyInUse([D(name: "USB Mic", transport: nil, running: nil)]) == nil)
check("集計: 機器が無ければ不明", CallPure.anyInUse([]) == nil)
check("集計: 仮想しか無ければ不明", CallPure.anyInUse([D(name: "BlackHole 2ch", transport: nil, running: true)]) == nil)
check("合成: 片方が使用中なら使用中", CallPure.combine(audio: false, camera: true) == true && CallPure.combine(audio: true, camera: nil) == true)
check("合成: 片方だけ読めて未使用なら未使用", CallPure.combine(audio: nil, camera: false) == false)
check("合成: 両方不明なら不明", CallPure.combine(audio: nil, camera: nil) == nil)
// 監督の判断 a：入出力一体の機器（AirPods など）は、プロセスごとの入力で確かめる
check("入力の補正: 機器が使用中でも、どのプロセスも入力していなければ使用中でない（音楽だけ）", CallPure.refineAudio(devices: true, processInput: false) == false)
check("入力の補正: 機器が使用中で、どこかのプロセスが入力していれば使用中", CallPure.refineAudio(devices: true, processInput: true) == true)
check("入力の補正: プロセスの値が読めない（14.2 未満など）なら機器の値のまま", CallPure.refineAudio(devices: true, processInput: nil) == true)
// F8：読めなかったプロセスが多いときは「音楽だけ」と決めつけない（通話アプリのプロセスが読めなかったのかもしれない）
check("プロセスの入力: 1 つでも入力していれば true（読めないものが混じっていても）", CallPure.processInputVerdict([0, 1, nil, nil, nil]) == true && CallPure.processInputVerdict([nil, 2]) == true)
check("プロセスの入力: 読めたものが全部 0 で、読めないのが半分以下なら false（音楽だけ）", CallPure.processInputVerdict([0, 0, 0]) == false && CallPure.processInputVerdict([0, 0, nil, nil]) == false && CallPure.processInputVerdict([0, nil]) == false)
check("プロセスの入力: 読めないのが半分を超えたら nil（機器の値のまま）", CallPure.processInputVerdict([0, nil, nil]) == nil && CallPure.processInputVerdict([0, nil, nil, nil]) == nil)
check("プロセスの入力: 1 つも読めない・一覧が空なら nil", CallPure.processInputVerdict([nil, nil]) == nil && CallPure.processInputVerdict([]) == nil)
check("入力の補正: 機器が使用中でなければ、プロセスの値に関わらず使用中でない", CallPure.refineAudio(devices: false, processInput: true) == false)
check("入力の補正: 機器が不明なら不明", CallPure.refineAudio(devices: nil, processInput: true) == nil)
// 2026-12-20：Hermes がマイクを開き続けて「通話中」になり、吹き出しが全部預かりになった。通話ではないアプリの入力は数えない
check("無視するアプリ: Hermes 本体とヘルパーは数えない", CallPure.isIgnoredInputApp(bundleID: "com.nousresearch.hermes") && CallPure.isIgnoredInputApp(bundleID: "com.nousresearch.hermes.helper"))
check("無視するアプリ: 通話アプリ・名前が似ているだけのものは数える", !CallPure.isIgnoredInputApp(bundleID: "us.zoom.xos") && !CallPure.isIgnoredInputApp(bundleID: "com.nousresearch.hermesx") && !CallPure.isIgnoredInputApp(bundleID: nil) && !CallPure.isIgnoredInputApp(bundleID: ""))
check("無視するアプリ: 利用者が足した識別名も数えない（空文字は無効）", CallPure.isIgnoredInputApp(bundleID: "com.example.dictation.helper", extra: ["com.example.dictation"]) && !CallPure.isIgnoredInputApp(bundleID: "us.zoom.xos", extra: [""]))
// 無視するアプリの入力を 0 に置き換えると、Hermes だけがマイクを開いているときは「入力なし」、Zoom が一緒なら「入力あり」
check("無視するアプリ: Hermes だけが入力 → 通話中にならない", CallPure.refineAudio(devices: true, processInput: CallPure.processInputVerdict([0, 0, 0])) == false)
check("無視するアプリ: Hermes と通話アプリが入力 → 通話中", CallPure.refineAudio(devices: true, processInput: CallPure.processInputVerdict([0, 1, 0])) == true)

// ===== 案 3 の一部 =====
check("Zoom: 起動していないときは走査しない", !QuietPure.needsProcessScan(bundleIDs: ["com.apple.finder", "com.google.Chrome"]))
check("Zoom: us.zoom.xos がいれば走査する", QuietPure.needsProcessScan(bundleIDs: ["com.apple.finder", "us.zoom.xos"]))
check("Zoom: 空の一覧でも落ちない", !QuietPure.needsProcessScan(bundleIDs: []))
var bo = AWBackoff()
check("間引き: 最初は 5 秒", bo.interval == 5)
var seq: [Double] = []
for _ in 0..<14 { seq.append(bo.feed(found: false)) }
check("間引き: 空振り 5 回目までは 5 秒", seq[0..<5].allSatisfy { $0 == 5 })
check("間引き: 6 回続くと 15 秒", seq[5] == 15 && seq[10] == 15)
check("間引き: 12 回続くと 30 秒", seq[11] == 30 && seq[13] == 30)
for _ in 0..<1000 { _ = bo.feed(found: false) }
check("間引き: 30 秒より延びない", bo.interval == 30)
check("間引き: 見つかったら 5 秒に戻る", bo.feed(found: true) == 5)
check("間引き: 戻ったあとは数え直し", bo.feed(found: false) == 5)

// ===== 案 8 見張り中は Mac を眠らせない =====
let uuid = UUID().uuidString
check("見張り判定: ファイルを落とした見張り drop:<UUID>", AwakePure.isRequested(session: "drop:" + uuid))
check("見張り判定: --run", AwakePure.isRequested(session: "run-12345"))
check("見張り判定: --watch-pid", AwakePure.isRequested(session: "pid-77") && AwakePure.isRequested(session: "pid-77-4242"))
check("見張り判定: 形の崩れた pid- は対象外", !AwakePure.isRequested(session: "pid-") && !AwakePure.isRequested(session: "pid-77-") && !AwakePure.isRequested(session: "pid--5")
      && !AwakePure.isRequested(session: "pid-1-2-3") && !AwakePure.isRequested(session: "pid-7x") && !AwakePure.isRequested(session: "pid-7-x"))
// S4：送り主の pid が名前から分からないもの（drop:…・古い形の pid-）は、アプリの中から入れたものだけ数える
check("S4 送り主の pid が分かる名前（run-・file-・pid-見張り先-CLI）と、分からない名前（drop:・古い pid-）", AwakePure.ownerPid(session: "pid-5-4242") == 4242 && AwakePure.ownerPid(session: "pid-5") == nil
      && !AwakePure.countsOnlyInside(session: "run-12") && !AwakePure.countsOnlyInside(session: "file-9") && !AwakePure.countsOnlyInside(session: "pid-5-4242")
      && AwakePure.countsOnlyInside(session: "pid-5") && AwakePure.countsOnlyInside(session: "drop:" + UUID().uuidString) && AwakePure.countsOnlyInside(session: "drop:名前:3")
      && !AwakePure.countsOnlyInside(session: "auto:4242") && !AwakePure.countsOnlyInside(session: "cc-x"))
check("見張り判定: --watch-file", AwakePure.isRequested(session: "file-9001"))
check("見張り判定: ドロップの動作の実行 drop:名前:回数 も対象（監督の判断 b）", AwakePure.isRequested(session: "drop:縮小コピー（横 1280）:3") && AwakePure.isRequested(session: "drop:名前に:コロン:12"))
check("見張り判定: 形の崩れた drop: は対象外", !AwakePure.isRequested(session: "drop:abc") && !AwakePure.isRequested(session: "drop:")
      && !AwakePure.isRequested(session: "drop:名前:") && !AwakePure.isRequested(session: "drop::3") && !AwakePure.isRequested(session: "drop:名前:x"))
check("見張り元の pid: run- と file- だけ（pid- は見張り先の pid なので対象外）", AwakePure.ownerPid(session: "run-123") == 123 && AwakePure.ownerPid(session: "file-77") == 77
      && AwakePure.ownerPid(session: "pid-5") == nil && AwakePure.ownerPid(session: "drop:" + uuid) == nil && AwakePure.ownerPid(session: "run-x") == nil)
check("見張り判定: 自動見張り auto: は対象外", !AwakePure.isRequested(session: "auto:4242"))
check("見張り判定: Claude Code cc- は対象外", !AwakePure.isRequested(session: "cc-3f2a"))
check("見張り判定: 既定の cli は対象外", !AwakePure.isRequested(session: "cli") && !AwakePure.isRequested(session: "?"))
check("見張り判定: 数字でない run-xx は対象外", !AwakePure.isRequested(session: "run-") && !AwakePure.isRequested(session: "run-12a"))


typealias AB = AwakePure.Battery
var aw = AwakePure.State()
func aStep(_ n: Int, _ now: Double, _ b: AB? = nil, enabled: Bool = true) -> AwakePure.Event {
    AwakePure.step(&aw, enabled: enabled, requested: n, now: now, battery: b)
}
check("眠らせない: 見張りが無ければ何もしない", aStep(0, 0) == .none && !aw.held)
check("眠らせない: 見張りができたら持つ", aStep(1, 10) == .acquire && aw.held)
check("眠らせない: 続いている間は何もしない", aStep(2, 20) == .none && aw.held)
check("眠らせない: 見張りが無くなったら放す", aStep(0, 30) == .release && !aw.held)
check("眠らせない: 放した後は何もしない", aStep(0, 40) == .none)
aw = AwakePure.State()
_ = aStep(1, 0)
check("眠らせない: 3 時間の手前では放さない", aStep(1, 3 * 3600 - 1) == .none && aw.held)
check("眠らせない: 3 時間たったら必ず放す", aStep(1, 3 * 3600) == .releaseLimit && !aw.held)
check("眠らせない: 3 時間で放した後は、同じ見張りの間は持ち直さない", aStep(1, 3 * 3600 + 5) == .none && !aw.held && aStep(1, 4 * 3600) == .none)
check("眠らせない: 見張りが全部無くなれば、次の見張りでまた持てる", aStep(0, 4 * 3600 + 10) == .none && aStep(1, 4 * 3600 + 20) == .acquire && aw.held)
aw = AwakePure.State()
check("眠らせない: 設定オフなら持たない", aStep(3, 0, enabled: false) == .none && !aw.held)
_ = aStep(1, 1)
check("眠らせない: 持っている間に設定オフにしたら放す", aStep(1, 5, enabled: false) == .release && !aw.held)
aw = AwakePure.State()
check("電池: 電池駆動で 20% 以上なら持つ", aStep(1, 0, AB(percent: 20, onBattery: true)) == .acquire)
check("電池: 電池駆動で 20% 未満になったら放す", aStep(1, 10, AB(percent: 19, onBattery: true)) == .releaseBattery && !aw.held)
check("電池: 20% 未満のあいだは持ち直さない", aStep(1, 20, AB(percent: 18, onBattery: true)) == .none && !aw.held)
check("電池: 充電器をつなげば持ち直す", aStep(1, 30, AB(percent: 18, onBattery: false)) == .acquire && aw.held)
aw = AwakePure.State()
check("電池: 始めから 10% 未満の電池駆動なら持たない", aStep(1, 0, AB(percent: 9, onBattery: true)) == .none && !aw.held)
check("電池: 電源につないでいれば 5% でも持つ", aStep(1, 5, AB(percent: 5, onBattery: false)) == .acquire)
aw = AwakePure.State()
check("電池: 電池の無い Mac（nil）でも持つ", aStep(1, 0, nil) == .acquire)

// ===== 案 9 見張り中も空き容量を見る =====
var fs = FreeSpaceGuard()
check("空き: 取れなければ何もしない", fs.feed(free: nil) == nil)
check("空き: 5 GB 以上なら言わない", fs.feed(free: 6_000_000_000) == nil && fs.feed(free: 5_000_000_000) == nil)
check("空き: 5 GB を切ったら 1 回だけ言う", fs.feed(free: 4_999_999_999) == .under5 && fs.feed(free: 4_000_000_000) == nil && fs.feed(free: 1_000) == nil)
check("空き: 戻って、また切っても言わない（1 回だけ）", fs.feed(free: 9_000_000_000) == nil && fs.feed(free: 3_000_000_000) == nil)
var fs2 = FreeSpaceGuard(startFree: 4_000_000_000)
check("空き: 開始時にすでに 5 GB 未満なら、5 GB の知らせは続けて言わない", fs2.feed(free: 3_900_000_000) == nil && fs2.feed(free: 1_000_000_000) == nil)
check("空き: 開始時にすでに 5 GB 未満でも、1 GB を切ったら 1 回だけ言う（査読 G12）", fs2.feed(free: 999_999_999) == .under1 && fs2.feed(free: 100_000_000) == nil)
var fs2b = FreeSpaceGuard(startFree: 500_000_000)
check("空き: 開始時に 1 GB 未満なら、そこからは言わない（開始時の注意が出ている）", fs2b.feed(free: 100_000_000) == nil)
var fs3 = FreeSpaceGuard(startFree: 8_000_000_000)
check("空き: 開始時 5〜10 GB なら、あとで切ったときに言う（1 GB では続けて言わない）", fs3.feed(free: 4_000_000_000) == .under5 && fs3.feed(free: 500_000_000) == nil)
var fs4 = FreeSpaceGuard(startFree: nil)
check("空き: 開始時に取れなくても、あとで切れば言う", fs4.feed(free: 1_000_000_000) == .under5)
check("空き: しきい値は 5 GB", FreeSpaceGuard.threshold == 5_000_000_000)

// ===== 案 10 ネットの切断と復帰 =====
var ns = NetPure.State()
func nStep(_ connected: Bool, _ now: Double, muted: Bool = false) -> NetPure.Event { NetPure.step(&ns, connected: connected, now: now, muted: muted) }
check("ネット: つながっている間は何もしない", nStep(true, 0) == .none && nStep(true, 100) == .none)
check("ネット: 切れて 10 秒未満は言わない", nStep(false, 200) == .none && nStep(false, 209.9) == .none)
check("ネット: 10 秒以上切れたら「切れた」", nStep(false, 210) == .down)
check("ネット: 切れたと言った後は繰り返さない", nStep(false, 230) == .none && nStep(false, 600) == .none)
check("ネット: 戻ったら「つながりました」", nStep(true, 650) == .up)
check("ネット: 戻った後は何もしない", nStep(true, 700) == .none)
ns = NetPure.State()
check("ネット: 5 秒だけ切れたら言わない・戻っても言わない", nStep(false, 0) == .none && nStep(false, 5) == .none && nStep(true, 5.5) == .none && nStep(true, 20) == .none)
check("ネット: 切れたと言っていないときは、戻っても言わない", ns.announcedDown == false)
ns = NetPure.State()
_ = nStep(false, 0)
check("ネット: 邪魔しないモード中に 10 秒たったら、言わずに捨てる", nStep(false, 11, muted: true) == .none && ns.dropped)
check("ネット: 捨てた後は、邪魔しないモードが終わっても（まだ切れていても）言わない", nStep(false, 60) == .none && nStep(false, 300) == .none)
check("ネット: 捨てた切断が戻っても言わない", nStep(true, 400) == .none)
check("ネット: 次の切断はまた普通に言う", nStep(false, 500) == .none && nStep(false, 511) == .down)
check("ネット: 言った後、邪魔しないモード中に戻っても言わない（預けない）", nStep(true, 600, muted: true) == .none && ns.announcedDown == false)
// スリープ復帰
ns = NetPure.State()
_ = nStep(false, 90)                                  // 眠る前に切れた
NetPure.woke(&ns, now: 100)
check("ネット復帰: 復帰直後は、切れた時刻を数え直す", ns.downSince == 100 && ns.wakeUntil == 130)
check("ネット復帰: 復帰後 30 秒は言わない", nStep(false, 112) == .none && nStep(false, 129.9) == .none)
check("ネット復帰: 30 秒たってもまだ切れていれば言う", nStep(false, 130) == .down)
ns = NetPure.State()
_ = nStep(false, 0); _ = nStep(false, 10)             // 眠る前に「切れた」と言った
NetPure.woke(&ns, now: 1000)
check("ネット復帰: 復帰直後に戻っても「つながりました」は言わない", nStep(true, 1010) == .none && ns.announcedDown == false)
ns = NetPure.State()
NetPure.woke(&ns, now: 50)
check("ネット復帰: 復帰後 30 秒以内の短い切断は言わない", nStep(true, 51) == .none && nStep(false, 52) == .none && nStep(false, 70) == .none && ns.announcedDown == false)
check("ネット復帰: 復帰後 30 秒を過ぎて 10 秒切れたら言う", nStep(true, 71) == .none && nStep(false, 100) == .none && nStep(false, 110) == .down)
ns = NetPure.State()
check("ネット: 見直す時刻（つながっていれば無し）", NetPure.nextCheck(ns, now: 0) == nil)
_ = nStep(false, 100)
check("ネット: 見直す時刻（切れてから 10 秒後）", abs((NetPure.nextCheck(ns, now: 103) ?? -1) - 7) < 0.001)
NetPure.woke(&ns, now: 104)
check("ネット: 見直す時刻（復帰の 30 秒後に延びる）", abs((NetPure.nextCheck(ns, now: 105) ?? -1) - 29) < 0.001)
_ = nStep(false, 140)
check("ネット: 言った後・捨てた後は見直さない", NetPure.nextCheck(ns, now: 141) == nil)

// ===== 案 29 充電器に反応 =====
var cs = ChargerPure.State()
func cStep(_ plugged: Bool, _ now: Double, day: String = "20261216", muted: Bool = false) -> ChargerPure.Event {
    ChargerPure.step(&cs, plugged: plugged, now: now, day: day, muted: muted)
}
check("充電: 最初は基準を覚えるだけ", cStep(false, 0) == .none && cs.plugged == false)
check("充電: 変わらなければ何もしない", cStep(false, 5) == .none)
check("充電: つないだら ありがとう", cStep(true, 10) == .plugged)
check("充電: 30 秒以内に抜いたら無視", cStep(false, 25) == .none)
check("充電: その直後につないでも無視（30 秒以内）", cStep(true, 40) == .none)
check("充電: 30 秒以上たって抜いたら いってらっしゃい", cStep(false, 100) == .unplugged)
check("充電: ちょうど 30 秒で通る", cStep(true, 130) == .plugged)
cs = ChargerPure.State(); _ = cStep(false, 0)
var heard = 0
for i in 1...20 { if cStep(i % 2 == 1, Double(i) * 60) != .none { heard += 1 } }
check("充電: 1 日 6 回まで（20 回抜き差しして 6 回）", heard == 6)
check("充電: 日が変わると数え直す", cStep(true, 5000, day: "20261217") == .plugged)
cs = ChargerPure.State(); _ = cStep(false, 0)
check("充電: 邪魔しないモード中は言わない（数えない）", cStep(true, 100, muted: true) == .none && cs.count == 0)
check("充電: 言わなくても状態は覚える（次の抜き差しは普通に出る）", cs.plugged == true && cStep(false, 200) == .unplugged)
cs = ChargerPure.State(); _ = cStep(false, 0)
_ = cStep(true, 100, muted: true)
check("充電: 言わなかった変化でも 30 秒の間引きは数える", cStep(false, 110) == .none)
var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
check("充電: 日付のキー", ChargerPure.dayKey(Date(timeIntervalSince1970: 1_797_346_800), calendar: cal) == "20261216")

// ===== 案 12 ダウンロードが終わったら知らせる =====
typealias Snap = DownloadPure.Snapshot
func snap(_ names: [String], _ sizes: [String: Int64] = [:]) -> Snap { Snap(names: Set(names), sizes: sizes) }
check("DL: 途中ファイルの拡張子", ["a.crdownload", "a.part", "a.partial", "a.download", "a.opdownload", "A.CRDOWNLOAD"].allSatisfy { DownloadPure.partialExt($0) != nil })
check("DL: 途中でないファイル", ["a.zip", "crdownload", "a.crdownloads", "a.parted"].allSatisfy { DownloadPure.partialExt($0) == nil })
check("DL: 本体の名前", DownloadPure.finalName("movie.zip.crdownload") == "movie.zip" && DownloadPure.finalName(".crdownload") == nil)
check("DL: Chrome（.crdownload が消えて本体ができた）", DownloadPure.completed(before: snap(["a.zip.crdownload", "x.txt"]), after: snap(["a.zip", "x.txt"])) == ["a.zip"])
check("DL: Firefox（.part）", DownloadPure.completed(before: snap(["a.zip.part"]), after: snap(["a.zip"])) == ["a.zip"])
check("DL: Safari（.download フォルダ）", DownloadPure.completed(before: snap(["a.zip.download"]), after: snap(["a.zip"])) == ["a.zip"])
check("DL: Opera（.opdownload）・.partial", DownloadPure.completed(before: snap(["a.mp4.opdownload", "b.mp4.partial"]), after: snap(["a.mp4", "b.mp4"])) == ["a.mp4", "b.mp4"])
check("DL: 大文字の拡張子", DownloadPure.completed(before: snap(["A.ZIP.CRDOWNLOAD"]), after: snap(["A.ZIP"])) == ["A.ZIP"])
check("DL: まだ途中なら言わない", DownloadPure.completed(before: snap(["a.zip.crdownload"]), after: snap(["a.zip.crdownload"])) == [])
check("DL: 取り消し（途中ファイルだけ消えた）は言わない", DownloadPure.completed(before: snap(["a.zip.crdownload"]), after: snap([])) == [])
check("DL: 途中ファイルが無かった新しいファイルは言わない", DownloadPure.completed(before: snap(["x.txt"]), after: snap(["x.txt", "new.zip"])) == [])
check("DL: Unconfirmed の判定", DownloadPure.isUnconfirmed("Unconfirmed 123456.crdownload") && !DownloadPure.isUnconfirmed("a.zip.crdownload") && !DownloadPure.isUnconfirmed("Unconfirmed 1.part"))
// 査読 G4：Chrome の Unconfirmed 123.crdownload（完了で本名に変わる）
check("DL: Unconfirmed が消えて、新しい普通のファイルが 1 つだけ現れたら、その名前で知らせる", DownloadPure.completed(before: snap(["Unconfirmed 123.crdownload", "x.txt"]), after: snap(["real.zip", "x.txt"])) == ["real.zip"])
check("DL: Unconfirmed がまだあれば言わない", DownloadPure.completed(before: snap(["Unconfirmed 123.crdownload"]), after: snap(["Unconfirmed 123.crdownload", "other.zip"])) == [])
check("DL: Unconfirmed が消えても新しいファイルが無ければ言わない（取り消し）", DownloadPure.completed(before: snap(["Unconfirmed 123.crdownload"]), after: snap([])) == [])
check("DL: 新しいファイルが 2 つ以上なら取り違えないよう言わない", DownloadPure.completed(before: snap(["Unconfirmed 123.crdownload"]), after: snap(["a.zip", "b.zip"])) == [])
check("DL: Unconfirmed が 2 つ同時に消えたら言わない", DownloadPure.completed(before: snap(["Unconfirmed 1.crdownload", "Unconfirmed 2.crdownload"]), after: snap(["a.zip"])) == [])
check("DL: 新しいファイルが途中ファイル（名前が決まった中間の形）なら、まだ言わない", DownloadPure.completed(before: snap(["Unconfirmed 123.crdownload"]), after: snap(["real.zip.crdownload"])) == [])
check("DL: 隠しファイルが現れただけなら言わない", DownloadPure.completed(before: snap(["Unconfirmed 123.crdownload"]), after: snap([".DS_Store"])) == [])
check("DL: 普通の途中ファイルの完了と Unconfirmed の完了が同時でも、取り違えない", DownloadPure.completed(before: snap(["Unconfirmed 9.crdownload", "b.zip.crdownload"]), after: snap(["real.zip", "b.zip"])) == ["b.zip", "real.zip"])
check("DL: Unconfirmed の完了の文", DownloadPure.message(DownloadPure.completed(before: snap(["Unconfirmed 123.crdownload"]), after: snap(["real.zip"]))) == "ダウンロードが終わりました：real.zip")
check("DL: 変化がなければ空", DownloadPure.completed(before: snap(["a", "b.part"]), after: snap(["a", "b.part"])) == [])
check("DL: 隠しファイルは対象外", DownloadPure.completed(before: snap([".a.crdownload"]), after: snap([".a"])) == [])
check("DL: Firefox の空の仮ファイルが先にある（取り消しは大きさが同じ）", DownloadPure.completed(before: snap(["a.zip", "a.zip.part"], ["a.zip": 0]), after: snap(["a.zip"], ["a.zip": 0])) == [])
check("DL: Firefox の空の仮ファイルが先にある（完了は大きさが変わる）", DownloadPure.completed(before: snap(["a.zip", "a.zip.part"], ["a.zip": 0]), after: snap(["a.zip"], ["a.zip": 5000])) == ["a.zip"])
check("DL: 大きさを調べる名前は、途中ファイルとその本体だけ", Set(DownloadPure.interesting(names: ["a.zip", "a.zip.part", "b.txt", "c.mp4", "d.crdownload"], previousPartials: ["c.mp4.crdownload"])) == ["a.zip", "a.zip.part", "c.mp4", "d.crdownload"])
check("DL: 知らせの文（1 件）", DownloadPure.message(["a.zip"]) == "ダウンロードが終わりました：a.zip")
check("DL: 名前は 30 文字まで", DownloadPure.message([String(repeating: "あ", count: 50) + ".zip"]) == "ダウンロードが終わりました：" + String(repeating: "あ", count: 30))
check("DL: 知らせの文（複数）", DownloadPure.message(["a.zip", "b.zip", "c.zip"]) == "ダウンロードが終わりました：a.zip ほか 2 件")
check("DL: 空なら知らせない", DownloadPure.message([]) == nil)
check("DL: 名前の制御文字・改行は除く", DownloadPure.message(["a\nb.zip"]) == "ダウンロードが終わりました：ab.zip")

// ===== 設定キーの既定値（Studio の正本と一致） =====
func bool(_ k: String) -> Bool? { StudioPrefs.defaultValues[k] as? Bool }
check("既定: quietCall は true", bool("quietCall") == true)
check("既定: awakeWhileWatching は true", bool("awakeWhileWatching") == true)
check("既定: netNotice は true", bool("netNotice") == true)
check("既定: chargerNotice は true", bool("chargerNotice") == true)
check("既定: downloadNotice は false（既定オフ）", bool("downloadNotice") == false)

print("ok=\(ok) ng=\(ng)"); exit(ng == 0 ? 0 : 1)
