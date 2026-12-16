// 마이크 → 변조 → 가상 마이크(와 헤드폰)로 흘려보내는 부분.
import AVFoundation
import Foundation

final class Engine {
    struct State {
        var running = false, error: String?, mic: Device?, out: Device?
        var inLevel: Float = 0, outLevel: Float = 0
        var hops = 0, gaps = 0, drops = 0, msSum = 0.0, msMax = 0.0
    }

    private let lock = NSLock()
    private var state = State(), wanted = false, preset: Preset, bypass = false, monitor = false
    private var done: DispatchSemaphore?

    init(_ p: Preset) { preset = p }

    private func sync<T>(_ f: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return f() }
    var now: State { sync { state } }
    /// nil 이면 원래 목소리
    func use(_ p: Preset?) { sync { if let p { preset = p }; bypass = p == nil } }
    func listen(_ on: Bool) { sync { monitor = on } }

    func start() {
        let finished = DispatchSemaphore(value: 0)
        let go: Bool = sync {
            if state.running { return false }
            state = State(); state.running = true; wanted = true; done = finished
            return true
        }
        guard go else { return }
        let t = Thread { [self] in
            do { try loop() } catch { let m = (error as? AudioError)?.text ?? error.localizedDescription; sync { state.error = m } }
            sync { state.running = false; state.inLevel = 0; state.outLevel = 0 }
            finished.signal()
        }
        t.qualityOfService = .userInteractive
        t.stackSize = 1 << 20
        t.start()
    }

    func stop() {
        let d = sync { () -> DispatchSemaphore? in wanted = false; return done }
        _ = d?.wait(timeout: .now() + 1.5)
    }

    private func loop() throws {
        guard let md = Device.mic() else { throw AudioError(text: S("마이크를 못 찾았어요", "No microphone found")) }
        let od = Device.virtualMic()
        sync { state.mic = md; state.out = od }
        let mic = try Recorder(md); defer { mic.stop() }
        let cable = try od.map(Player.init); defer { cable?.stop() }
        var ear: Player?; defer { ear?.stop() }
        let resample = mic.rate == 48000 ? nil : try Resampler(from: mic.rate)
        let shifter = Shifter(sync { preset })
        let H = Shifter.hop
        var raw = [Float](repeating: 0, count: 9600), src = [Float](repeating: 0, count: H), dst = src, queue: [Float] = []
        queue.reserveCapacity(48000)

        while sync({ wanted }) {
            if mic.ready.wait(timeout: .now() + 1) == .timedOut {
                if !md.isAlive { throw AudioError(text: S("마이크가 빠졌어요", "The microphone was removed")) }
                continue
            }
            let n = mic.ring.take(&raw, raw.count)
            if n > 0 { if let resample { try resample.run(raw[0..<n], into: &queue) } else { queue.append(contentsOf: raw[0..<n]) } }
            var used = 0
            while queue.count - used >= H {
                for i in 0..<H { src[i] = queue[used + i] }
                used += H
                let (p, off, hear) = sync { (preset, bypass, monitor) }
                shifter.preset = p
                let t0 = DispatchTime.now().uptimeNanoseconds
                shifter.process(src, &dst)
                let ms = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6
                if off { dst = src }
                cable?.write(dst, H)
                if hear {
                    if ear == nil, let s = Device.speaker() { ear = try Player(s) }
                    ear?.write(dst, H)
                } else if ear != nil { ear?.stop(); ear = nil }
                let a = src.reduce(0) { max($0, abs($1)) }, b = dst.reduce(0) { max($0, abs($1)) }
                sync {
                    state.inLevel = max(a, state.inLevel * 0.9); state.outLevel = max(b, state.outLevel * 0.9)
                    state.hops += 1; state.msSum += ms; if state.hops > 50 { state.msMax = max(state.msMax, ms) }
                    state.gaps = cable?.gaps ?? 0; state.drops = cable?.drops ?? 0
                }
            }
            queue.removeFirst(used)
        }
    }
}

/// 블루투스 마이크처럼 48kHz 가 아닌 소리를 48kHz 로 바꾼다.
final class Resampler {
    private let conv: AVAudioConverter, from: AVAudioFormat, to: AVAudioFormat

    init(from rate: Double) throws {
        guard let a = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1), let b = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1),
              let c = AVAudioConverter(from: a, to: b) else { throw AudioError(text: "\(rate) Hz") }
        c.primeMethod = .none
        (from, to, conv) = (a, b, c)
    }

    func run(_ s: ArraySlice<Float>, into out: inout [Float]) throws {
        guard let i = AVAudioPCMBuffer(pcmFormat: from, frameCapacity: AVAudioFrameCount(s.count)),
              let o = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: AVAudioFrameCount(Double(s.count) * 48000 / from.sampleRate) + 64) else { return }
        i.frameLength = AVAudioFrameCount(s.count)
        for (k, v) in s.enumerated() { i.floatChannelData![0][k] = v }
        var given = false, err: NSError?
        conv.convert(to: o, error: &err) { _, st in
            if given { st.pointee = .noDataNow; return nil }
            given = true; st.pointee = .haveData; return i
        }
        if let err { throw err }
        out.append(contentsOf: UnsafeBufferPointer(start: o.floatChannelData![0], count: Int(o.frameLength)))
    }
}
