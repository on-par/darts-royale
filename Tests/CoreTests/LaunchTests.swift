import XCTest
import simd
@testable import DartsCore

final class LaunchTests: XCTestCase {
    static let marlow = Maps.marlowPoint()
    private func royale(_ seed: UInt64, squads: Bool = false) -> Match { Match(MatchConfig(mode: squads ? .royaleSquads : .royaleSolo, seed: seed), map: Self.marlow) }
    /// Launch times by contender id over the ride.
    private func ride(_ m: Match, seconds: Float = 21, _ cmd: (Match, Int) -> Command = { _, _ in Command() }) -> [Int: Float] {
        var out: [Int: Float] = [:], i = 0
        while m.time < seconds {
            m.step(player: cmd(m, i)); i += 1
            for e in m.events { if case .launch(let w) = e { XCTAssertNil(out[w], "fired twice"); out[w] = m.time } }
            m.events.removeAll()
        }
        return out
    }
    private func press(_ at: Int, _ edit: @escaping (inout Command) -> Void) -> (Match, Int) -> Command { { _, i in var c = Command(); if i == at { edit(&c) }; return c } }

    func testEveryLaunchButtonWorksOnTheTickItIsPressed() {
        // A seed whose ball comes up late, so nothing but the button can be what fires us
        let late = (1...60 as ClosedRange<UInt64>).first { royale($0).lottery.bag.firstIndex { $0.team == 0 }! > 20 }!
        for tick in [0, 1, 40, 300, 780] {
            for edit in [{ $0.interact = true }, { $0.jump = true }] as [(inout Command) -> Void] {
                let m = royale(late)
                for i in 0...tick { XCTAssertEqual(m.player.life, .aboard); m.step(player: press(tick, edit)(m, i)) }
                XCTAssertEqual(m.player.life, .gliding, "pressed on tick \(tick)")
            }
        }
    }
    func testControllerAAndXBothLaunch() {
        for edit in [{ $0.a = true }, { $0.x = true }] as [(inout PadState) -> Void] {
            var pad = PadMapper(), p = PadState(); edit(&p)
            let m = royale(8)
            m.step(player: pad.map(PadState(), canUse: true, aiming: false, settings: LookSettings(), dt: Match.dt).command)
            m.step(player: pad.map(p, canUse: true, aiming: false, settings: LookSettings(), dt: Match.dt).command)
            XCTAssertEqual(m.player.life, .gliding)
        }
    }
    func testLaunchingEarlyLandsOnTheIsland() {
        for seed in 1...6 as ClosedRange<UInt64> {
            let m = royale(seed), yaw = m.bargeYaw
            for i in 0..<1500 where m.player.life != .active { var c = Command(); c.interact = i == 5; c.yaw = yaw; m.step(player: c); m.events.removeAll() }
            XCTAssertEqual(m.player.life, .active); XCTAssertLessThan(m.time, 14)
            XCTAssertLessThan(abs(m.player.pos.x), 140); XCTAssertLessThan(abs(m.player.pos.z), 140)
        }
    }
    func testPlayerLeavesOnTheCameraSideFacingForwardsOrBack() {
        for (turn, right) in [(Float(0), true), (.pi, false)] {
            let m = royale(4), yaw = m.bargeYaw + turn
            m.step(player: { var c = Command(); c.interact = true; c.yaw = yaw; return c }())
            XCTAssertEqual(Cannon.side(m.player.cannon) > 0, right)
        }
    }
    func testDrawIsDeterministicAndClearsTheDeck() {
        for squads in [false, true] {
            let a = ride(royale(5, squads: squads)), b = ride(royale(5, squads: squads))
            XCTAssertEqual(a, b); XCTAssertEqual(a.count, 24, "nobody is stuck aboard")
        }
        XCTAssertNotEqual(ride(royale(5)), ride(royale(6)))
    }
    func testWaitingPlayerIsFairlyPlacedAndBotsGoBeforeAndAfter() {
        var ranks: [Int] = []
        for seed in 1...40 as ClosedRange<UInt64> {
            let t = ride(royale(seed)), mine = t[0]!
            ranks.append(t.values.filter { $0 < mine }.count)
            XCTAssertGreaterThan(t.values.filter { $0 < 10 }.count, 5); XCTAssertGreaterThan(t.values.filter { $0 >= 10 }.count, 5)
        }
        let mean = Float(ranks.reduce(0, +)) / Float(ranks.count)
        print("player launch rank over 40 seeds: mean \(mean) \(ranks.sorted())")
        // An even draw averages 11.5; "always last" would be 23
        XCTAssertGreaterThan(mean, 8); XCTAssertLessThan(mean, 15)
        XCTAssertLessThan(ranks.min()!, 6); XCTAssertLessThan(ranks.filter { $0 >= 22 }.count, 8)
    }
    func testThrowingTheBallBackBuysALaterDraw() {
        var bought = 0
        for seed in 1...12 as ClosedRange<UInt64> {
            var thrown: Float?
            let t = ride(royale(seed)) { m, _ in var c = Command(); if thrown == nil, m.canThrowBack { c.swap = true; thrown = m.time }; return c }
            XCTAssertEqual(t.count, 24)
            if let thrown { bought += 1; XCTAssertGreaterThan(t[0]!, thrown + Lottery.fuse) }
        }
        XCTAssertGreaterThan(bought, 4)
    }
    func testSquadsLeaveAndLandTogether() {
        for early in [true, false] {
            let m = royale(11, squads: true)
            let t = ride(m, seconds: 45, press(early ? 30 : -1) { $0.interact = true })
            for team in 0..<6 {
                let times = (0..<4).map { t[team * 4 + $0]! }
                XCTAssertLessThan(times.max()! - times.min()!, 1.2, "team \(team)")
            }
            if early { XCTAssertLessThan(t[0]!, 1) }
        }
        // Landing spots, taken as each one touches down
        let m = royale(11, squads: true); var spots: [Int: V3] = [:]
        while m.time < 45 { m.step(player: Command()); for e in m.events { if case .land(let w) = e, spots[w] == nil { spots[w] = m.contenders[w].pos } }; m.events.removeAll() }
        for team in 0..<6 {
            let s = (0..<4).compactMap { spots[team * 4 + $0] }
            XCTAssertEqual(s.count, 4)
            for p in s { XCTAssertLessThan(flatDistance(p, s[0]), 60, "team \(team)") }
        }
    }
}
