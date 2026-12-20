// 通話中の判定（案 7）：マイクかカメラが「どこかで使われているか」だけを読む。
// 機器は開かない（録音も撮影もしない・許可も求めない）。音も映像も読まない。
// 45 秒以上続けて使用中なら「通話中」、止まって 20 秒で解除。4 時間以上ずっと使用中なら当てにしない。
import Foundation
import CoreAudio
import CoreMediaIO

// MARK: 判定（純粋）
// PURE-BEGIN
enum CallPure {
    static let startAfter = 45.0, stopAfter = 20.0, giveUpAfter = 4.0 * 3600

    struct State: Equatable {
        var inCall = false
        var activeSince: Double? = nil      // 使用中が続いている起点
        var inactiveSince: Double? = nil    // 通話中のあいだに使用が止まった起点
        var gaveUp = false                  // 4 時間以上ずっと使用中 → 当てにしない
    }

    /// 1 回分の観測。using: true = 使用中 / false = 使っていない / nil = 読めなかった（不明）。通話中なら true
    @discardableResult
    static func step(_ s: inout State, using: Bool?, now: Double) -> Bool {
        guard let u = using else { s = State(); return false }       // 不明は通話中とみなさない
        if u {
            s.inactiveSince = nil
            if s.activeSince == nil { s.activeSince = now }
            let since = s.activeSince ?? now
            if now - since >= giveUpAfter { s.inCall = false; s.gaveUp = true }
            else if !s.gaveUp && now - since >= startAfter { s.inCall = true }
        } else {
            s.gaveUp = false
            if s.inCall {
                if s.inactiveSince == nil { s.inactiveSince = now }
                if now - (s.inactiveSince ?? now) >= stopAfter { s = State() }
            } else {
                s.activeSince = nil; s.inactiveSince = nil
            }
        }
        return s.inCall
    }

    struct Device: Equatable {
        var name: String
        var transport: UInt32?      // CoreAudio の transport type（'virt' / 'grup' なら仮想）
        var running: Bool?          // DeviceIsRunningSomewhere。読めなければ nil
        init(name: String, transport: UInt32?, running: Bool?) { self.name = name; self.transport = transport; self.running = running }
    }

    /// 仮想の機器の名前の目印（小文字で比べる）。この Mac には BlackHole・ZoomAudioDevice・複数出力装置がある
    static let virtualNames = [
        "blackhole", "loopback", "krisp", "zoomaudiodevice", "microsoft teams audio", "soundflower",
        "virtual", "aggregate", "multi-output", "複数出力", "集約", "vb-cable", "background music",
        "ishowu", "audio hijack", "snap camera",
    ]

    static func isVirtual(name: String, transport: UInt32?) -> Bool {
        if let t = transport, t == 0x7669_7274 || t == 0x6772_7570 { return true }      // 'virt' / 'grup'
        let n = name.lowercased()
        return virtualNames.contains { n.contains($0) }
    }

    /// 仮想を除いた機器のどれかが使用中か。1 台も読めなければ nil（不明）
    static func anyInUse(_ devices: [Device]) -> Bool? {
        let real = devices.filter { !isVirtual(name: $0.name, transport: $0.transport) }
        if real.contains(where: { $0.running == true }) { return true }
        return real.contains(where: { $0.running == false }) ? false : nil
    }

    /// 機器の値（DeviceIsRunningSomewhere）を、プロセスごとの入力（macOS 14.2 以降）で確かめる。
    /// 入力と出力が一体の機器（AirPods など）は、音楽を聴くだけでも機器としては「使用中」になるため、
    /// 機器が使用中でも「どこのプロセスも入力していない」なら使用中としない。processInput が nil（読めない・14.2 未満）なら機器の値のまま
    static func refineAudio(devices: Bool?, processInput: Bool?) -> Bool? {
        guard let d = devices else { return nil }
        guard d else { return false }
        return processInput ?? true
    }

    /// プロセスごとの入力の値（読めたら 0 以外が「入力している」。読めなければ nil）から、どこかが入力しているかを決める（F8）。
    /// 1 つでも入力していれば true。読めなかったプロセスが半分を超える（通話アプリがその中に入っているかもしれない）なら nil＝機器の値のまま。
    /// 半分以下が読めなくて、読めたものが全部 0 なら false（音楽だけ）
    static func processInputVerdict(_ reads: [UInt32?]) -> Bool? {
        if reads.contains(where: { ($0 ?? 0) != 0 }) { return true }
        let unreadable = reads.filter { $0 == nil }.count
        guard !reads.isEmpty, unreadable * 2 <= reads.count, unreadable < reads.count else { return nil }
        return false
    }

    /// 通話ではないのにマイクを開き続けるアプリ（音声入力・AI エージェントの待ち受けなど）。この識別名で始まるプロセスの入力は、通話の判定に数えない。
    /// 数えると、そのアプリが動いている間ずっと「通話中」になり、邪魔しないモードで吹き出しが全部預かりになって出なくなる（2026-12-20 Hermes で実際に起きた）。
    /// 足したいアプリは defaults の quietCallIgnoreApps（文字列の配列）に識別名を書く
    static let ignoredInputApps = ["com.nousresearch.hermes"]

    static func isIgnoredInputApp(bundleID: String?, extra: [String] = []) -> Bool {
        guard let id = bundleID, !id.isEmpty else { return false }
        return (ignoredInputApps + extra).contains { !$0.isEmpty && (id == $0 || id.hasPrefix($0 + ".")) }
    }

    /// マイクとカメラをまとめる。どちらかが使用中なら使用中。両方読めなければ nil
    static func combine(audio: Bool?, camera: Bool?) -> Bool? {
        if audio == true || camera == true { return true }
        if audio == false || camera == false { return false }
        return nil
    }
}
// PURE-END

// MARK: 読み取り（機器を開かない。プロパティを読むだけ）
enum CallProbe {
    /// マイクかカメラが使われているか。読めなければ nil
    /// 引数は確認用の差し替え口（既定は実測）
    static func inUse(audio: () -> [CallPure.Device] = { audioInputs() }, cameras camera: () -> [CallPure.Device] = { cameras() },
                      processInput: () -> Bool? = { anyProcessInput() }) -> Bool? {
        let dev = CallPure.anyInUse(audio())
        // 機器が使用中のときだけ、プロセスごとの入力でも確かめる（入出力一体の機器で音楽だけ聴いている場合を除く）
        let refined = CallPure.refineAudio(devices: dev, processInput: dev == true ? processInput() : nil)
        return CallPure.combine(audio: refined, camera: CallPure.anyInUse(camera()))
    }

    // CoreAudio
    private static func caAddress(_ sel: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func audioDeviceIDs() -> [AudioObjectID] {
        var a = caAddress(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size) == noErr, size >= 4 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    static func inputChannels(_ dev: AudioObjectID) -> Int {
        var a = caAddress(kAudioDevicePropertyStreamConfiguration, kAudioDevicePropertyScopeInput)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(dev, &a, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(dev, &a, 0, nil, &size, raw) == noErr else { return 0 }
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private static func caUInt32(_ dev: AudioObjectID, _ sel: AudioObjectPropertySelector) -> UInt32? {
        var a = caAddress(sel)
        var v: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(dev, &a, 0, nil, &size, &v) == noErr ? v : nil
    }

    private static func caName(_ dev: AudioObjectID) -> String {
        var a = caAddress(kAudioObjectPropertyName)
        var name: CFString = "" as CFString
        var size = UInt32(MemoryLayout<CFString>.size)
        let st = withUnsafeMutablePointer(to: &name) { AudioObjectGetPropertyData(dev, &a, 0, nil, &size, $0) }
        return st == noErr ? (name as String) : ""
    }

    /// 入力（マイク）を持つ音声機器
    static func audioInputs() -> [CallPure.Device] {
        audioDeviceIDs().compactMap { id in
            guard inputChannels(id) > 0 else { return nil }
            return CallPure.Device(name: caName(id), transport: caUInt32(id, kAudioDevicePropertyTransportType),
                                   running: caUInt32(id, kAudioDevicePropertyDeviceIsRunningSomewhere).map { $0 != 0 })
        }
    }

    /// どこかのプロセスが音声を入力しているか（macOS 14.2 以降。プロセスごとの kAudioProcessPropertyIsRunningInput）。
    /// 機器は開かない・許可も要らない。13〜14.1 や読めないときは nil
    static func anyProcessInput() -> Bool? {
        guard #available(macOS 14.2, *) else { return nil }
        var a = caAddress(kAudioHardwarePropertyProcessObjectList)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size) == noErr else { return nil }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard size > 0, AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &ids) == noErr else { return nil }
        let extra = UserDefaults.standard.stringArray(forKey: "quietCallIgnoreApps") ?? []
        return CallPure.processInputVerdict(ids.map { id -> UInt32? in
            // 通話ではないアプリ（Hermes など）の入力は「入力していない」として数える。識別名が読めないプロセスは今までどおり
            if CallPure.isIgnoredInputApp(bundleID: caBundleID(id), extra: extra) { return 0 }
            return caUInt32(id, kAudioProcessPropertyIsRunningInput)
        })       // 読めなかったプロセスが半分を超えたら nil（F8）
    }

    private static func caBundleID(_ proc: AudioObjectID) -> String? {
        var a = caAddress(kAudioProcessPropertyBundleID)
        var size = UInt32(MemoryLayout<CFString?>.size)
        var s: Unmanaged<CFString>?
        let st = withUnsafeMutablePointer(to: &s) { AudioObjectGetPropertyData(proc, &a, 0, nil, &size, $0) }
        return st == noErr ? s?.takeRetainedValue() as String? : nil
    }

    // CoreMediaIO
    private static func cmAddress(_ sel: Int) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(sel), mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                  mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
    }

    static func cameraIDs() -> [CMIOObjectID] {
        var a = cmAddress(Int(kCMIOHardwarePropertyDevices))
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &a, 0, nil, &size) == 0, size >= 4 else { return [] }
        var ids = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &a, 0, nil, size, &used, &ids) == 0 else { return [] }
        return Array(ids.prefix(Int(used) / MemoryLayout<CMIOObjectID>.size))
    }

    private static func cmUInt32(_ dev: CMIOObjectID, _ sel: Int) -> UInt32? {
        var a = cmAddress(sel)
        var v: UInt32 = 0
        var used: UInt32 = 0
        return CMIOObjectGetPropertyData(dev, &a, 0, nil, UInt32(MemoryLayout<UInt32>.size), &used, &v) == 0 ? v : nil
    }

    private static func cmName(_ dev: CMIOObjectID) -> String {
        var a = cmAddress(Int(kCMIOObjectPropertyName))
        var name: CFString = "" as CFString
        var used: UInt32 = 0
        let st = withUnsafeMutablePointer(to: &name) {
            CMIOObjectGetPropertyData(dev, &a, 0, nil, UInt32(MemoryLayout<CFString>.size), &used, $0)
        }
        return st == 0 ? (name as String) : ""
    }

    static func cameras() -> [CallPure.Device] {
        cameraIDs().compactMap { id in
            guard let r = cmUInt32(id, Int(kCMIODevicePropertyDeviceIsRunningSomewhere)) else { return nil }
            return CallPure.Device(name: cmName(id), transport: cmUInt32(id, Int(kCMIODevicePropertyTransportType)), running: r != 0)
        }
    }
}

// MARK: 状態と変化の通知
final class CallWatch {
    private(set) var state = CallPure.State()
    /// 確認用：外から通話中かどうかを与える（nil なら実測）
    var forced: Bool?
    var inCall: Bool { forced ?? state.inCall }

    func feed(_ using: Bool?, now: Date = Date()) {
        CallPure.step(&state, using: using, now: now.timeIntervalSince1970)
    }
    func reset() { state = CallPure.State() }

    // 変化の通知（取りこぼしてもよい。4 秒おきの見直しが保険）
    private var audioRefs: [(AudioObjectID, AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    private var cameraRefs: [(CMIOObjectID, CMIOObjectPropertyAddress, CMIOObjectPropertyListenerBlock)] = []
    private var systemRefs: [(AudioObjectPropertyAddress, AudioObjectPropertyListenerBlock)] = []
    private var onChange: (() -> Void)?
    private(set) var listening = false
    /// 確認用：使用中の変化を受けている機器の数
    var audioListenerCount: Int { audioRefs.count }
    var cameraListenerCount: Int { cameraRefs.count }

    func startListening(onChange: @escaping () -> Void) {
        guard !listening else { return }
        listening = true
        self.onChange = onChange
        let q = DispatchQueue.main
        var devAddr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let sysBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.rebuild(); self?.onChange?() }
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &devAddr, q, sysBlock) == noErr {
            systemRefs.append((devAddr, sysBlock))
        }
        rebuild()
    }

    func stopListening() {
        guard listening else { return }
        listening = false
        removeDeviceListeners()
        for (a, b) in systemRefs { var a = a; AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, DispatchQueue.main, b) }
        systemRefs = []; onChange = nil
    }

    private func removeDeviceListeners() {
        for (id, a, b) in audioRefs { var a = a; AudioObjectRemovePropertyListenerBlock(id, &a, DispatchQueue.main, b) }
        for (id, a, b) in cameraRefs { var a = a; CMIOObjectRemovePropertyListenerBlock(id, &a, DispatchQueue.main, b) }
        audioRefs = []; cameraRefs = []
    }

    /// 機器の一覧が変わったら、使用中の変化を受ける先を付け直す
    private func rebuild() {
        removeDeviceListeners()
        let q = DispatchQueue.main
        for id in CallProbe.audioDeviceIDs() where CallProbe.inputChannels(id) > 0 {      // 入力（マイク）のある機器だけ。出力専用の機器の音の出入りでは見直さない
            var a = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            let b: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.onChange?() }
            if AudioObjectAddPropertyListenerBlock(id, &a, q, b) == noErr { audioRefs.append((id, a, b)) }
        }
        for id in CallProbe.cameraIDs() {
            var a = CMIOObjectPropertyAddress(mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                                              mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                              mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
            let b: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in self?.onChange?() }
            if CMIOObjectAddPropertyListenerBlock(id, &a, q, b) == 0 { cameraRefs.append((id, a, b)) }
        }
    }
}
