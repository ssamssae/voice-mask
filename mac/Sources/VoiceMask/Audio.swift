// 맥 소리 장치(CoreAudio)를 찾고 여는 부분.
import AudioToolbox
import CoreAudio
import Foundation

struct AudioError: Error { let text: String }

func check(_ status: OSStatus, _ what: String) throws {
    if status != noErr { throw AudioError(text: "\(what) (\(status))") }
}

struct Device: Equatable {
    let id: AudioDeviceID
    let name: String

    private static func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func value<T>(_ obj: AudioObjectID, _ s: AudioObjectPropertySelector, _ initial: T) -> T? {
        var a = address(s), v = initial, size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &v) { AudioObjectGetPropertyData(obj, &a, 0, nil, &size, $0) } == noErr ? v : nil
    }

    private static func wrap(_ id: AudioDeviceID) -> Device? {
        guard id != kAudioObjectUnknown else { return nil }
        var a = address(kAudioObjectPropertyName), size = UInt32(MemoryLayout<CFString?>.size), s: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &s) == noErr, let name = s?.takeRetainedValue() else { return nil }
        return Device(id: id, name: name as String)
    }

    private static func all() -> [Device] {
        var a = address(kAudioHardwarePropertyDevices), size: UInt32 = 0
        let sys = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(sys, &a, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(sys, &a, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap(wrap)
    }

    private func has(_ scope: AudioObjectPropertyScope) -> Bool {
        var a = Device.address(kAudioDevicePropertyStreams, scope), size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(id, &a, 0, nil, &size) == noErr && size > 0
    }

    private var transport: UInt32 { Device.value(id, kAudioDevicePropertyTransportType, UInt32(0)) ?? 0 }
    private var isVirtual: Bool { transport == kAudioDeviceTransportTypeVirtual || transport == kAudioDeviceTransportTypeAggregate }
    var rate: Double { Device.value(id, kAudioDevicePropertyNominalSampleRate, Double(0)) ?? 0 }
    var isAlive: Bool { (Device.value(id, kAudioDevicePropertyDeviceIsAlive, UInt32(0)) ?? 0) != 0 }

    private static func real(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> Device? {
        if let id = value(AudioObjectID(kAudioObjectSystemObject), selector, AudioDeviceID(0)), let d = wrap(id), !d.isVirtual { return d }
        return all().first { !$0.isVirtual && $0.has(scope) }
    }

    static func mic() -> Device? { real(kAudioHardwarePropertyDefaultInputDevice, kAudioObjectPropertyScopeInput) }
    static func speaker() -> Device? { real(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeOutput) }

    /// 다른 앱이 마이크로 고를 수 있는 가상 장치: BlackHole, 없으면 VB-Cable.
    static func virtualMic() -> Device? {
        let list = all().filter { $0.isVirtual && $0.has(kAudioObjectPropertyScopeOutput) && $0.has(kAudioObjectPropertyScopeInput) }
        for key in ["BlackHole", "VB-Cable"] {
            if let d = list.first(where: { $0.name.range(of: key, options: .caseInsensitive) != nil }) { return d }
        }
        return nil
    }
}

/// 소리 콜백과 일하는 스레드 사이의 통. 잠금은 짧은 복사 동안만 쥔다.
final class Ring {
    private let cap: Int, buf: UnsafeMutablePointer<Float>, lock: UnsafeMutablePointer<os_unfair_lock>
    private var r = 0, w = 0

    init(_ capacity: Int) {
        cap = capacity
        buf = .allocate(capacity: capacity); buf.initialize(repeating: 0, count: capacity)
        lock = .allocate(capacity: 1); lock.initialize(to: os_unfair_lock())
    }

    deinit { buf.deallocate(); lock.deallocate() }

    var count: Int { os_unfair_lock_lock(lock); defer { os_unfair_lock_unlock(lock) }; return w - r }

    /// 자리가 모자라면 아무것도 넣지 않고 false.
    @discardableResult func put(_ p: UnsafePointer<Float>, _ n: Int) -> Bool {
        os_unfair_lock_lock(lock); defer { os_unfair_lock_unlock(lock) }
        guard w - r + n <= cap else { return false }
        for i in 0..<n { buf[(w + i) % cap] = p[i] }
        w += n
        return true
    }

    /// 꺼낸 개수를 돌려준다.
    func take(_ p: UnsafeMutablePointer<Float>, _ n: Int) -> Int {
        os_unfair_lock_lock(lock); defer { os_unfair_lock_unlock(lock) }
        let m = min(n, w - r)
        for i in 0..<m { p[i] = buf[(r + i) % cap] }
        r += m
        return m
    }
}

private func makeUnit(_ device: Device, input: Bool, format: inout AudioStreamBasicDescription, callback: AURenderCallback, context: UnsafeMutableRawPointer) throws -> AudioUnit {
    var desc = AudioComponentDescription(componentType: kAudioUnitType_Output, componentSubType: kAudioUnitSubType_HALOutput, componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0)
    var made: AudioUnit?
    guard let comp = AudioComponentFindNext(nil, &desc) else { throw AudioError(text: "AUHAL") }
    try check(AudioComponentInstanceNew(comp, &made), "AUHAL")
    guard let unit = made else { throw AudioError(text: "AUHAL") }
    do {
        let u32 = UInt32(MemoryLayout<UInt32>.size), what = S("장치를 준비하지 못했어요: ", "Could not prepare the device: ") + device.name
        if input {
            var on: UInt32 = 1, off: UInt32 = 0
            try check(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Input, 1, &on, u32), what)
            try check(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_EnableIO, kAudioUnitScope_Output, 0, &off, u32), what)
        }
        var id = device.id
        try check(AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, UInt32(MemoryLayout<AudioDeviceID>.size)), what)
        try check(AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, input ? kAudioUnitScope_Output : kAudioUnitScope_Input, input ? 1 : 0, &format, UInt32(MemoryLayout<AudioStreamBasicDescription>.size)), what)
        var cb = AURenderCallbackStruct(inputProc: callback, inputProcRefCon: context)
        try check(AudioUnitSetProperty(unit, input ? kAudioOutputUnitProperty_SetInputCallback : kAudioUnitProperty_SetRenderCallback, input ? kAudioUnitScope_Global : kAudioUnitScope_Input, 0, &cb, UInt32(MemoryLayout<AURenderCallbackStruct>.size)), what)
        try check(AudioUnitInitialize(unit), what)
        return unit
    } catch { AudioComponentInstanceDispose(unit); throw error }
}

private func floatFormat(_ rate: Double, channels: UInt32) -> AudioStreamBasicDescription {
    AudioStreamBasicDescription(mSampleRate: rate, mFormatID: kAudioFormatLinearPCM,
                                mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved,
                                mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: channels, mBitsPerChannel: 32, mReserved: 0)
}

/// 마이크: 장치 속도 그대로 1채널로 받아 통에 넣고 신호를 보낸다.
final class Recorder {
    let rate: Double
    let ring = Ring(96000), ready = DispatchSemaphore(value: 0)
    private var unit: AudioUnit?
    private let scratch = UnsafeMutablePointer<Float>.allocate(capacity: 8192)

    init(_ d: Device) throws {
        rate = d.rate
        guard rate > 0 else { throw AudioError(text: S("마이크를 못 켰어요", "Could not start the microphone")) }
        var f = floatFormat(rate, channels: 1)
        unit = try makeUnit(d, input: true, format: &f, callback: { ctx, flags, time, _, n, _ in
            let me = Unmanaged<Recorder>.fromOpaque(ctx).takeUnretainedValue()
            guard let unit = me.unit, n <= 8192 else { return noErr }
            var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 1, mDataByteSize: n * 4, mData: me.scratch))
            if AudioUnitRender(unit, flags, time, 1, n, &list) == noErr { me.ring.put(me.scratch, Int(n)); me.ready.signal() }
            return noErr
        }, context: Unmanaged.passUnretained(self).toOpaque())
        try check(AudioOutputUnitStart(unit!), S("마이크를 못 켰어요", "Could not start the microphone"))
    }

    func stop() { if let u = unit { AudioOutputUnitStop(u); AudioComponentInstanceDispose(u); unit = nil } }
    deinit { stop(); scratch.deallocate() }
}

/// 나가는 쪽: 48kHz 로 받아 두 채널에 똑같이 낸다. 장치 속도가 다르면 맥이 바꿔 준다.
final class Player {
    private let ring = Ring(9600)
    private var lead = 960 // 미리 모아 두는 양(0.02초). 소리를 큰 덩어리로 주는 마이크면 끊길 때마다 0.05초까지 늘린다
    private var unit: AudioUnit?
    private var flowing = false
    private(set) var gaps = 0, drops = 0

    init(_ d: Device) throws {
        var f = floatFormat(48000, channels: 2)
        unit = try makeUnit(d, input: false, format: &f, callback: { ctx, _, _, _, n, data in
            let me = Unmanaged<Player>.fromOpaque(ctx).takeUnretainedValue()
            guard let data else { return noErr }
            me.fill(UnsafeMutableAudioBufferListPointer(data), Int(n))
            return noErr
        }, context: Unmanaged.passUnretained(self).toOpaque())
        try check(AudioOutputUnitStart(unit!), S("소리 장치를 못 켰어요: ", "Could not start the audio device: ") + d.name)
    }

    /// 비면 다시 모일 때까지 조용히 기다려, 잘게 끊기는 소리를 막는다.
    private func fill(_ out: UnsafeMutableAudioBufferListPointer, _ n: Int) {
        guard let first = out.first?.mData?.assumingMemoryBound(to: Float.self) else { return }
        if !flowing, ring.count >= max(lead, n) { flowing = true }
        let got = flowing ? ring.take(first, n) : 0
        if got < n { if flowing { gaps += 1; flowing = false; lead = min(lead + 480, 2400) }; (first + got).update(repeating: 0, count: n - got) }
        for b in out.dropFirst() { b.mData?.copyMemory(from: first, byteCount: n * 4) }
    }

    /// 0.1초 넘게 밀리면 버려서 늦어지지 않게 한다.
    func write(_ p: UnsafePointer<Float>, _ n: Int) {
        if ring.count + n > 4800 || !ring.put(p, n) { drops += 1 }
    }

    func stop() { if let u = unit { AudioOutputUnitStop(u); AudioComponentInstanceDispose(u); unit = nil } }
    deinit { stop() }
}
