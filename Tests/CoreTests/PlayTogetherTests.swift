import XCTest
import simd
@testable import DartsCore

final class PlayTogetherTests: XCTestCase {
    func testOwnMathsAgreesWithTheSystems() {
        var rng = RNG(5)
        for _ in 0..<200_000 {
            let a = rng.f(-60, 60), b = rng.f(-60, 60), u = rng.f(-1, 1), p = rng.f(1e-6, 500)
            XCTAssertEqual(DartsCore.sin(a), Float(Foundation.sin(Double(a))), accuracy: 2e-7); XCTAssertEqual(DartsCore.cos(a), Float(Foundation.cos(Double(a))), accuracy: 2e-7)
            XCTAssertEqual(DartsCore.atan2(a, b), Float(Foundation.atan2(Double(a), Double(b))), accuracy: 5e-7); XCTAssertEqual(DartsCore.acos(u), Float(Foundation.acos(Double(u))), accuracy: 5e-7)
            XCTAssertEqual(DartsCore.exp(a / 6), Float(Foundation.exp(Double(a / 6))), accuracy: 1e-6 * max(1, DartsCore.exp(a / 6))); XCTAssertEqual(DartsCore.log(p), Float(Foundation.log(Double(p))), accuracy: 1e-6)
        }
        for (y, x) in [(0, -1), (0, 1), (-0.0, -1), (1, 0), (-1, 0), (0, 0), (0, -0.0), (-0.0, -0.0)] as [(Float, Float)] { XCTAssertEqual(DartsCore.atan2(y, x), Float(Foundation.atan2(Double(y), Double(x))), accuracy: 1e-6) }
        XCTAssertEqual(DartsCore.exp(-1000), 0); XCTAssertEqual(DartsCore.exp(0), 1)
    }

    /// Someone mashing buttons.
    struct Masher {
        var rng: RNG, c = Command(), hold = 0
        mutating func next(_ m: Match, _ seat: Int) -> Command {
            hold -= 1
            if hold <= 0 {
                hold = 5 + rng.int(30)
                let me = m.contenders[seat], foe = m.contenders[1 - seat]
                let a = yawPitch(foe.chest - me.eye)
                c = Command(); c.move = V2(rng.f(-1, 1), rng.f(-0.3, 1)); c.yaw = a.yaw + rng.f(-0.12, 0.12); c.pitch = a.pitch + rng.f(-0.03, 0.12)
                if m.mode == .callShot { c.yaw = m.call.yard.yaw + rng.f(-0.9, 0.9); c.pitch = rng.f(-0.2, 0.3) }
                c.aimPoint = me.eye + direction(yaw: c.yaw, pitch: c.pitch) * 14
                for k in [\Command.fire, \.aim, \.sprint, \.jump, \.swap, \.interact] { c[keyPath: k] = rng.chance(0.4) }
                c.crouch = rng.chance(0.1); c.roll = rng.chance(0.1); c.gadget = rng.chance(0.1); c.snack = rng.chance(0.1); c.melee = rng.chance(0.1); c.select = rng.chance(0.1) ? rng.int(4) : nil
            }
            return c
        }
    }
    /// Two devices with their own copies of the town, a bad network between them, and different frame rates.
    private func pair(_ mode: Mode, seconds: Int, loss: Float, seed: UInt64 = 4) -> (Match, Match, Lockstep, Lockstep, frames: Int) {
        var cfg = MatchConfig(mode: mode, seed: seed); cfg.players = [PlayerCard(name: "Ann", loadout: 6), PlayerCard(name: "Bo", loadout: 3)]
        cfg.call = CallRules(humans: 2, bots: 0, word: "POP", place: .tour, twists: true)
        let ms = (0..<2).map { i -> Match in var c = cfg; c.seat = i; return Match(c, map: Maps.marlowPoint()) }
        let ls = (0..<2).map { Lockstep(game: 9, seat: $0) }
        var hands = [Masher(rng: RNG(seed &+ 1)), Masher(rng: RNG(seed &+ 2))], net = RNG(seed &+ 3), post: [(to: Int, at: Int, data: Data)] = []
        var frame = 0, acc: [Float] = [0, 0]
        while ls[0].played < seconds * 60 && frame < seconds * 60 * 8 {
            frame += 1
            for m in post.filter({ $0.at <= frame }) { ls[m.to].receive(m.data) }
            post.removeAll { $0.at <= frame }
            for i in 0..<2 {
                let slow = i == 1                                          // the second draws at 30
                if slow && frame % 2 == 0 || (i == 1 && frame < 90) { continue }     // and was slower to load
                acc[i] += Match.dt * (slow ? 2 : 1) * ls[i].pace
                while acc[i] >= Match.dt {
                    ls[i].offer(hands[i].next(ms[i], i))
                    guard let c = ls[i].take() else { acc[i] = min(acc[i], Match.dt); break }
                    acc[i] -= Match.dt; ms[i].step(c); ms[i].events.removeAll(); ls[i].check(ms[i])
                }
                if !net.chance(loss) { post.append((1 - i, frame + 1 + net.int(3), ls[i].packet())) }
            }
        }
        while ms[1].tick < ms[0].tick || ms[0].tick < ms[1].tick {
            let i = ms[0].tick < ms[1].tick ? 0 : 1
            ls[i].receive(ls[1 - i].packet()); ls[i].offer(Command()); guard let c = ls[i].take() else { break }
            ms[i].step(c); ms[i].events.removeAll()
        }
        return (ms[0], ms[1], ls[0], ls[1], frame)
    }
    private func same(_ mode: Mode, _ s: Int, _ loss: Float, file: StaticString = #filePath, line: UInt = #line) {
        let (a, b, x, y, f) = pair(mode, seconds: s, loss: loss)
        XCTAssertGreaterThanOrEqual(a.tick, s * 60, "stuck", file: file, line: line)
        XCTAssertEqual(a.tick, b.tick, file: file, line: line); XCTAssertEqual(a.fingerprint, b.fingerprint, file: file, line: line)
        XCTAssertFalse(x.drifted || y.drifted, file: file, line: line)
        print("\(mode) loss \(loss): \(a.tick) ticks in \(f) frames, delays \(x.delay) \(y.delay), scores \(a.scores), print \(a.fingerprint)")
        XCTAssertLessThan(Float(f), Float(a.tick) * (loss > 0.2 ? 1.35 : 1.12) + 120, "runs slow", file: file, line: line)
    }
    func testBrawlStaysTheSame() { same(.brawl, 100, 0.03) }
    func testBrawlSurvivesATerribleNetwork() { same(.brawl, 40, 0.3) }
    func testCallYourShotStaysTheSame() { same(.callShot, 200, 0.03) }

    func testADifferenceIsNoticed() {
        let (a, b, x, y, _) = pair(.brawl, seconds: 3, loss: 0)
        b.contenders[0].pos.x += 0.001
        for _ in 0..<90 { for (m, l, o) in [(a, x, y), (b, y, x)] { l.offer(Command()); l.receive(o.packet()); if let c = l.take() { m.step(c); l.check(m) } } }
        XCTAssertTrue(x.drifted || y.drifted)
    }
    func testJunkFromTheNetworkIsHarmless() {
        var rng = RNG(77)
        let l = Lockstep(game: 9, seat: 0)
        for _ in 0..<20_000 { var d = Data((0..<rng.int(120)).map { _ in UInt8(rng.int(256)) }); if rng.chance(0.5) { d = Data([Wire.input, 9, 0, 0, 0]) + d }; l.receive(d) }
        l.offer(Command()); _ = l.take(); _ = l.packet()
        var c = Command(); c.move = V2(.nan, 9); c.aimPoint = V3(.infinity, 1, 2); c.select = 200; c.melee = true
        XCTAssertEqual(c.asSent.move, V2(0, 1)); XCTAssertEqual(c.asSent.aimPoint, V3(0, 1, 2)); XCTAssertNil(c.asSent.select); XCTAssertTrue(c.asSent.melee)
    }

    private func two(_ mode: Mode) -> Match {
        var c = MatchConfig(mode: mode, seed: 2); c.players = [PlayerCard(name: "Ann"), PlayerCard(name: "Bo")]; c.seat = 1; c.call = CallRules(humans: 2, bots: 0, place: .beach)
        return Match(c, map: Maps.marlowPoint())
    }
    func testADuelIsTwoPeopleAndEndsAtTen() {
        let m = two(.brawl)
        XCTAssertEqual(m.contenders.map(\.name), ["Ann", "Bo"]); XCTAssertTrue(m.contenders.allSatisfy { $0.bot == nil }); XCTAssertEqual(m.me, 1)
        for _ in 0..<10 { XCTAssertFalse(m.ended); m.tagOut(m.contenders[0], by: 1, spec: 6); for _ in 0..<250 { m.step([Command(), Command()]) } }
        XCTAssertTrue(m.ended); XCTAssertEqual(m.winner, 1)
    }
    func testTurnsNeedNoPassingAndAHeldTriggerDoesNotFire() {
        let m = two(.callShot); var c = Command()
        XCTAssertEqual(m.call.phase, .plan); XCTAssertEqual(m.call.up, 0); XCTAssertFalse(m.yours)
        c.fire = true; c.interact = true                                    // Bo leans on everything while Ann runs out of time
        while m.call.up == 0 { m.step([Command(), c]); XCTAssertTrue(m.projectiles.isEmpty) }
        XCTAssertEqual(m.call.phase, .plan); XCTAssertTrue(m.yours)
        for _ in 0..<60 { m.step([Command(), c]) }
        XCTAssertTrue(m.projectiles.isEmpty)
        c.fire = false; m.step([Command(), c]); c.fire = true; for _ in 0..<5 { m.step([Command(), c]) }
        XCTAssertFalse(m.projectiles.isEmpty)
    }

    /// The real thing: Bonjour and UDP between two links on this machine.
    func testTwoDevicesFindEachOtherAndPlay() throws {
        Link.loopback = true
        let a = Link(version: "t"), b = Link(version: "t")
        defer { a.close(); b.close() }
        func wait(_ s: Double, _ what: String, _ ok: () -> Bool) -> Bool { let end = Date().addingTimeInterval(s); while !ok() { if Date() > end { print("gave up waiting: \(what)"); return false }; RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }; return true }
        a.open(name: "Ann", loadout: 6, look: Data([1])); b.open(name: "Bo", loadout: 3, look: Data([2]))
        guard wait(8, "discovery", { a.peers.contains { $0.name == "Bo" } && b.peers.contains { $0.name == "Ann" } }) else { throw XCTSkip("No Bonjour on this machine") }
        a.join(a.peers.first { $0.name == "Bo" }!); b.join(b.peers.first { $0.name == "Ann" }!)       // both at once
        guard wait(8, "link", { a.status == .linked && b.status == .linked }) else { return XCTFail("never linked: \(a.status) \(b.status) \(a.problem ?? "") \(b.problem ?? "")") }
        XCTAssertNotEqual(a.isHost, b.isHost)
        let host = a.isHost ? a : b, guest = a.isHost ? b : a
        host.start(GameCall(mode: .callShot)); XCTAssertTrue(wait(3, "game") { guest.game != nil && guest.game == host.game })
        let g = host.game!, ca = try XCTUnwrap(host.config(g)), cb = try XCTUnwrap(guest.config(g))
        XCTAssertEqual(ca.players, cb.players); XCTAssertNotEqual(ca.seat, cb.seat); XCTAssertEqual(ca.seed, cb.seed)
        let la = host.lockstep!, lb = guest.lockstep!
        XCTAssertTrue(wait(5, "ticks") { for (k, l) in [(host, la), (guest, lb)] { l.offer(Command()); _ = l.take(); k.flush(l) }; return la.played > 60 && lb.played > 60 })
        host.playAgain(); XCTAssertTrue(wait(2, "asked") { guest.friendWantsAgain }); XCTAssertEqual(host.game, g)
        guest.playAgain(); XCTAssertTrue(wait(3, "rematch") { host.game?.id != g.id && guest.game == host.game })
        XCTAssertNotEqual(host.game?.hostSeat, g.hostSeat)
        host.wake(); guest.wake()                                           // as if both had been in the background
        _ = wait(0.3, "going quiet") { host.quiet && guest.quiet }
        let t = Date(); XCTAssertTrue(wait(12, "reconnect") { !host.quiet && !guest.quiet }); print("reconnected in \(Date().timeIntervalSince(t)) s")
        XCTAssertEqual(host.status, .linked); XCTAssertNotNil(guest.game); XCTAssertTrue(guest.lockstep === lb || guest.game?.id != g.id)
        guest.leaveGame(); XCTAssertTrue(wait(3, "leave") { host.game == nil }); _ = wait(0.5, "settle") { false }; XCTAssertNil(guest.game)
        guest.close(); XCTAssertTrue(wait(3, "bye") { host.status == .looking && host.friend == nil })
    }
}
