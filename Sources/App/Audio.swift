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
