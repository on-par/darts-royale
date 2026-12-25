import XCTest
import simd
@testable import DartsCore

final class GaitTests: XCTestCase {
    private let n = 2000
    /// The biggest change between neighbouring samples, once round the cycle and over the join.
    private func jump(_ f: (Float) -> Float) -> Float { (0..<n).map { abs(f(Float(($0 + 1) % n) / Float(n)) - f(Float($0) / Float(n))) }.max()! }

    /// Hips used to drop 2 cm in one frame as each foot landed and left.
    func testRunNeverSnaps() {
        for (stance, run) in [(0.60, 0), (0.45, 0.5), (0.29, 0.92), (0.22, 1)] as [(Float, Float)] {
            XCTAssertLessThan(jump { Gait.bob($0, stance: stance) }, 0.01)
            XCTAssertLessThan(jump { Gait.foot($0, stance: stance, run: run).along }, 0.01)
            XCTAssertLessThan(jump { Gait.foot($0, stance: stance, run: run).lift }, 0.01)
            XCTAssertLessThan(jump { Gait.foot($0, stance: stance, run: run).tip }, 0.02)
            XCTAssertEqual(Gait.bob(stance / 2, stance: stance), -0.5, accuracy: 0.001, "lowest over a planted foot")
        }
    }
    func testCrawlPlantsAndLifts() {
        XCTAssertLessThan(jump { Gait.crawl($0).along }, 0.01); XCTAssertLessThan(jump { Gait.crawl($0).lift }, 0.01)
        // A planted limb goes back exactly as far as the body goes forward
        let a = Gait.crawl(0.1), b = Gait.crawl(0.3)
        XCTAssertEqual(a.along - b.along, 0.2 * Gait.crawlStride, accuracy: 0.001); XCTAssertEqual(a.lift + b.lift, 0)
        XCTAssertGreaterThan(Gait.crawl(0.775).lift, 0.05)
    }
    /// The crawl is animated from velocity, which a downed Contender never used to have.
    func testDownedCrawlHasVelocity() {
        let m = Match(MatchConfig(mode: .range)), c = m.player
        c.life = .downed; c.downTime = 45
        var go = Command(); go.move = V2(0, 1)
        m.step(player: go); let from = c.pos
        for _ in 0..<30 { m.step(player: go) }
        XCTAssertEqual(simd_length(flat(c.vel)), 1.1, accuracy: 0.01)
        XCTAssertEqual(flatDistance(c.pos, from), 0.55, accuracy: 0.02)
        XCTAssertEqual(c.pos.y, m.groundY(c.pos, maxY: c.pos.y + 0.5).y, accuracy: 0.01)
        m.step(player: Command())
        XCTAssertEqual(simd_length(flat(c.vel)), 0)
    }
}
