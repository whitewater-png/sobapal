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

print("ok=\(ok) ng=\(ng)"); exit(ng == 0 ? 0 : 1)
