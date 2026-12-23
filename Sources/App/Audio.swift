import AVFoundation
import UIKit
import simd

/// Effects come from the bundled sounds folder (tools/build_sounds.py), several takes of each. Only the music is made at launch.
final class AudioEngine {
    static let shared = AudioEngine()
    static let rate: Double = 44100
    fileprivate let engine = AVAudioEngine()
    private let env = AVAudioEnvironmentNode(), musicPlayer = AVAudioPlayerNode()
    fileprivate let fmt = AVAudioFormat(standardFormatWithSampleRate: AudioEngine.rate, channels: 1)!
    private var voices: [AVAudioPlayerNode] = [], flatVoices: [AVAudioPlayerNode] = []
    private var next = 0, nextFlat = 0
    private var bank: [String: [AVAudioPCMBuffer]] = [:], lastTake: [String: Int] = [:], spoke: [Int: TimeInterval] = [:]
    private var loops: [(player: AVAudioPlayerNode, pitch: AVAudioUnitVarispeed, place: AVAudioMixerNode)] = []
    private let soakLoop = AVAudioPlayerNode(), surf = AVAudioPlayerNode()
    private var musicBuffer: AVAudioPCMBuffer?, wantMusic = false
    private(set) var ready = false
    fileprivate let q = DispatchQueue(label: "audio")
    private var listener = V3.zero
    var volume: Float = 0.9 { didSet { q.async { self.engine.mainMixerNode.outputVolume = self.volume } } }
    var music: Float = 0.6 { didSet { q.async { self.musicPlayer.volume = self.music * 0.55 } } }

    enum Sound: String { case spring, flywheelShot, air, bow, discShot, prime, snap, dry, reload, reloadDone, thwap, padHit, beacon, tagOut, impactSoft, impactStone, impactWood, impactMetal, impactGlass, impactPlastic, bounce, pop, puff, pickup, chest, stepGrass, stepSand, stepWood, stepHard, jump, land, slide, roll, ui, uiBack, snack, trampoline, cannon, target, whistle, near, horn, win, lose, bell, swap, noodle, fort, vacuum, supply
        static func impact(_ s: Surface) -> Sound { switch s { case .grass, .sand, .fabric, .water: return .impactSoft; case .wood: return .impactWood; case .stone: return .impactStone; case .metal: return .impactMetal; case .glass: return .impactGlass; case .plastic: return .impactPlastic } }
        static func step(_ s: Surface) -> Sound { switch s { case .grass, .fabric: return .stepGrass; case .sand, .water: return .stepSand; case .wood, .plastic: return .stepWood; case .stone, .metal, .glass: return .stepHard } }
    }
    enum Cry: String { case hurt, beaten, effort }

    func start() {
        q.async { [self] in
            try? AVAudioSession.sharedInstance().setCategory(.ambient, options: .mixWithOthers)
            try? AVAudioSession.sharedInstance().setActive(true)
            loadBank()
            engine.attach(env); engine.connect(env, to: engine.mainMixerNode, format: nil)
            env.distanceAttenuationParameters.distanceAttenuationModel = .inverse
            env.distanceAttenuationParameters.referenceDistance = 4; env.distanceAttenuationParameters.rolloffFactor = 1.1
            for _ in 0..<18 { let p = AVAudioPlayerNode(); engine.attach(p); engine.connect(p, to: env, format: fmt); p.renderingAlgorithm = .HRTF; voices.append(p) }
            for _ in 0..<8 { let p = AVAudioPlayerNode(); engine.attach(p); engine.connect(p, to: engine.mainMixerNode, format: fmt); flatVoices.append(p) }
            let whirr = loop("whirr")
            for i in 0..<3 {
                // The 3D mixer only places nodes wired straight into it, so the position lives on a mixer after the pitch unit
                let p = AVAudioPlayerNode(), v = AVAudioUnitVarispeed(), m = AVAudioMixerNode(); engine.attach(p); engine.attach(v); engine.attach(m); engine.connect(p, to: v, format: fmt); engine.connect(v, to: m, format: fmt)
                engine.connect(m, to: i == 0 ? engine.mainMixerNode : env, format: fmt); p.volume = 0; loops.append((p, v, m)); p.scheduleBuffer(whirr, at: nil, options: .loops)
            }
            for (p, b) in [(soakLoop, loop("spray")), (surf, loop("surf"))] { engine.attach(p); engine.connect(p, to: engine.mainMixerNode, format: fmt); p.volume = 0; p.scheduleBuffer(b, at: nil, options: .loops) }
            engine.attach(musicPlayer); engine.connect(musicPlayer, to: engine.mainMixerNode, format: fmt)
            engine.mainMixerNode.outputVolume = volume
            run()
            ready = true
            musicBuffer = buffer(Synth.song()); if wantMusic { startMusic() }
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { [weak self] n in
            if (n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.ended.rawValue { self?.q.async { self?.run() } }
        }
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in self?.q.async { self?.run() } }
    }
    private func run() {
        try? AVAudioSession.sharedInstance().setActive(true)
        guard (try? engine.start()) != nil else { return }
        for l in loops { l.player.play() }
        soakLoop.play(); surf.play()
        if wantMusic { startMusic() }
    }
    /// name_0.wav, name_1.wav … are takes of the same sound.
    private func loadBank() {
        guard let dir = Bundle.main.url(forResource: "sounds", withExtension: nil), let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        for u in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where u.pathExtension == "wav" {
            guard let f = try? AVAudioFile(forReading: u), let raw = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)), (try? f.read(into: raw)) != nil else { continue }
            let name = u.deletingPathExtension().lastPathComponent, key = name.lastIndex(of: "_").map { String(name[..<$0]) } ?? name
            // Recordings may arrive in another rate or in stereo
            var b = raw
            if raw.format != fmt, let c = AVAudioConverter(from: raw.format, to: fmt), let o = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(Double(raw.frameLength) * fmt.sampleRate / raw.format.sampleRate) + 512) {
                var fed = false; c.convert(to: o, error: nil) { _, st in if fed { st.pointee = .endOfStream; return nil }; fed = true; st.pointee = .haveData; return raw }; b = o
            }
            bank[key, default: []].append(b)
        }
    }
    private func loop(_ n: String) -> AVAudioPCMBuffer { bank[n]?.first ?? buffer([Float](repeating: 0, count: 4410)) }
    /// Any take but the last one played.
    private func take(_ k: String) -> AVAudioPCMBuffer? {
        guard let a = bank[k], !a.isEmpty else { return nil }
        var i = Int.random(in: 0..<a.count); if a.count > 1 && i == lastTake[k] { i = (i + 1) % a.count }
        lastTake[k] = i; return a[i]
    }
    private func buffer(_ a: [Float]) -> AVAudioPCMBuffer {
        let b = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(max(1, a.count)))!
        b.frameLength = AVAudioFrameCount(a.count)
        a.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: a.count) }
        return b
    }
    func setMusic(_ on: Bool) { q.async { [self] in wantMusic = on; if on { startMusic() } else { musicPlayer.stop() } } }
    private func startMusic() {
        guard let m = musicBuffer, engine.isRunning, !musicPlayer.isPlaying else { return }
        musicPlayer.volume = music * 0.55; musicPlayer.scheduleBuffer(m, at: nil, options: .loops); musicPlayer.play()
    }
    /// Interface and own-blaster sounds: no position.
    func play(_ s: Sound, _ gain: Float = 1) { play(key: s.rawValue, gain) }
    func play(_ s: Sound, at: V3, _ gain: Float = 1) { play(key: s.rawValue, at: at, gain) }
    /// "Ow!" in the voice of one of the six people. Someone being peppered does not shout at every dart.
    func cry(_ c: Cry, who: Int, person: Int, at: V3?, _ gain: Float = 1) {
        q.async { [self] in
            let now = CACurrentMediaTime(); if c != .beaten, now - (spoke[who] ?? 0) < (c == .hurt ? 0.65 : 1.2) { return }
            spoke[who] = now
            if let at { play(key: "\(c.rawValue)\(person)", at: at, gain) } else { play(key: "\(c.rawValue)\(person)", gain) }
        }
    }
    private func play(key: String, _ gain: Float) {
        q.async { [self] in
            guard ready, engine.isRunning, let b = take(key) else { return }
            let p = flatVoices[nextFlat]; nextFlat = (nextFlat + 1) % flatVoices.count
            p.stop(); p.volume = gain; p.scheduleBuffer(b); p.play()
        }
    }
    private func play(key: String, at: V3, _ gain: Float) {
        q.async { [self] in
            guard ready, engine.isRunning, simd_length(at - listener) < 75, let b = take(key) else { return }
            let p = voices[next]; next = (next + 1) % voices.count
            p.stop(); p.position = AVAudio3DPoint(x: at.x, y: at.y, z: at.z); p.volume = gain; p.scheduleBuffer(b); p.play()
        }
    }
    func listen(pos: V3, yaw: Float, whine: Float, others: [(V3, Float)], soak: Float, sea: Float) {
        q.async { [self] in
            guard ready, engine.isRunning else { return }
            listener = pos
            env.listenerPosition = AVAudio3DPoint(x: pos.x, y: pos.y, z: pos.z)
            env.listenerAngularOrientation = AVAudio3DAngularOrientation(yaw: -yaw * 180 / .pi, pitch: 0, roll: 0)
            loops[0].player.volume = whine * 0.2; loops[0].pitch.rate = 0.45 + whine * 1.1
            for i in 0..<2 {
                let l = loops[i + 1]
                if i < others.count { l.place.position = AVAudio3DPoint(x: others[i].0.x, y: others[i].0.y, z: others[i].0.z); l.player.volume = others[i].1 * 0.13 * clampf(1 - simd_length(others[i].0 - pos) / 32, 0, 1); l.pitch.rate = 0.45 + others[i].1 * 1.1 } else { l.player.volume = 0 }
            }
            soakLoop.volume = soak * 0.5; surf.volume = sea * 0.22
        }
    }
}

#if targetEnvironment(simulator)
/// Gameplay videos: simctl records no sound, so save our own mix and note where a sync flash falls in it.
extension AudioEngine {
    func capture(seconds: Double) {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? FileManager.default.removeItem(at: dir.appendingPathComponent("capture.txt"))
        q.async { [self] in
            let node = engine.mainMixerNode, f = node.outputFormat(forBus: 0)
            var file = try? AVAudioFile(forWriting: dir.appendingPathComponent("capture.caf"), settings: f.settings), first: Double?
            node.installTap(onBus: 0, bufferSize: 2048, format: f) { b, t in
                if first == nil { first = AVAudioTime.seconds(forHostTime: t.hostTime) }
                try? file?.write(from: b)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                guard let w = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
                let v = UIView(frame: w.bounds); v.backgroundColor = .magenta; w.addSubview(v)
                let flash = CACurrentMediaTime()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { v.removeFromSuperview() }
                DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                    node.removeTap(onBus: 0); file = nil
                    try? "\(flash - (first ?? flash))".write(to: dir.appendingPathComponent("capture.txt"), atomically: true, encoding: .utf8)
                }
            }
        }
    }
}
#endif

private enum Synth {
    static let sr = Float(AudioEngine.rate)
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
