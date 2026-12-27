import XCTest
import simd
@testable import DartsCore

/// The bots have to be worth shooting at: a new player who leads the target should land a fair share, with the blaster they start with.
final class BotFightTests: XCTestCase {
    /// A stand-in for a new player: sees the bot a quarter of a second late, leads it in a straight line and wobbles a little.
    private func duel(_ skill: Float, seeds: ClosedRange<UInt64>) -> (hit: Float, seconds: Float, turns: Float) {
        var shots = 0, hits = 0, tags = 0, turns = 0, time: Float = 0
        for seed in seeds {
            let m = Match(MatchConfig(mode: .range, seed: seed)), p = m.player
            p.pos = V3(0, 0, 26); p.prevPos = p.pos; p.hands = [Blaster(0)]
            let b = Contender(id: 1, name: "Bot", team: 1, isPlayer: false)
            b.pos = V3(0, 0, 42); b.prevPos = b.pos; b.infinite = true
            b.hands = [Blaster(0), Blaster(Arsenal.index("carbine"))]; b.active = 1
            b.bot = BotBrain(skill: skill, seed: seed); m.contenders.append(b)
            var seen: [(chest: V3, vel: V3)] = [], wobble = RNG(seed + 99), side: Float = 0
            for i in 0..<(60 * 40) {
                seen.append((b.chest, b.vel))
                let late = seen[max(0, seen.count - 16)], t = simd_length(late.chest - p.eye) / p.blaster.speed * 1.05
                var at = late.chest + flat(late.vel) * (t + 0.25)
                at += V3(wobble.f(-0.2, 0.2), 0.5 * Family.dart.ammo.gravity * t * t + wobble.f(-0.2, 0.2), 0)
                let yp = yawPitch(at - p.eye)
                var c = Command()
                c.yaw = yp.yaw; c.pitch = yp.pitch; c.aimPoint = at
                c.fire = i % 24 < 3 && m.world.clear(p.eye, b.chest)
                m.step(player: c)
                for e in m.events {
                    if case .hit(let t, let by, _, _, _, _) = e, t == 1, by == 0 { hits += 1 }
                    if case .out(let t, _, _) = e, t == 1 { tags += 1 }
                }
                m.events.removeAll()
                if abs(b.vel.x) > 1.5 { if b.vel.x * side < 0 { turns += 1 }; side = b.vel.x }
            }
            shots += p.stats.shots; time += 40
        }
        return (Float(hits) / Float(max(1, shots)), time / Float(max(1, tags)), Float(turns) / time)
    }

    func testANewPlayerCanTagARookieWithTheStartingBlaster() {
        let rookie = duel(0.2, seeds: 1...12), champion = duel(0.9, seeds: 1...12)
        for (n, r) in [("rookie", rookie), ("champion", champion)] { print("\(n): \(Int(r.hit * 100))% of shots hit, a tag every \(r.seconds) s, \(r.turns) changes of direction a second") }
        // Before their footwork changed: 20%, 27 s and 0.55
        XCTAssertGreaterThan(rookie.hit, 0.24)
        XCTAssertLessThan(rookie.seconds, 18)
        XCTAssertLessThan(rookie.turns, 0.3, "back and forth, back and forth")
    }
}
