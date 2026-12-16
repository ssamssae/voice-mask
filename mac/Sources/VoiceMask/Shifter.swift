// 목소리의 높낮이와 굵기를 따로 바꾼다 — 주기 동기 겹쳐 더하기(Lent 1989).
// 같은 계산이 windows/src/Shifter.cs 에 있다. 한쪽을 고치면 다른 쪽도 고치고 tests/parity.py 로 대조한다.
import Foundation

struct Preset: Equatable {
    let pitch: Double    // 높낮이 배율: 1보다 크면 높다
    let formant: Double  // 굵기 배율: 1보다 작으면 굵다
}

/// 한 스레드에서만 쓴다. `preset` 은 부르는 쪽이 같은 스레드에서 바꾼다.
final class Shifter {
    static let rate = 48000, hop = 480, latency = 2016
    private static let N = 1 << 15, M = N - 1, dec = 4, DN = N / dec, tMin = rate / 420, tMax = rate / 75

    private let x = UnsafeMutablePointer<Float>.allocate(capacity: N)
    private let acc = UnsafeMutablePointer<Float>.allocate(capacity: N)
    private let wgt = UnsafeMutablePointer<Float>.allocate(capacity: N)
    private let low = UnsafeMutablePointer<Float>.allocate(capacity: DN)
    private let corr = UnsafeMutablePointer<Double>.allocate(capacity: tMax / dec + 2)
    private var hist = (240.0, 240.0, 240.0), histAt = 0
    private var marks: [Double] = []
    private var inHigh = Biquad(90, 0.7, high: true), inLow = Biquad(4500, 0.7, high: false)
    private var outLow = Biquad(6800, 0.7, high: false), outHigh = Biquad(60, 0.7, high: true)
    private var nIn = 0, nOut = -latency
    private var next = 0.0, lastMark = -1.0, period = 240.0, env = 0.0
    private var voiced = false
    private var seed: UInt32 = 1
    var preset: Preset

    init(_ p: Preset) {
        preset = p
        for b in [x, acc, wgt] { b.initialize(repeating: 0, count: Self.N) }
        low.initialize(repeating: 0, count: Self.DN)
        corr.initialize(repeating: 0, count: Self.tMax / Self.dec + 2)
        marks.reserveCapacity(256)
    }

    deinit { x.deallocate(); acc.deallocate(); wgt.deallocate(); low.deallocate(); corr.deallocate() }

    /// 480개(0.01초)를 넣고 480개를 받는다.
    func process(_ src: UnsafePointer<Float>, _ dst: UnsafeMutablePointer<Float>) {
        let M = Self.M, hop = Self.hop, dec = Self.dec
        for i in 0..<hop {
            let v = Float(inHigh.run(Double(src[i])))
            x[nIn & M] = v
            let l = Float(inLow.run(Double(v)))
            if nIn % dec == 0 { low[(nIn / dec) & (Self.DN - 1)] = l }
            nIn += 1
        }
        detectPeriod()
        placeMarks()
        let pitch = preset.pitch, formant = preset.formant
        let end = nOut + hop
        while true {
            let t = voiced ? period : 240, half = t / formant
            if next - half >= Double(end) { break }
            let c = next
            var m: Double
            if voiced, let first = marks.first {
                m = first
                var best = 1e18
                for q in marks {
                    let e = abs(q - c)
                    if e < best && q + t < Double(nIn - 2) { best = e; m = q }
                }
                if best > 3 * t { m = c }
            } else {
                m = c + (random() - 0.5) * 60
            }
            if m + t > Double(nIn - 2) { m = Double(nIn - 2) - t }
            let a = max(Int((c - half).rounded(.up)), nOut), z = Int((c + half).rounded(.down))
            if a <= z {
                for k in a...z {
                    let u = (Double(k) - c) / half
                    let g = Float(0.5 + 0.5 * cos(.pi * u))
                    acc[k & M] += g * at(m + (Double(k) - c) * formant)
                    wgt[k & M] += g
                }
            }
            next += t / pitch
        }
        for i in 0..<hop {
            let k = nOut + i
            var v: Float = 0
            if k >= 0 {
                let q = k & M
                v = acc[q] / max(wgt[q], 0.6)
                acc[q] = 0; wgt[q] = 0
            }
            dst[i] = polish(v)
        }
        nOut += hop
        if next < Double(nOut) { next = Double(nOut) }
        let old = Double(nOut - 2 * Self.tMax)
        marks.removeAll { $0 < old }
    }

    @inline(__always) private func at(_ t: Double) -> Float {
        let r = t.rounded(.down), i = Int(r), f = Float(t - r)
        return x[i & Self.M] * (1 - f) + x[(i + 1) & Self.M] * f
    }

    /// 두 판이 같은 결과를 내도록 직접 만든 난수(숨소리처럼 높이가 없는 소리에만 쓴다)
    private func random() -> Double {
        seed = seed &* 1_664_525 &+ 1_013_904_223
        return Double(seed) / 4_294_967_296
    }

    private func polish(_ v: Float) -> Float {
        let y = outHigh.run(outLow.run(Double(v))), a = abs(y)
        env = a > env ? env + (a - env) * 0.01 : env + (a - env) * 0.0004
        let g = env > 0.12 ? pow(0.12 / env, 0.55) : 1
        return Float(tanh(y * g * 1.7 * 1.1) / 1.1)
    }

    @inline(__always) private func lowAt(_ i: Int) -> Double { Double(low[i & (Self.DN - 1)]) }

    private func unvoiced() { voiced = false; marks.removeAll(keepingCapacity: true) }

    private func detectPeriod() {
        let lo = Self.tMin / Self.dec, hi = Self.tMax / Self.dec, W = 340
        let e = nIn / Self.dec - 1
        if e < W + hi + 2 { return }
        var energy = 0.0
        for i in 0..<W { let v = lowAt(e - i); energy += v * v }
        if energy / Double(W) < 1e-6 { unvoiced(); return }
        var best = 0.0
        for L in (lo - 1)...(hi + 1) {
            var s = 0.0, q = 0.0
            for i in 0..<W { let u = lowAt(e - i), v = lowAt(e - i - L); s += u * v; q += u * u + v * v }
            corr[L] = 2 * s / (q + 1e-12)
            if L >= lo && L <= hi && corr[L] > best { best = corr[L] }
        }
        if best < (voiced ? 0.45 : 0.6) { unvoiced(); return }
        guard let peak = (lo...hi).first(where: { corr[$0] >= 0.88 * best && corr[$0] >= corr[$0 - 1] && corr[$0] >= corr[$0 + 1] }) else { return }
        let den = corr[peak - 1] - 2 * corr[peak] + corr[peak + 1]
        let frac = abs(den) > 1e-9 ? 0.5 * (corr[peak - 1] - corr[peak + 1]) / den : 0
        let t = (Double(peak) + frac) * Double(Self.dec)
        if !voiced { hist = (t, t, t) }
        switch histAt % 3 { case 0: hist.0 = t; case 1: hist.1 = t; default: hist.2 = t }
        histAt += 1
        let (a, b, c) = hist
        period = max(min(a, b), min(max(a, b), c)) // 가운데 값
        voiced = true
    }

    private func placeMarks() {
        guard voiced else { return }
        let T = period, limit = Double(nIn - 2)
        if marks.isEmpty {
            let s = max(0, Double(nIn) - 2 * T - 2)
            var best = -1.0
            lastMark = s
            var q = s - T
            while q < s {
                if q >= 0 { let v = Double(abs(at(q))); if v > best { best = v; lastMark = q } }
                q += 1
            }
            q = lastMark - T
            while q > Double(nOut) - T && q > T { marks.insert(q, at: 0); q -= T }
            marks.append(lastMark)
        }
        // 앞 주기와 모양이 가장 닮은 자리에 다음 표시를 둔다
        while lastMark + 1.2 * T + T < limit {
            var best = -2.0, spot = lastMark + T
            let span = Int(0.15 * T)
            for k in stride(from: -span, through: span, by: 2) {
                let q = lastMark + T + Double(k)
                var s = 0.0, ea = 1e-9, eb = 1e-9, i = -T * 0.5
                while i < T * 0.5 {
                    let u = Double(at(lastMark + i)), v = Double(at(q + i))
                    s += u * v; ea += u * u; eb += v * v
                    i += 4
                }
                s = s / (ea * eb).squareRoot() - 0.0004 * Double(abs(k))
                if s > best { best = s; spot = q }
            }
            lastMark = spot
            marks.append(spot)
        }
    }
}

struct Biquad {
    private let b0, b1, b2, a1, a2: Double
    private var z1 = 0.0, z2 = 0.0

    init(_ freq: Double, _ q: Double, high: Bool) {
        let w = 2 * Double.pi * freq / Double(Shifter.rate), c = cos(w), al = sin(w) / (2 * q), a0 = 1 + al
        let k = high ? (1 + c) / 2 : (1 - c) / 2
        b0 = k / a0; b1 = (high ? -2 * k : 2 * k) / a0; b2 = k / a0
        a1 = -2 * c / a0; a2 = (1 - al) / a0
    }

    @inline(__always) mutating func run(_ v: Double) -> Double {
        let y = b0 * v + z1
        z1 = b1 * v - a1 * y + z2
        z2 = b2 * v - a2 * y
        return y
    }
}
