import XCTest
import simd
@testable import DartsCore

final class BallisticsTests: XCTestCase {
    func testDartCrossesThirtyMetresInAboutASecond() {
        let s = Ballistics.solve(family: .dart, speed: Family.dart.ammo.speed, distance: 30)
        XCTAssertEqual(s.time, 1.1, accuracy: 0.2)
        XCTAssertGreaterThan(s.drop, 0.8)
    }
    func testBallsAreFasterButDropMoreThanDiscs() {
        let b = Ballistics.solve(family: .ball, speed: 41, distance: 20), d = Ballistics.solve(family: .disc, speed: 19, distance: 20)
        XCTAssertLessThan(b.time, d.time)
        XCTAssertLessThan(d.drop, 0.7)
    }
    func testDiscCurvesWithoutGainingSpeed() {
        var p = V3.zero, v = V3(0, 0, -19)
        for _ in 0..<60 { Ballistics.step(pos: &p, vel: &v, family: .disc, curve: 0.9, dt: 1 / 60) }
        XCTAssertGreaterThan(p.x, 3, "positive curve bends right of -z")
        XCTAssertLessThanOrEqual(simd_length(v), 19.01)
    }
    func testBallBankShotIsDeterministicAndStillTags() {
        func run() -> V3 {
            let w = CollisionWorld(terrain: HeightField(extent: 40, step: 2) { _, _ in 0 }, extent: 40)
            w.add(Collider(lo: V3(5, 0, -30), hi: V3(5.3, 4, 30)))
            var p = V3(0, 1.5, 0), v = simd_normalize(V3(1, 0, -1)) * 41
            for _ in 0..<30 {
                let a = p
                Ballistics.step(pos: &p, vel: &v, family: .ball, curve: 0, dt: 1 / 60)
                if let h = w.raycast(a, p, radius: 0.05) { p = h.point + h.normal * 0.03; v = Ballistics.reflect(v, h.normal, family: .ball) }
            }
            return p
        }
        let a = run()
        XCTAssertLessThan(a.x, 4.9); XCTAssertEqual(a, run())
    }
    func testEveryBlasterIsDodgeable() {
        // Docs/02: a player who sees the shot can move out of the way at the intended range.
        for s in Arsenal.all {
            let b = Blaster(s.id, tier: 3, mods: [.barrel, .power]), range: Float = s.shape == .long ? 40 : 20
            XCTAssertGreaterThan(Ballistics.solve(family: s.family, speed: b.speed, distance: range).time, 0.33, s.name)
        }
    }
    func testNoOneShotFromFullVestAndPadding() {
        for s in Arsenal.all { XCTAssertLessThan(Blaster(s.id, tier: 3).damage * 1.6 * Float(s.pellets), 200, s.name) }
    }
}

final class WorldTests: XCTestCase {
    static let marlow = Maps.marlowPoint()

    func testLootAndChestsAreOnReachableSurfaces() {
        let m = Self.marlow
        XCTAssertGreaterThan(m.loot.count, 150)
        for l in m.loot { XCTAssertLessThan(abs(m.world.ground(l.pos.x, l.pos.z, maxY: l.pos.y + 0.3, pad: 0).y - l.pos.y), 0.6, "loot at \(l.pos)") }
        let ground = m.chests.filter { abs($0.y - m.ground($0.x, $0.z)) < 0.6 }
        for c in ground { XCTAssertNotNil(m.nav.nearestOpen(c, within: 3), "chest at \(c)") }
    }
    func testNavConnectsEveryDistrict() {
        let m = Self.marlow
        for p in m.places {
            let path = m.nav.path(from: V3(0, 0, 20), to: p.pos, limit: 60000)
            XCTAssertGreaterThan(path.count, 1, p.name)
            XCTAssertLessThan(flatDistance(path.last!, m.nav.point(m.nav.nearestOpen(p.pos)!)), 3, p.name)
        }
    }
    func testWalkerIsStoppedByWallsAndClimbsStairs() {
        let w = CollisionWorld(terrain: HeightField(extent: 40, step: 2) { _, _ in 0 }, extent: 40)
        w.add(Collider(lo: V3(-5, 0, -5), hi: V3(5, 3, -4.7)))
        var p = V3(0, 0, -4.5)
        XCTAssertTrue(w.resolve(&p, radius: 0.38, height: 1.8, step: 0.5))
        XCTAssertGreaterThan(p.z, -4.33)
        w.add(Collider(kind: .ramp, lo: V3(10, 0, 0), hi: V3(17, 3.5, 2), axis: 0))
        XCTAssertEqual(w.ground(13.5, 1, maxY: 10).y, 1.75, accuracy: 0.05)
    }
}

final class MatchTests: XCTestCase {
    /// Runs until the match ends; returns simulated seconds.
    @discardableResult
    private func play(_ m: Match, limit: Float = 700, each: ((Match) -> Void)? = nil) -> Float {
        while !m.ended && m.time < limit {
            m.step(player: Command())
            each?(m)
            m.events.removeAll()
        }
        return m.time
    }

    func testSoloRoyaleFinishes() {
        for seed in 1...4 as ClosedRange<UInt64> {
            let m = Match(MatchConfig(mode: .royaleSolo, seed: seed, difficulty: .regular, playerIsBot: true))
            var tags = 0, soaked = 0
            let start = Date()
            let t = play(m) { m in
                for e in m.events { if case .out(_, let by, _) = e { if by == nil { soaked += 1 } else { tags += 1 } } }
                for c in m.contenders { XCTAssertTrue(c.pos.x.isFinite && c.pos.y > -6 && c.pos.y < 110) }
            }
            let cost = Date().timeIntervalSince(start) / Double(t) * 1000 / 60
            print("solo seed \(seed): \(Int(t))s tags=\(tags) soaked=\(soaked) hit%=\(Int(100 * m.contenders.reduce(0) { $0 + $1.stats.hits } / max(1, m.contenders.reduce(0) { $0 + $1.stats.shots }))) cost=\(String(format: "%.3f", cost))ms/tick pickups=\(m.pickups.count)")
            XCTAssertTrue(m.ended); XCTAssertNotNil(m.winner)
            XCTAssertGreaterThan(tags, soaked, "bots should be tagging each other, not drowning")
            XCTAssertEqual(m.contenders.filter { $0.placement == 1 }.count, 1)
            XCTAssertEqual(Set(m.contenders.map(\.placement)).count, m.contenders.count, "solo placements are unique")
        }
    }
    func testSquadsRoyaleFinishesWithRevives() {
        var revives = 0
        for seed in 10...12 as ClosedRange<UInt64> {
            let m = Match(MatchConfig(mode: .royaleSquads, seed: seed, difficulty: .regular, playerIsBot: true))
            let t = play(m)
            revives += m.contenders.reduce(0) { $0 + $1.stats.revives }
            print("squads seed \(seed): \(Int(t))s revives so far \(revives)")
            XCTAssertTrue(m.ended)
        }
        XCTAssertGreaterThan(revives, 0)
    }
    func testBrawlScoresInEveryArena() {
        for a in Match.arenas.indices {
            let m = Match(MatchConfig(mode: .brawl, seed: 5, difficulty: .regular, arena: a, playerIsBot: true))
            let t = play(m, limit: 320)
            print("brawl \(Match.arenas[a].name): \(Int(t))s \(m.scores)")
            XCTAssertTrue(m.ended); XCTAssertGreaterThan(m.scores[0] + m.scores[1], 15)
        }
    }
    func testSameSeedSameMatch() {
        func run() -> [V3] {
            let m = Match(MatchConfig(mode: .brawl, seed: 9, playerIsBot: true))
            for _ in 0..<3600 { m.step(player: Command()); m.events.removeAll() }
            return m.contenders.map(\.pos)
        }
        XCTAssertEqual(run(), run())
    }
    func testIdlePlayerIsLaunchedLandsAndEventuallyLoses() {
        let m = Match(MatchConfig(mode: .royaleSolo, seed: 3, difficulty: .regular))
        play(m) { XCTAssertFalse($0.player.life == .active && $0.time < 15) }
        XCTAssertEqual(m.player.life, .out)
    }
}

final class HandlingTests: XCTestCase {
    private func range() -> Match { Match(MatchConfig(mode: .range)) }
    private func run(_ m: Match, _ s: Float, _ f: (Int) -> Command) -> [SimEvent] {
        var ev: [SimEvent] = []
        for i in 0..<Int(s * 60) { m.step(player: f(i)); ev += m.events; m.events.removeAll() }
        return ev
    }
    private func shots(_ e: [SimEvent]) -> Int { e.reduce(0) { if case .fired = $1 { return $0 + 1 }; return $0 } }

    func testSnapPrimeIsFasterThanHolding() {
        func time(_ snap: Bool) -> Int {
            let m = range(); m.player.hands = [Blaster(Arsenal.index("lever"))]
            return shots(run(m, 4) { i in var c = Command(); c.fire = snap ? i % 28 < 2 : true; return c })
        }
        XCTAssertGreaterThan(time(true), time(false))
    }
    func testFlywheelNeedsRevAndTankNeedsRelease() {
        let m = range(); m.player.hands = [Blaster(Arsenal.index("carbine"))]
        XCTAssertEqual(shots(run(m, 0.2) { _ in var c = Command(); c.fire = true; return c }), 0)
        XCTAssertGreaterThan(shots(run(m, 1) { _ in var c = Command(); c.fire = true; return c }), 5)
        let n = range(); n.player.hands = [Blaster(Arsenal.index("foghorn"))]
        XCTAssertEqual(shots(run(n, 2) { _ in var c = Command(); c.fire = true; return c }), 0)
        XCTAssertEqual(shots(run(n, 0.2) { _ in Command() }), 1)
    }
    func testDartHitsTheTenMetreTarget() {
        let m = range(); m.player.pos = V3(-5.5, 0.1, -2.2); m.player.hands = [Blaster(Arsenal.index("lever"))]
        let ev = run(m, 2) { i in var c = Command(); c.fire = i == 5; c.pitch = 0.015; c.aimPoint = V3(-5.5, 1.7, -12); return c }
        XCTAssertTrue(ev.contains { if case .targetHit = $0 { return true }; return false })
        XCTAssertNotNil(m.range.chrono)
    }
    func testDrillRunsToTheEnd() {
        let m = range(); m.startDrill()
        let ev = run(m, 61) { _ in Command() }
        XCTAssertTrue(ev.contains { if case .drill(started: false) = $0 { return true }; return false })
    }
    func testLessonAdvancesAndCanBeSkippedThrough() {
        let m = range(); m.startLesson(0)
        for i in 1..<Match.lessons.count { m.startLesson(i) }
        m.startLesson(Match.lessons.count)
        XCTAssertEqual(m.range.lesson, -1)
    }
    func testVestZerosTagOutAndPaddingAbsorbsFirst() {
        let m = Match(MatchConfig(mode: .brawl, seed: 2))
        let t = m.contenders[1]
        m.damage(t, by: 0, amount: 60, zone: .vest, at: t.chest, spec: 6)
        XCTAssertEqual(t.padding, 0); XCTAssertEqual(t.vest, 90)
        m.damage(t, by: 0, amount: 200, zone: .vest, at: t.chest, spec: 6)
        XCTAssertEqual(t.life, .out); XCTAssertEqual(m.scores[0], 1); XCTAssertEqual(m.player.stats.tags, 1)
    }
}

final class InputTests: XCTestCase {
    private let dt: Float = 1 / 60
    private func map(_ m: inout PadMapper, canUse: Bool = false, aiming: Bool = false, _ s: LookSettings = LookSettings(), _ edit: (inout PadState) -> Void) -> PadMapper.Output {
        var p = PadState(); edit(&p)
        return m.map(p, canUse: canUse, aiming: aiming, settings: s, dt: dt)
    }
    func testDeadzoneIgnoresDriftAndReachesFull() {
        XCTAssertEqual(PadMapper.deadzone(V2(0.1, 0.05)), .zero)
        XCTAssertEqual(simd_length(PadMapper.deadzone(V2(0, 1))), 1, accuracy: 0.001)
        XCTAssertLessThan(simd_length(PadMapper.deadzone(V2(0.16, 0))), 0.05)
    }
    func testTriggersFireAndAim() {
        var m = PadMapper()
        let o = map(&m) { $0.rt = 1; $0.lt = 1 }
        XCTAssertTrue(o.command.fire); XCTAssertTrue(o.command.aim)
        let r = map(&m) { $0.rt = 0.1; $0.lt = 0.1 }
        XCTAssertFalse(r.command.fire); XCTAssertFalse(r.command.aim)
    }
    func testXUsesWhatIsInReachOtherwiseReloads() {
        var m = PadMapper()
        let use = map(&m, canUse: true) { $0.x = true }, reload = map(&m) { $0.x = true }
        XCTAssertTrue(use.command.interact); XCTAssertFalse(use.command.reload)
        XCTAssertTrue(reload.command.reload); XCTAssertFalse(reload.command.interact)
    }
    func testSprintLatchesAndDropsWhenYouStop() {
        var m = PadMapper()
        XCTAssertTrue(map(&m) { $0.left = V2(0, 1); $0.l3 = true }.command.sprint)
        XCTAssertTrue(map(&m) { $0.left = V2(0, 1) }.command.sprint)
        XCTAssertFalse(map(&m) { _ in }.command.sprint)
    }
    func testCrouchTogglesAndJumpStandsUp() {
        var m = PadMapper()
        XCTAssertTrue(map(&m) { $0.b = true }.command.crouch)
        XCTAssertTrue(map(&m) { _ in }.command.crouch)
        XCTAssertFalse(map(&m) { $0.a = true }.command.crouch)
    }
    func testSprintingPressOfBStillCrouchesSoYouSlide() {
        var m = PadMapper()
        _ = map(&m) { $0.left = V2(0, 1); $0.l3 = true }
        XCTAssertTrue(map(&m) { $0.left = V2(0, 1); $0.b = true }.command.crouch)
        XCTAssertFalse(map(&m) { $0.left = V2(0, 1) }.command.crouch)
    }
    func testMenuButtonsAreEdges() {
        var m = PadMapper()
        XCTAssertTrue(map(&m) { $0.menu = true }.pause)
        XCTAssertFalse(map(&m) { $0.menu = true }.pause)
    }
    func testInvertAndAimSpeed() {
        var a = PadMapper(), b = PadMapper(), c = PadMapper(), inv = LookSettings(); inv.invertY = true
        let n = map(&a) { $0.right = V2(0, 0.7) }.look.y, i = map(&b, inv) { $0.right = V2(0, 0.7) }.look.y, s = map(&c, aiming: true) { $0.right = V2(0, 0.7) }.look.y
        XCTAssertEqual(n, -i, accuracy: 1e-6); XCTAssertEqual(s, n * 0.62, accuracy: 1e-5)
    }
    func testAssistSlowsNearATargetOnlyNudgesWhenEngagedAndNeverLeads() {
        let t = [(pos: V3(0, 0, -15), vel: V3(5, 0, 0))]
        func ev(_ yaw: Float, _ engaged: Bool) -> (friction: Float, nudge: V2) { AimAssist.evaluate(eye: .zero, yaw: yaw, pitch: 0, targets: t, playerVel: .zero, engaged: engaged, dt: dt) }
        XCTAssertLessThan(ev(0, false).friction, 0.7); XCTAssertEqual(ev(0, false).nudge, .zero)
        XCTAssertEqual(ev(1, true).friction, 1)
        let full = yawPitch(V3(5 * dt, 0, -15)).yaw
        XCTAssertLessThan(ev(0, true).nudge.x, 0)                       // follows to the right
        XCTAssertLessThan(abs(ev(0, true).nudge.x), abs(full) * 0.5)    // less than half the motion, so you still do the tracking
    }
}
