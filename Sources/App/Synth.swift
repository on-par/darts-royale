import Foundation

/// The one tune, made in code.
enum Synth {
    static let sr = Float(44100)
    static func n(_ s: Float) -> Int { Int(s * sr) }

    struct Voice {
        var out: [Float]; var rng = RNG(3)
        init(_ sec: Float) { out = .init(repeating: 0, count: Synth.n(sec)) }
        /// Band-passed noise burst.
        mutating func noise(_ at: Float, _ dur: Float, f: Float, q: Float = 1, _ g: Float, decay: Float = 5, sweep: Float = 1) {
            var lo: Float = 0, band: Float = 0
            let s = Synth.n(at), len = Synth.n(dur)
            for i in 0..<len where s + i < out.count {
                let t = Float(i) / Float(len), fc = f * pow(sweep, t), w = 2 * sin(.pi * min(0.24, fc / sr)), x = rng.f(-1, 1)
                let hi = x - lo - band / q; band += w * hi; lo += w * band
                out[s + i] += band * g * exp(-decay * t) * min(1, Float(i) / 24)
            }
        }
        mutating func tone(_ at: Float, _ dur: Float, _ f: Float, _ g: Float, decay: Float = 5, sweep: Float = 1, shape: Float = 0, vib: Float = 0) {
            var ph: Float = 0
            let s = Synth.n(at), len = Synth.n(dur)
            for i in 0..<len where s + i < out.count {
                let t = Float(i) / Float(len)
                ph += f * pow(sweep, t) * (1 + vib * sin(Float(i) / sr * 34)) / sr
                let p = ph * 2 * .pi, w = sin(p) + shape * (sin(p * 2) * 0.5 + sin(p * 3) * 0.33 + sin(p * 5) * 0.2)
                out[s + i] += w * g * exp(-decay * t) * min(1, Float(i) / 40) * min(1, Float(len - i) / 60)
            }
        }
        func done(_ g: Float = 1) -> [Float] { out.map { tanh($0 * g) } }
    }

    /// Sixteen bars of surf rock: plucked lead with spring wobble, bass, organ stabs and a small kit.
    static func song() -> [Float] {
        let bpm: Float = 152, beat = 60 / bpm, bars = 16, len = n(beat * 4 * Float(bars))
        var o = [Float](repeating: 0, count: len), rng = RNG(77)
        func hz(_ m: Int) -> Float { 440 * pow(2, Float(m - 69) / 12) }
        func pluck(_ at: Float, _ m: Int, _ dur: Float, _ g: Float, bright: Float) {
            let f = hz(m), p = max(2, Int(sr / f)); var buf = (0..<p).map { _ in rng.f(-1, 1) }
            if bright < 1 { for i in 1..<p { buf[i] = buf[i] * bright + buf[i - 1] * (1 - bright) } }
            let s = n(at); var j = 0
            for i in 0..<n(dur) {
                let k = (j + 1) % p, y = buf[j]; buf[j] = (y + buf[k]) * 0.498; j = k
                let trem = 1 - 0.25 * (0.5 + 0.5 * sin(Float(i) / sr * 2 * .pi * 7.5))
                o[(s + i) % len] += y * g * trem * min(1, Float(n(dur) - i) / 400)
            }
        }
        func hit(_ at: Float, _ dur: Float, _ f: Float, _ g: Float, noise: Bool, sweep: Float = 1, decay: Float = 6) {
            var v = Voice(dur); v.rng = RNG(UInt64(at * 1000) + 5)
            if noise { v.noise(0, dur, f: f, q: 0.8, g, decay: decay, sweep: sweep) } else { v.tone(0, dur, f, g, decay: decay, sweep: sweep) }
            let s = n(at); for i in v.out.indices { o[(s + i) % len] += v.out[i] }
        }
        let roots = [40, 40, 43, 45, 40, 40, 47, 45, 48, 48, 43, 43, 45, 45, 47, 47], minor = [0, 3, 7, 10, 12, 15]
        let riff: [[Int]] = [[0, 3, 5, 7, 5, 3, 0, -2], [0, 0, 7, 0, 10, 7, 5, 3], [12, 10, 7, 5, 7, 5, 3, 0], [0, 3, 0, 5, 0, 7, 10, 12]]
        for b in 0..<bars {
            let t0 = Float(b) * 4 * beat, r = roots[b], ph = riff[[0, 1, 0, 2, 0, 1, 3, 2, 3, 2, 0, 1, 0, 2, 3, 3][b]]
            for i in 0..<8 {
                let sw: Float = i % 2 == 1 ? 0.04 * beat : 0
                pluck(t0 + Float(i) * beat / 2 + sw, 64 + (r - 40) % 12 + ph[i], beat * 0.85, 0.34, bright: 0.75)
                pluck(t0 + Float(i) * beat / 2, i % 4 == 3 ? r + 7 : r, beat * 0.48, 0.5, bright: 0.25)
                hit(t0 + Float(i) * beat / 2 + sw, 0.05, 6500, i % 2 == 0 ? 0.13 : 0.2, noise: true, decay: 6)
            }
            for k in [0, 2.5] as [Float] { hit(t0 + k * beat, 0.16, 120, 0.75, noise: false, sweep: 0.35) }
            for k in b % 4 == 3 ? [1, 3, 3.25, 3.5, 3.75] : [1, 1.5, 3] as [Float] { hit(t0 + k * beat, 0.14, 1500, 0.55, noise: true, sweep: 0.8); hit(t0 + k * beat, 0.07, 210, 0.3, noise: false) }
            for k in [1.5, 3.5] as [Float] { for m in 0..<3 { hit(t0 + k * beat, beat * 0.4, hz(r + 24 + minor[m * 2 % 6] + (m == 1 ? 1 : 0)), 0.07, noise: false, decay: 2) } }
        }
        // Spring reverb-ish echo
        for i in 0..<len { o[i] += 0.22 * o[(i + len - n(0.093)) % len] }
        return o.map { tanh($0 * 0.9) * 0.8 }
    }
}
