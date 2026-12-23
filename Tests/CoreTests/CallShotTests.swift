import XCTest
import simd
@testable import DartsCore

final class CallShotTests: XCTestCase {
    static let marlow = Maps.marlowPoint()
    private func match(_ r: CallRules = CallRules(), seed: UInt64 = 1, _ d: Difficulty = .regular) -> Match {
        var c = MatchConfig(mode: .callShot, seed: seed, difficulty: d); c.call = r
        return Match(c, map: Self.marlow)
    }
    private func ball(_ m: Match, _ from: V3, _ to: V3, lift: Float = 0, spec: String = "gumball") -> Projectile {
        let b = Blaster(Arsenal.index(spec)), f = b.family.ammo
        return Projectile(id: 0, owner: 0, team: 0, family: b.family, spec: b.spec, pos: from, prev: from, vel: simd_normalize(to - from + V3(0, lift, 0)) * b.speed, damage: 0, bounces: f.bounces, life: f.life, origin: from)
    }

    func testARouteMustHappenInOrderAndExtrasAreFine() {
        let call = ShotRoute(steps: [.bank(0), .through(0)], target: 0)
        XCTAssertTrue(ShotRoute(steps: [.bank(0), .through(0)], target: 0).satisfies(call))
        XCTAssertTrue(ShotRoute(steps: [.bank(0), .bank(6), .through(0)], target: 0).satisfies(call))
        XCTAssertFalse(ShotRoute(steps: [.through(0), .bank(0)], target: 0).satisfies(call))
        XCTAssertFalse(ShotRoute(steps: [.bank(0), .through(0)], target: 1).satisfies(call))
        XCTAssertFalse(ShotRoute(steps: [], target: 0).satisfies(ShotRoute(steps: [], target: 0, bend: true)))
    }
    func testEveryTargetCanBeHitAndTheYardIsRich() {
        let m = match(), y = m.call.yard
        var routes: [String: Int] = [:], hit = Set<Int>(), rng = RNG(3)
        for _ in 0..<12000 {
            let spec = rng.pick(CallRules.blasters), yaw = Float.pi + rng.f(-1.3, 1.3), d = direction(yaw: yaw, pitch: rng.f(-0.3, 0.3))
            let at = V3(rng.f(13, 38), 1.5, rng.f(115, 121))
            var p = ball(m, at, at + d, spec: spec); if spec == "skimmer" { p.curve = rng.f(-0.95, 0.95) }
            let t = y.trace(p, m.world, time: 0, points: false)
            if t.route.target >= 0 { hit.insert(t.route.target); routes[y.sentence(t.route), default: 0] += 1 }
        }
        XCTAssertEqual(hit.count, y.targets.count)
        print("yard: \(routes.count) different shots"); for r in routes.sorted(by: { $0.value > $1.value }).prefix(45) { print("  \(r.value)  \(r.key)") }
        XCTAssertGreaterThan(routes.count, 30)
        XCTAssertTrue(routes.keys.contains { $0.contains("Under the jetty") || $0.contains("under the jetty") })
        XCTAssertTrue(routes.keys.contains { $0.contains("ff the boat") }); XCTAssertTrue(routes.keys.contains { $0.contains("life ring") })
    }
    /// The whole event rests on this: what the line shows is what the foam does.
    func testTheAimLineMatchesTheRealShot() {
        var rng = RNG(8), checked = 0
        for k in 0..<60 {
            let m = match(seed: UInt64(k + 1)), c = m.player
            c.active = k % 3
            var cmd = Command(); cmd.aim = true; cmd.yaw = .pi + rng.f(-0.9, 0.9); cmd.pitch = rng.f(-0.2, 0.15); cmd.move.x = k % 3 == 1 ? rng.f(-1, 1) : 0
            for _ in 0..<40 { m.step(player: cmd); m.events.removeAll() }
            cmd.move = .zero; m.step(player: cmd)
            let line = m.call.preview!
            cmd.fire = true; m.step(player: cmd); cmd.fire = false
            guard var p = m.projectiles.last else { XCTFail("did not fire"); continue }
            var end = p.pos, n = 0
            while let q = m.projectiles.last, n < 400 { p = q; end = q.pos; m.events.removeAll(); m.step(player: cmd); n += 1 }
            _ = p
            let near = line.points.map { simd_length($0 - end) }.min()!
            XCTAssertLessThan(near, 0.8, "shot \(k) left its line"); checked += 1
        }
        XCTAssertEqual(checked, 60)
    }
    private func play(_ m: Match, limit: Float = 3000) { while !m.ended && m.time < limit { m.step(player: Command()); m.events.removeAll() } }

    func testBotsPlayWholeGames() {
        for d in Difficulty.allCases {
            var set = (0, 0), matched = (0, 0), time: Float = 0, capped = 0, routes: [String] = []
            for seed in 1...3 as ClosedRange<UInt64> {
                var r = CallRules(); r.playerBots = true
                let m = match(r, seed: seed, d); play(m)
                XCTAssertTrue(m.ended, "seed \(seed) never ended"); time += m.time
                for h in m.call.history { if h.matching { matched.1 += 1; if h.made { matched.0 += 1 } } else { set.1 += 1; if h.made { set.0 += 1 } }; if !h.matching { routes.append(m.call.yard.sentence(h.route)) } }
                if m.call.seats.allSatisfy({ $0.letters < 4 }) { capped += 1 }
            }
            print("\(d.name): set \(set) matched \(matched) avg \(Int(time / 3))s capped \(capped)"); print("   " + routes.prefix(10).joined(separator: " | "))
            XCTAssertGreaterThan(set.0, 0); XCTAssertGreaterThan(matched.0, 0); XCTAssertLessThan(matched.0, matched.1)
        }
    }
    func testSameSeedSameGame() {
        func run() -> [String] { var r = CallRules(); r.playerBots = true; let m = match(r, seed: 5); play(m); return m.call.history.map { "\($0.seat)\($0.made)\($0.route)" } }
        XCTAssertEqual(run(), run())
    }
    func testDeviceIsPassedBetweenPeopleOnly() {
        var r = CallRules(); r.humans = 2; r.bots = 1
        let m = match(r)
        XCTAssertEqual(m.call.phase, .pass); XCTAssertEqual(m.me, 0)
        var c = Command(); for _ in 0..<5 { m.step(player: c) }
        XCTAssertEqual(m.call.phase, .pass, "waits for the button")
        c.interact = true; m.step(player: c); XCTAssertEqual(m.call.phase, .plan)
        // Let the clock run out: the call moves to player two, who has to be handed the device
        c.interact = false; for _ in 0..<Int(90 * 60) where m.me == 0 { m.step(player: c); m.events.removeAll() }
        XCTAssertEqual(m.me, 1); XCTAssertEqual(m.call.phase, .pass)
        c.interact = true; m.step(player: c); c.interact = false
        for _ in 0..<Int(90 * 60) where m.me == 1 { m.step(player: c); m.events.removeAll() }
        XCTAssertEqual(m.me, 2); XCTAssertEqual(m.call.phase, .plan, "bots do not hold phones")
        XCTAssertEqual(m.call.seats.map(\.letters), [0, 0, 0], "running out of planning time costs the call, not a letter")
    }
    /// A person calls a straight shot, makes it, and the bot has to answer.
    func testCallingLocksTheSpotAndTheOthersMustMatch() {
        let m = match(), g = m.call!
        var c = Command(); for _ in 0..<3 { m.step(player: c) }
        XCTAssertEqual(g.phase, .plan)
        let bell = g.yard.targets[0].pos
        func point(_ up: Float) { let d = yawPitch(bell + V3(0, up, 0) - m.player.muzzle); c.yaw = d.yaw; c.pitch = d.pitch }
        c.aim = true
        var up: Float = 0; while g.problem != nil && up < 3 { point(up); m.step(player: c); up += 0.02 }
        XCTAssertNil(g.problem)
        let spot = m.player.pos
        c.interact = true; m.step(player: c); c.interact = false
        XCTAssertEqual(g.phase, .attempt); XCTAssertEqual(g.call?.route.target, 0); XCTAssertEqual(m.player.pos, spot)
        m.step(player: c); c.fire = true; c.move = V2(1, 1); m.step(player: c); c.fire = false
        XCTAssertEqual(m.player.pos.x, spot.x, accuracy: 0.01, "feet are planted")
        for _ in 0..<240 where g.phase == .flight { m.step(player: c) }
        XCTAssertTrue(g.made, g.why)
        for _ in 0..<300 where m.me == 0 { m.step(player: c) }
        XCTAssertEqual(m.me, 1); XCTAssertEqual(m.player.pos.x, spot.x, accuracy: 0.01); XCTAssertEqual(g.phase, .attempt)
    }
    func testOtherModesNeverSeeTheYard() {
        _ = match()
        XCTAssertFalse(Self.marlow.world.dynamic.isEmpty)
        let r = Match(MatchConfig(mode: .brawl, seed: 1), map: Self.marlow)
        XCTAssertTrue(r.world.dynamic.isEmpty); XCTAssertEqual(r.me, 0)
    }
    /// How far your aim may drift and still make the shot, in degrees and in thumb travel. The number behind "is this fiddly?"
    func testAimWindows() {
        var r = CallRules(); r.playerBots = true
        var all: [(Float, Int, String)] = []
        for seed in 1...3 as ClosedRange<UInt64> {
            let m = match(r, seed: seed)
            var seen = 0
            while !m.ended && m.time < 2000 {
                m.step(player: Command()); m.events.removeAll()
                guard m.call.history.count > seen, let h = m.call.history.last else { continue }
                seen = m.call.history.count
                guard !h.matching, let k = m.call.call else { continue }
                func ok(_ y: Float, _ p: Float) -> Bool {
                    let d = direction(yaw: k.yaw + y, pitch: k.pitch + p), at = k.spot + V3(0, 1.42, 0) + rightOf(yaw: k.yaw + y) * 0.2 + d * 0.55
                    var q = ball(m, at, at + d, spec: Arsenal.all[k.spec].key); q.curve = k.bend * (q.family == .disc ? 0.95 : 0)
                    return m.call.yard.trace(q, m.world, time: 0, points: false).route.satisfies(k.route)
                }
                // Area of the window as an equivalent circle
                var n = 0; for i in -20...20 { for j in -20...20 where ok(Float(i) * 0.0045, Float(j) * 0.0045) { n += 1 } }
                all.append((sqrt(Float(n) / .pi) * 0.0045 * 180 / .pi * 2, k.route.steps.count, m.call.yard.sentence(k.route)))
            }
        }
        for s in 0...3 { let w = all.filter { $0.1 == s }.map(\.0).sorted(); if !w.isEmpty { print("window, \(s) steps: n=\(w.count) median \(w[w.count / 2])° worst \(w[0])° best \(w.last!)°") } }
    }
    /// A modelled thumb, not a person: 150 ms late, trembling, moving in whole points. It must also *remember* the aim, so its idea of the right angle is off by `memory` degrees.
    func testThumbModel() {
        var r = CallRules(); r.playerBots = true
        var calls: [(Match, CallShot.Call)] = [], rng = RNG(5)
        for seed in 1...4 as ClosedRange<UInt64> {
            let m = match(r, seed: seed); var seen = 0
            while !m.ended && m.time < 900 { m.step(player: Command()); m.events.removeAll(); if m.call.history.count > seen { seen = m.call.history.count; if !m.call.history.last!.matching, let k = m.call.call { calls.append((m, k)) } } }
        }
        func gauss() -> Float { sqrt(-2 * log(max(1e-6, rng.f()))) * cos(2 * .pi * rng.f()) }
        func rate(fine: Bool, memory: Float) -> Int {
            var made = 0, n = 0
            for (m, k) in calls { for _ in 0..<12 {
                let off = V2(gauss(), gauss()) * memory * .pi / 180
                var at = V2(rng.f(-0.5, 0.5), rng.f(-0.2, 0.2)), past: [V2] = [], still = 0, t = 0
                while still < 12 && t < 1500 {
                    t += 1; past.append(off - at); guard past.count > 9 else { continue }
                    let e = past.removeFirst()
                    var pts = e * 28 + V2(gauss(), gauss()) * 0.5; if simd_length(e) < 0.007 { still += 1; pts = V2(gauss(), gauss()) * 0.25 } else { still = 0 }
                    pts = V2(pts.x.rounded(), pts.y.rounded())
                    at += pts * TouchLook.perPoint * (fine ? TouchLook.care(pts) : 1)
                }
                // Tapping Fire with the same thumb nudges it a point or two
                let nudge = V2(gauss(), gauss()) * 1.5; at += nudge * TouchLook.perPoint * (fine ? TouchLook.care(nudge) : 1)
                let d = direction(yaw: k.yaw + at.x, pitch: k.pitch + at.y), from = k.spot + V3(0, 1.42, 0) + rightOf(yaw: k.yaw) * 0.2 + d * 0.55
                var q = ball(m, from, from + d, spec: Arsenal.all[k.spec].key); q.curve = q.family == .disc ? k.bend * 0.95 : 0
                n += 1; if m.call.yard.trace(q, m.world, time: 0, points: false).route.satisfies(k.route) { made += 1 }
            } }
            return made * 100 / max(1, n)
        }
        print("thumb: \(calls.count) calls"); for mem in [0, 0.5, 1, 1.5, 2] as [Float] { print("thumb: remembers aim to \(mem)°: plain drag \(rate(fine: false, memory: mem))%  fine drag \(rate(fine: true, memory: mem))%") }
        XCTAssertGreaterThan(rate(fine: true, memory: 0), 80)
        XCTAssertGreaterThan(rate(fine: true, memory: 0), rate(fine: false, memory: 0) - 3)
    }
}
