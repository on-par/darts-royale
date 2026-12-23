import Foundation
import simd

// Two devices, one match. Each runs the whole simulation; only the players' inputs cross the network (docs/08).

struct ByteReader {
    private let d: [UInt8]; private var at = 0
    init(_ data: Data) { d = [UInt8](data) }
    var left: Int { d.count - at }
    mutating func u8() -> UInt8? { guard at < d.count else { return nil }; at += 1; return d[at - 1] }
    mutating func u16() -> UInt16? { guard let a = u8(), let b = u8() else { return nil }; return UInt16(a) | UInt16(b) << 8 }
    mutating func u32() -> UInt32? { guard let a = u16(), let b = u16() else { return nil }; return UInt32(a) | UInt32(b) << 16 }
    /// Anything odd from the network becomes zero before it can reach the simulation.
    mutating func f32(_ limit: Float) -> Float? { u32().map { let v = Float(bitPattern: $0); return v.isFinite ? clampf(v, -limit, limit) : 0 } }
}
extension Data {
    mutating func put(_ v: UInt8) { append(v) }
    mutating func put(_ v: UInt16) { append(UInt8(truncatingIfNeeded: v)); append(UInt8(truncatingIfNeeded: v >> 8)) }
    mutating func put(_ v: UInt32) { put(UInt16(truncatingIfNeeded: v)); put(UInt16(truncatingIfNeeded: v >> 16)) }
    mutating func put(_ v: Float) { put(v.bitPattern) }
}

extension Command {
    private static let buttons: [WritableKeyPath<Command, Bool>] = [\.fire, \.aim, \.sprint, \.crouch, \.jump, \.roll, \.reload, \.swap, \.interact, \.gadget, \.nextGadget, \.snack, \.melee]
    func write(to d: inout Data) {
        var bits: UInt16 = aimPoint == nil ? 0 : 1 << 15
        for (i, k) in Self.buttons.enumerated() where self[keyPath: k] { bits |= 1 << UInt16(i) }
        d.put(bits); d.put(UInt8(clamping: select ?? 255))
        d.put(move.x); d.put(move.y); d.put(yaw); d.put(pitch)
        if let a = aimPoint { d.put(a.x); d.put(a.y); d.put(a.z) }
    }
    init?(from r: inout ByteReader) {
        guard let bits = r.u16(), let s = r.u8(), let mx = r.f32(1), let my = r.f32(1), let y = r.f32(10), let p = r.f32(2) else { return nil }
        self.init()
        for (i, k) in Self.buttons.enumerated() { self[keyPath: k] = bits & (1 << UInt16(i)) != 0 }
        move = V2(mx, my); yaw = y; pitch = p; select = s < 8 ? Int(s) : nil      // the match ignores a slot that is empty
        if bits & (1 << 15) != 0 { guard let x = r.f32(2000), let y = r.f32(2000), let z = r.f32(2000) else { return nil }; aimPoint = V3(x, y, z) }
    }
    /// What the other device will read. Both must play exactly this.
    var asSent: Command { var d = Data(); write(to: &d); var r = ByteReader(d); return Command(from: &r) ?? Command() }
}

/// Holds both players' inputs and releases a tick only when it has both. Safe to use from the render thread and the network at once.
///
/// Your own input is played a few ticks late, so that it has usually reached the other device before that device needs it.
/// Every packet repeats all the inputs the other side has not confirmed, so a lost one costs nothing.
final class Lockstep {
    let game: UInt32, seat: Int
    private let lock = NSLock()
    private var tick = 0                                        // the next one to play
    private var mine: [Command] = [], mineFrom = 0              // from the first the other side has not confirmed
    private var theirs: [Command] = [], theirsFrom = 0          // from the next to play
    private var confirmed = 0
    private(set) var delay = 4                                  // ticks between pressing and playing
    private var stalling = false, stalls: UInt16 = 0, theirStalls: UInt16 = 0, calmSince = 0
    private var gap: Float = 0, theirGap: Float = 0             // how far ahead each side believes it is
    private var hashes: [Int: UInt32] = [:], theirHash: (tick: Int, hash: UInt32)?
    private var apart = false
    static let delays = 3...9, checkEvery = 30, perPacket = 26

    init(game: UInt32, seat: Int) { self.game = game; self.seat = seat }
    private func locked<T>(_ f: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return f() }

    /// The two matches no longer agree. It should never happen, and there is no way back from it.
    var drifted: Bool { locked { apart } }
    var played: Int { locked { tick } }
    /// How fast to run the clock. The device that is ahead eases off until both are level.
    var pace: Float { locked { clampf(1 - (gap - theirGap) / 2 * 0.015, 0.95, 1.03) } }

    /// Queue your input. False means nothing was needed yet, so keep any button taps for next time.
    @discardableResult func offer(_ c: Command) -> Bool {
        locked {
            var took = false
            while mineFrom + mine.count <= tick + delay { mine.append(c.asSent); took = true }
            return took
        }
    }
    /// Both inputs for the next tick in seat order, or nil while the other side's is still on its way.
    func take() -> [Command]? {
        locked {
            guard !theirs.isEmpty, tick >= mineFrom, tick - mineFrom < mine.count else {
                if !stalling && tick > 0 { stalling = true; stalls &+= 1 }
                return nil
            }
            stalling = false
            let m = mine[tick - mineFrom], t = theirs.removeFirst()
            tick += 1; theirsFrom = tick
            prune()
            if tick - calmSince > 900 && delay > Self.delays.lowerBound { delay -= 1; calmSince = tick }
            return seat == 0 ? [m, t] : [t, m]
        }
    }
    private func prune() { let n = min(confirmed, tick) - mineFrom; if n > 0 { mine.removeFirst(n); mineFrom += n } }

    /// Call after each tick, to notice if the two matches ever differ.
    func check(_ m: Match) {
        guard m.tick % Self.checkEvery == 0 else { return }
        let h = m.fingerprint
        locked { hashes[m.tick] = h; hashes[m.tick - Self.checkEvery * 12] = nil; compare() }
    }
    private func compare() { if let t = theirHash, let h = hashes[t.tick], h != t.hash { apart = true } }

    func packet() -> Data {
        locked {
            var d = Data()
            d.put(Wire.input); d.put(game); d.put(UInt32(theirsFrom + theirs.count)); d.put(UInt32(tick)); d.put(gap); d.put(stalls)
            let last = hashes.keys.max() ?? 0
            d.put(UInt32(last)); d.put(hashes[last] ?? 0)
            let n = min(mine.count, Self.perPacket)
            d.put(UInt32(mineFrom)); d.put(UInt8(n))
            for c in mine.prefix(n) { c.write(to: &d) }
            return d
        }
    }
    func receive(_ d: Data) {
        var r = ByteReader(d)
        guard r.u8() == Wire.input, r.u32() == game, let ack = r.u32(), let at = r.u32(), let g = r.f32(1000), let s = r.u16(), let ht = r.u32(), let hh = r.u32(), let from = r.u32(), let n = r.u8() else { return }
        var cs: [Command] = []
        for _ in 0..<n { guard let c = Command(from: &r) else { return }; cs.append(c) }
        locked {
            confirmed = max(confirmed, min(Int(ack), mineFrom + mine.count)); prune()
            theirGap += (g - theirGap) * 0.2
            gap += (clampf(Float(tick - Int(at)), -60, 60) - gap) * 0.1
            // They ran dry waiting for you: send your inputs a little earlier
            if s != theirStalls { theirStalls = s; calmSince = tick; if delay < Self.delays.upperBound { delay += 1 } }
            let have = theirsFrom + theirs.count, start = Int(from)
            if start <= have, start + cs.count > have, theirs.count < 600 { theirs += cs[(have - start)...] }
            if ht > 0, Int(ht) > theirHash?.tick ?? 0 { theirHash = (Int(ht), hh); compare() }
        }
    }
}

enum Wire { static let input: UInt8 = 0xD1, state: UInt8 = 0xD2 }

extension Match {
    /// A number that differs if anything that matters does.
    var fingerprint: UInt32 {
        var h: UInt64 = 0xcbf29ce484222325
        func mix(_ v: UInt64) { h = (h ^ v) &* 0x100000001b3; h ^= h >> 29 }
        func mix(_ v: Float) { mix(UInt64(v.bitPattern)) }
        func mix(_ v: V3) { mix(v.x); mix(v.y); mix(v.z) }
        mix(rng.state); mix(UInt64(tick)); mix(UInt64(pickups.count)); mix(timeLeft)
        for c in contenders { mix(c.pos); mix(c.vel); mix(c.yaw); mix(c.pitch); mix(c.vest); mix(c.padding); mix(c.bend); mix(UInt64(c.active)); mix(UInt64(c.blaster.mag)); mix(c.blaster.cooldown) }
        for p in projectiles { mix(UInt64(p.id)); mix(p.pos); mix(p.vel) }
        for s in scores { mix(UInt64(s)) }
        if let g = call { mix(UInt64(g.up)); mix(UInt64(g.caller)); mix(g.timer); for s in g.seats { mix(UInt64(s.letters)); mix(UInt64(s.made)) } }
        return UInt32(truncatingIfNeeded: h ^ h >> 32)
    }
}
