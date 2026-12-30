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
    private func at(_ p: CallPlace, seed: UInt64 = 1, twists: Bool = false, bots: Bool = false) -> Match { var r = CallRules(); r.place = p; r.twists = twists; r.playerBots = bots; return match(r, seed: seed) }

    func testBeachIsRich() { rich(.beach) }
    func testGolfIsRich() { rich(.golf) }
    func testDocksAreRich() { rich(.docks) }
    func testSquareIsRich() { rich(.square) }
    /// Every target, every thing to pass and most things to bank off are in reach, and what you bank off has a name.
    private func rich(_ place: CallPlace) {
        let m = at(place), y = m.call.yard
        var routes: [String: Int] = [:], hit = Set<Int>(), rng = RNG(3), steps = Set<ShotStep>(), touches = 0, nameless: [String: Int] = [:]
        for k in 0..<50000 {
            let spec = rng.pick(CallRules.blasters), yaw = y.yaw + rng.f(-1.1, 1.1), d = direction(yaw: yaw, pitch: rng.f(-0.2, 0.36))
            let at = V3(rng.f(y.lo.x, y.hi.x), 1.5, rng.f(y.lo.z, y.hi.z)), when = Float(k % 97) * 0.13
            var p = ball(m, at, at + d, spec: spec); if spec == "skimmer" { p.curve = rng.f(-0.95, 0.95) }
            var q = p, t = when, s: [ShotStep] = []
            var odd: [String] = [], n = 0, struck = false
            while !q.spent {
                switch y.advance(&q, m.world, time: t, &s) { case .bounce(let c): n += 1; if y.surface(at: c) == nil { odd.append("\(Int(c.x)),\(Int(c.y)),\(Int(c.z))") }; case .target: struck = true; default: break }
                t += Match.dt
            }
            if struck { touches += n; for o in odd { nameless[o, default: 0] += 1 } }
            let r = y.trace(p, m.world, time: when, points: false).route
            steps.formUnion(r.steps)
            if r.target >= 0 { hit.insert(r.target); routes[y.sentence(r), default: 0] += 1 }
        }
        print("\(place): \(routes.count) different shots, nameless bounces \(nameless.values.reduce(0, +)) of \(touches): \(nameless.sorted { $0.value > $1.value }.prefix(6).map { "\($0.key) x\($0.value)" })")
        for r in routes.sorted(by: { $0.value > $1.value }).prefix(40) { print("  \(r.value)  \(r.key)") }
        XCTAssertEqual(hit.count, y.targets.count, "out of reach: \(y.targets.indices.filter { !hit.contains($0) }.map { y.targets[$0].name })")
        for i in y.gates.indices { XCTAssertTrue(steps.contains(.through(i)), "nothing goes \(y.gates[i].name)") }
        XCTAssertGreaterThan(routes.count, 45)
        XCTAssertLessThan(Float(nameless.values.reduce(0, +)), Float(touches) * 0.05)
    }
    /// The whole event rests on this: what the line shows is what the foam does.
    func testTheAimLineMatchesTheRealShot() {
        var rng = RNG(8), checked = 0
        for k in 0..<64 {
            let m = at(CallPlace.yards[k / 4 % 4], seed: UInt64(k + 1)), c = m.player
            c.active = k % 4
            if k >= 32 { m.call.yard.wind = V3(4, 0, -3) }
            var cmd = Command(); cmd.aim = true; cmd.yaw = m.call.yard.yaw + rng.f(-0.9, 0.9); cmd.pitch = rng.f(-0.2, 0.15); cmd.move.x = k % 4 == 1 ? rng.f(-1, 1) : 0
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
        XCTAssertEqual(checked, 64)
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
    /// A whole tour with twists: everybody calls once per place, then the games move on, and bots cope with every twist.
    func testTourVisitsEverywhereWithTwists() {
        var seen = Set<Int>(), twists: [CallTwist: (made: Int, tries: Int)] = [:], byPlace: [CallPlace: (made: Int, tries: Int)] = [:], calls = 0, dropped = 0, minutes: [Int] = []
        for seed in 1...10 as ClosedRange<UInt64> {
            let m = at(.tour, seed: seed, twists: true, bots: true); var n = 0
            while !m.ended && m.time < 3000 {
                m.step(player: Command()); m.events.removeAll(); seen.insert(m.call.yard.place.rawValue)
                if m.call.history.count > n { n = m.call.history.count; let h = m.call.history.last!, g = m.call!
                    if let t = g.twist { twists[t, default: (0, 0)].tries += 1; if h.made { twists[t]!.made += 1 } }
                    byPlace[g.yard.place, default: (0, 0)].tries += 1; if h.made { byPlace[g.yard.place]!.made += 1 }
                    if !h.matching { calls += 1
                        if g.twist == .bank { XCTAssertTrue(h.text.lowercased().contains("off ")) }
                        if g.twist == .superball { XCTAssertEqual(Arsenal.all[g.call!.spec].key, "superball") }
                        if g.twist == .far { XCTAssertGreaterThanOrEqual(flatDistance(g.call!.spot, g.yard.targets[h.route.target].pos), CallTwist.longShot) } } }
                if m.call.phase == .verdict && m.call.call == nil && m.call.timer > 2.59 { dropped += 1 }
            }
            XCTAssertTrue(m.ended, "seed \(seed)"); minutes.append(Int(m.time))
        }
        print("tour: \(calls) calls, \(dropped) ran out of time, seconds \(minutes)"); for (k, v) in twists { print("  \(k.name): \(v.made)/\(v.tries)") }; for (k, v) in byPlace { print("  \(k.name): \(v.made)/\(v.tries)") }
        XCTAssertEqual(seen.count, 4); XCTAssertEqual(twists.count, CallTwist.allCases.count)
        XCTAssertLessThan(dropped * 20, calls)
    }
    func testPipeAndTrampolineDoWhatTheySay() {
        let m = at(.golf), y = m.call.yard, mouth = y.gates[0].pos
        for spec in CallRules.blasters {
            let r = y.trace(ball(m, V3(-34, 1.35, 62), mouth, lift: spec == "dip" ? 0.6 : 0, spec: spec), m.world, time: 0).route
            XCTAssertEqual(y.sentence(r), "In the big pipe, bang the gong", spec)
        }
        // A dart sticks to a wall but not to a bouncy castle
        let wall = y.trace(ball(m, V3(-37, 2.5, 60), V3(-37, 2.6, 43), spec: "popper"), m.world, time: 0); XCTAssertTrue(wall.bounces.isEmpty)
        let castle = y.trace(ball(m, V3(-46, 1.5, 60), V3(-57.3, 1.6, 50), spec: "popper"), m.world, time: 0)
        XCTAssertEqual(castle.route.steps.first.map(y.words), "off the bouncy castle")
    }
    func testDoubleTroubleCostsTwoAndNeverMoreThanTheWord() {
        for seed in 1...6 as ClosedRange<UInt64> {
            let m = at(.square, seed: seed, twists: true, bots: true); var before = m.call.seats.map(\.letters)
            while !m.ended && m.time < 3000 {
                let cost = m.call.cost; m.step(player: Command()); m.events.removeAll(); let now = m.call.seats.map(\.letters)
                for i in now.indices where now[i] != before[i] { XCTAssertEqual(now[i], min(4, before[i] + cost)) }
                before = now
            }
        }
    }
    func testSameSeedSameGame() {
        func run() -> [String] { var r = CallRules(); r.playerBots = true; r.place = .tour; r.twists = true; let m = match(r, seed: 5); play(m); return m.call.history.map { "\($0.seat)\($0.made)\($0.route)" } }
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
    /// The filmed shots go in through the game's own trigger, take after take.
    func testStuntsGoIn() {
        let calls = ["boat": "Off the boat, bop the duck", "pier": "Off the pier, off the sea, off the scoreboard, off the sea, bop the duck",
                     "ring": "Through the life ring, off the boat, off the scoreboard, off the sea, bop the duck"]
        for (k, s) in Stunt.all {
            var r = CallRules(); r.stunt = s
            let m = match(r); m.events.removeAll()
            XCTAssertEqual(m.call.yard.sentence(m.call.call!.route), calls[k], k)
            for _ in 0..<(60 * 60) { m.step(player: m.stuntCommand(s)); m.events.removeAll() }
            XCTAssertGreaterThan(m.call.history.count, 3, k)
            XCTAssertTrue(m.call.history.allSatisfy(\.made), "\(k): \(m.call.history.filter { !$0.made }.count) of \(m.call.history.count) missed")
            XCTAssertEqual(m.call.seats[0].letters, 0)
        }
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
        func gauss() -> Float { sqrt(-2 * DartsCore.log(max(1e-6, rng.f()))) * DartsCore.cos(2 * .pi * rng.f()) }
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
