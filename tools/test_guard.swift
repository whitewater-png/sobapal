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
check("見張り判定: --watch-pid", AwakePure.isRequested(session: "pid-77"))
check("見張り判定: --watch-file", AwakePure.isRequested(session: "file-9001"))
check("見張り判定: ドロップの動作の実行 drop:名前:回数 は対象外", !AwakePure.isRequested(session: "drop:縮小コピー:3"))
check("見張り判定: UUID 風でない drop: は対象外", !AwakePure.isRequested(session: "drop:abc") && !AwakePure.isRequested(session: "drop:"))
check("見張り判定: 自動見張り auto: は対象外", !AwakePure.isRequested(session: "auto:4242"))
check("見張り判定: Claude Code cc- は対象外", !AwakePure.isRequested(session: "cc-3f2a"))
check("見張り判定: 既定の cli は対象外", !AwakePure.isRequested(session: "cli") && !AwakePure.isRequested(session: "?"))
check("見張り判定: 数字でない run-xx は対象外", !AwakePure.isRequested(session: "run-") && !AwakePure.isRequested(session: "run-12a"))
check("見張り判定: UUID の後ろに足した drop: は対象外", !AwakePure.isRequested(session: "drop:" + uuid + ":1"))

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
check("空き: 取れなければ何もしない", !fs.feed(free: nil))
check("空き: 5 GB 以上なら言わない", !fs.feed(free: 6_000_000_000) && !fs.feed(free: 5_000_000_000))
check("空き: 5 GB を切ったら 1 回だけ言う", fs.feed(free: 4_999_999_999) && !fs.feed(free: 4_000_000_000) && !fs.feed(free: 1_000))
check("空き: 戻って、また切っても言わない（1 回だけ）", !fs.feed(free: 9_000_000_000) && !fs.feed(free: 3_000_000_000))
var fs2 = FreeSpaceGuard(startFree: 4_000_000_000)
check("空き: 開始時にすでに 5 GB 未満なら、開始時の注意だけ（続けて言わない）", !fs2.feed(free: 3_900_000_000))
var fs3 = FreeSpaceGuard(startFree: 8_000_000_000)
check("空き: 開始時 5〜10 GB なら、あとで切ったときに言う", fs3.feed(free: 4_000_000_000))
var fs4 = FreeSpaceGuard(startFree: nil)
check("空き: 開始時に取れなくても、あとで切れば言う", fs4.feed(free: 1_000_000_000))
check("空き: しきい値は 5 GB", FreeSpaceGuard.threshold == 5_000_000_000)

// ===== 設定キーの既定値（Studio の正本と一致） =====
func bool(_ k: String) -> Bool? { StudioPrefs.defaultValues[k] as? Bool }
check("既定: quietCall は true", bool("quietCall") == true)
check("既定: awakeWhileWatching は true", bool("awakeWhileWatching") == true)

print("ok=\(ok) ng=\(ng)"); exit(ng == 0 ? 0 : 1)
