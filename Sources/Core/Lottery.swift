import Foundation
import simd

/// The Tumbler: how the barge decides who is fired next. Every crew (one contender, or a squad) has a numbered ball.
/// Balls come out in a random order along the whole route. The player can ignore it and launch at any moment,
/// take their turn when it comes up, or throw the ball back for a later one.
struct Lottery {
    struct Ball: Equatable { var team: Int, number: Int }
    static let fuse: Float = 3           // how long the player gets once their number is up
    static let lastDraw: Float = 0.85, lastCall: Float = 0.97    // fractions of the ride

    var rng: RNG
    var balls: [Ball] = []                       // index is the team
    var bag: [Ball] = []                         // still tumbling, next one out first
    var called: [(ball: Ball, time: Float)] = []
    var released: [Int: Float] = [:]             // team -> when its cannons started firing
    var fuse: (team: Int, ends: Float)?          // the player's crew has been called and is waiting
    var nextDraw: Float = 2.4

    init(teams: Int, seed: UInt64) {
        rng = RNG(seed)
        guard teams > 0 else { return }
        let numbers = Array(1...max(teams, 36)).shuffled(using: &rng)
        balls = (0..<teams).map { Ball(team: $0, number: numbers[$0]) }
        bag = balls.shuffled(using: &rng)
    }
    mutating func scheduleNext(_ now: Float, ride: Float) {
        let left = max(0, ride * Lottery.lastDraw - now)
        nextDraw = now + max(0.1, left / (Float(max(1, bag.count)) + 0.35) * rng.f(0.45, 1.35))
    }
}

/// Air cannons along the barge's rails, in the barge's own space: -z is forward, y = 0 is the deck.
enum Cannon {
    static let rows: [Float] = [-3.7, 0, 3.7], count = 6, tilt: Float = 0.62
    static func side(_ i: Int) -> Float { i < 3 ? 1 : -1 }
    static func base(_ i: Int) -> V3 { V3(side(i) * 2.75, 0.95, rows[i % 3]) }
    static func aim(_ i: Int) -> V3 { V3(side(i) * cos(tilt), sin(tilt), 0) }
    static func muzzle(_ i: Int) -> V3 { base(i) + aim(i) * 1.9 }
}

extension Match {
    var bargeYaw: Float { yawPitch(safeNormalize(barge.to - barge.from)).yaw }
    /// Barge space to world space.
    func onBarge(_ p: V3) -> V3 { bargePos + bargeTurn(p) }
    func bargeTurn(_ p: V3) -> V3 { simd_quatf(angle: bargeYaw, axis: V3(0, 1, 0)).act(p) }
    var tumblerRunning: Bool { mode.isRoyale && contenders.contains { $0.life == .aboard } }
    func crewName(_ team: Int) -> String {
        guard let lead = contenders.first(where: { $0.team == team }) else { return "" }
        return mode == .royaleSquads ? "\(lead.name)'s squad" : lead.name
    }

    func stepLottery() {
        guard !lottery.balls.isEmpty, lottery.released.count < lottery.balls.count else { return }
        if let f = lottery.fuse, time >= f.ends { release(f.team) }
        // Everyone waits while the player's ball is up, so taking the full three seconds costs no places
        if lottery.fuse == nil, time >= lottery.nextDraw, !lottery.bag.isEmpty {
            let b = lottery.bag.removeFirst()
            lottery.called.append((b, time))
            lottery.scheduleNext(time, ride: Match.bargeTime)
            emit(.called(team: b.team, number: b.number))
            if contenders.contains(where: { $0.team == b.team && $0.isPlayer }) {
                lottery.fuse = (b.team, min(time + Lottery.fuse, Match.bargeTime * Lottery.lastCall))
            } else { release(b.team) }
        }
        if barge.t >= Lottery.lastCall { for b in lottery.balls { release(b.team) } }
    }
    /// From now on this crew goes out one after another.
    func release(_ team: Int) {
        guard lottery.released[team] == nil else { return }
        lottery.released[team] = time
        lottery.bag.removeAll { $0.team == team }
        if lottery.fuse?.team == team { lottery.fuse = nil; lottery.scheduleNext(time, ride: Match.bargeTime) }
    }
    /// Not yet: the ball goes back in for a later draw.
    var canThrowBack: Bool { lottery.fuse != nil && !lottery.bag.isEmpty && time < Match.bargeTime * 0.75 }
    func throwBack() {
        guard let f = lottery.fuse else { return }
        guard canThrowBack else { emit(.denied(me, "Too late to throw it back")); return }
        let b = lottery.balls[f.team], n = lottery.bag.count
        lottery.bag.insert(b, at: min(n, 1) + lottery.rng.int(max(1, n)))
        lottery.fuse = nil; lottery.scheduleNext(time, ride: Match.bargeTime)
        emit(.tossed(b.number))
    }

    func ride(_ c: Contender, _ cmd: Command) {
        c.pos = bargePos; c.vel = .zero
        // Launch is Launch: the use button, the jump button and A on a controller all mean go
        let press = cmd.jump && !c.last.jump || cmd.interact && !c.last.interact
        if c.isPlayer && cmd.swap && !c.last.swap && !press { throwBack() }
        let turn = Float(mode == .royaleSquads ? contenders.filter { $0.team == c.team && $0.id < c.id }.count : 0) * 0.22
        let due = lottery.released[c.team].map { time >= $0 + turn } ?? false
        guard c.isPlayer && press || due || barge.t >= 1 else { return }
        release(c.team)
        let f = flat(direction(yaw: c.yaw, pitch: 0)), across = simd_dot(f, bargeTurn(V3(1, 0, 0)))
        // The player leaves on the camera's side, so the view never has to pass through the airship
        let right = c.isPlayer ? simd_dot(f + rightOf(yaw: c.yaw) * 0.6, bargeTurn(V3(1, 0, 0))) > 0 : abs(across) > 0.2 ? across > 0 : c.id % 2 == 0
        c.cannon = (right ? 0 : 3) + (c.id / 2 + 1) % 3
        c.life = .gliding; c.onGround = false
        c.pos = onBarge(Cannon.muzzle(c.cannon)); c.prevPos = c.pos
        c.vel = bargeTurn(Cannon.aim(c.cannon)) * 15 + f * 14
        emit(.launch(c.id))
    }
}
