// 시험에만 쓰는 48kHz 1채널 16비트 WAV 읽고 쓰기.
import Foundation

enum Wav {
    static func read(_ path: String) throws -> [Float] {
        let d = [UInt8](try Data(contentsOf: URL(fileURLWithPath: path)))
        func i32(_ i: Int) -> Int { Int(d[i]) | Int(d[i + 1]) << 8 | Int(d[i + 2]) << 16 | Int(d[i + 3]) << 24 }
        var i = 12
        while i + 8 <= d.count, i32(i) != 0x6174_6164 { i += 8 + i32(i + 4) }
        guard i + 8 <= d.count else { throw CocoaError(.fileReadCorruptFile) }
        let n = min(i32(i + 4), d.count - i - 8) / 2
        return (0..<n).map { k in Float(Int16(bitPattern: UInt16(d[i + 8 + 2 * k]) | UInt16(d[i + 9 + 2 * k]) << 8)) / 32768 }
    }

    static func write(_ path: String, _ s: [Float]) throws {
        var d = Data()
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: "RIFF".utf8); put(UInt32(36 + 2 * s.count)); d.append(contentsOf: "WAVEfmt ".utf8)
        put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(UInt32(48000)); put(UInt32(96000)); put(UInt16(2)); put(UInt16(16))
        d.append(contentsOf: "data".utf8); put(UInt32(2 * s.count))
        for v in s { put(Int16(max(-32768, min(32767, v * 32767)))) }
        try d.write(to: URL(fileURLWithPath: path))
    }
}
