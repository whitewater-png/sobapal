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
    static func inUse() -> Bool? {
        CallPure.combine(audio: CallPure.anyInUse(audioInputs()), camera: CallPure.anyInUse(cameras()))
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

    private static func inputChannels(_ dev: AudioObjectID) -> Int {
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
        for id in CallProbe.audioDeviceIDs() {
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
