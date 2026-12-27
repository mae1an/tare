import AppKit

/// A short sound when a weight is kept: the heavier the object, the lower the note.
@MainActor
enum Chime {
    private static var playing: NSSound?

    static func play(grams: Float) {
        let base = 1046.5 * pow(2, -Double(min(max(grams, 10), 640)) / 320)
        playing = NSSound(data: wav([(base, 0), (base * 1.5, 0.09)]))
        playing?.volume = 0.35
        playing?.play()
    }

    private static func wav(_ notes: [(hz: Double, at: Double)]) -> Data {
        let rate = 44_100.0, n = Int(rate * 0.9)
        var pcm = [Int16](repeating: 0, count: n)
        for i in 0..<n {
            var v = 0.0
            for note in notes {
                let t = Double(i) / rate - note.at
                guard t > 0 else { continue }
                let env = min(t / 0.004, 1) * exp(-t * 6.5)
                v += env * (sin(2 * .pi * note.hz * t) + 0.22 * sin(2 * .pi * note.hz * 2.76 * t) * exp(-t * 14))
            }
            pcm[i] = Int16(max(-1, min(1, v * 0.42)) * 32_000)
        }
        var d = Data()
        func put<T: FixedWidthInteger>(_ x: T) { withUnsafeBytes(of: x.littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: "RIFF".utf8); put(UInt32(36 + n * 2)); d.append(contentsOf: "WAVEfmt ".utf8)
        put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(UInt32(44_100)); put(UInt32(88_200)); put(UInt16(2)); put(UInt16(16))
        d.append(contentsOf: "data".utf8); put(UInt32(n * 2))
        pcm.withUnsafeBytes { d.append(contentsOf: $0) }
        return d
    }
}
