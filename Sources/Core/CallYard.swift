import Foundation
import simd

// The trick-shot yard for Call Your Shot (docs/14): the beach beside the pier, dressed with things to bank off and things to hit.

/// One thing a shot does on its way to the target.
enum ShotStep: Hashable { case bank(Int), through(Int) }

/// What a call says, and what a flight did.
struct ShotRoute: Hashable {
    var steps: [ShotStep] = []
    var target = -1
    var bend = false

    /// Everything called must happen, in order. Anything extra on the way is luck, and luck counts.
    func satisfies(_ call: ShotRoute) -> Bool { target == call.target && (bend || !call.bend) && matched(call) == call.steps.count }
    /// How many of the called steps have happened so far, in order.
    func matched(_ call: ShotRoute) -> Int {
        var k = 0
        for s in steps where k < call.steps.count && s == call.steps[k] { k += 1 }
        return k
    }
}

struct YardTarget {
    enum Kind { case bell, cans, duck, horn, pinwheel }
    var kind: Kind, name: String, verb: String
    var pos: V3, radius: Float
    var drift: Float = 0            // the duck paddles this far either way
    func at(_ t: Float) -> V3 { drift == 0 ? pos : pos + V3(drift * sin(t * 0.55), 0.05 * sin(t * 1.9), 0) }
}

struct YardGate {
    var name: String, lo: V3, hi: V3
    var ring: Float = 0             // > 0: a hoop facing the beach
    func crossed(_ a: V3, _ b: V3) -> Bool {
        let d = b - a
        if ring > 0 {
            let c = (lo + hi) / 2
            guard abs(d.z) > 1e-6, (a.z - c.z) * (b.z - c.z) <= 0 else { return false }
            let p = a + d * ((c.z - a.z) / d.z)
            return simd_length(V2(p.x - c.x, p.y - c.y)) < ring
        }
        var t0: Float = 0, t1: Float = 1
        for i in 0..<3 {
            if abs(d[i]) < 1e-7 { if a[i] < lo[i] || a[i] > hi[i] { return false }; continue }
            let u = (lo[i] - a[i]) / d[i], v = (hi[i] - a[i]) / d[i]
            t0 = max(t0, min(u, v)); t1 = min(t1, max(u, v))
            if t0 > t1 { return false }
        }
        return true
    }
}

final class CallYard {
    static let sea: Float = -0.95, sand = 7       // sand: index in surfaces
    /// Where you may stand when you set a shot up.
    static let lo = V3(12.5, -1, 114.7), hi = V3(38, 3, 121.5)
    static let centre = V3(25, 0.6, 133)
    static let minDistance: Float = 8

    let prims: [Prim], colliders: [Collider]
    private let surfaces: [(name: String, lo: V3, hi: V3)]
    let gates: [YardGate], targets: [YardTarget]

    init(terrain: HeightField) {
        // Built with the same tools as the town, then kept beside it, so the other modes never meet it
        let m = WorldMap(name: "Yard", extent: 160, terrain: terrain), b = MapBuilder(m, seed: 4)
        let wood = RGB(0xB98B5A), white = RGB(0xF7F3EA), red = RGB(0xE4572E), navy = RGB(0x24476B), teal = RGB(0x1FA7A8), sun = RGB(0xFFC531)
        let s = Self.sea
        // The sea is something to skip off. It has no depth, so it is only drawn by the town
        b.solid(V3(7, s - 0.4, 130.6), V3(60, s, 157), .water)
        // Jetty
        b.block(20.5, 1.15, 131.75, 3, 0.2, 10.5, wood, .planks, bevel: 0.01)
        for x in [19.15, 21.85] as [Float] { for z in [127, 130.4, 133.6, 136.7] as [Float] { b.post(x, -3, z, r: 0.13, h: 4.15, RGB(0x7D5C3C), .matte, .planks) } }
        // The Marigold, moored side-on to the jetty
        b.block(31, s - 0.5, 133.5, 3.2, 2.1, 8, navy, .planks, .gloss, bevel: 0.25)
        b.block(31, s + 1.4, 133.5, 3.3, 0.2, 8.1, white, .plain, .gloss, solid: false, bevel: 0.08)
        b.block(31, 0.65, 135.4, 2.1, 1.75, 2.4, white, .planks, .gloss, surface: .plastic)
        b.block(31, 2.4, 135.4, 2.5, 0.14, 2.8, red, .plain, .gloss, surface: .plastic)
        b.block(31, 1.35, 134.18, 1.5, 0.65, 0.05, RGB(0x1D2733), .plain, .gloss, solid: false)
        b.post(31, 0.65, 131.4, r: 0.07, h: 4.2, RGB(0x8A623F), solid: false)
        // Scoreboard: a backboard for shots that come back
        for x in [14.6, 28.4] as [Float] { b.post(x, -4, 141.4, r: 0.18, h: 9.6, white, .gloss) }
        b.block(21.5, 0.2, 141.1, 13.6, 4.8, 0.3, teal, .plain, .gloss, surface: .plastic, bevel: 0.1)
        b.block(21.5, 0.35, 140.93, 13.1, 0.22, 0.06, sun, .plain, .gloss, solid: false); b.block(21.5, 4.65, 140.93, 13.1, 0.22, 0.06, sun, .plain, .gloss, solid: false)
        // Snack shack on the left
        b.block(41, -0.6, 126, 4, 3.7, 7, RGB(0xF4978E), .siding)
        b.block(41, 3.1, 126, 4.8, 0.2, 7.8, white, .shingle)
        b.block(38.96, 1.0, 126, 0.08, 1.1, 0.08, white, solid: false)
        // Windbreak: the pinwheel hides behind it
        b.block(35.4, -0.6, 124.6, 3.2, 2.7, 0.14, sun, .stripes, surface: .fabric, bevel: 0.02)
        for x in [33.8, 37] as [Float] { b.post(x, -0.8, 124.6, r: 0.06, h: 3.1, wood) }
        // Life ring on its frame
        for x in [25.15, 27.25] as [Float] { b.post(x, -1.5, 127.6, r: 0.07, h: 4.7, white, .gloss) }
        b.block(26.2, 3.15, 127.6, 2.4, 0.12, 0.12, white, .plain, .gloss)
        // Stands for the targets
        b.post(15.6, -3, 134.2, r: 0.1, h: 5.5, wood, solid: false); b.block(15.6, 2.42, 134.2, 0.12, 0.1, 0.5, wood, solid: false)
        b.post(35.4, -1, 126.7, r: 0.04, h: 2.1, white, solid: false)
        prims = m.prims; colliders = m.world.colliders

        surfaces = [
            ("the boat", V3(29.3, -2, 129.4), V3(32.7, 5, 137.6)), ("the jetty", V3(18.9, -3, 126.4), V3(22.1, 1.45, 137.1)),
            ("the scoreboard", V3(14, -1, 140.6), V3(29, 6, 141.6)), ("the shack", V3(38.9, -1, 122.4), V3(43.5, 3.5, 130)),
            ("the pier", V3(6, -1, 113), V3(6.7, 1.6, 158)), ("the windbreak", V3(33.6, -1, 124.4), V3(37.2, 2.4, 124.8)),
            ("the sea", V3(6.8, s - 0.2, 130), V3(61, s + 0.12, 158)), ("the sand", V3(6.8, -1.2, 114), V3(61, 0.15, 131)),
        ]
        gates = [
            YardGate(name: "under the jetty", lo: V3(19.1, s, 126.6), hi: V3(21.9, 1.12, 136.9)),
            YardGate(name: "through the life ring", lo: V3(25.3, 1, 127.6), hi: V3(27.1, 2.8, 127.6), ring: 0.72),
        ]
        targets = [
            YardTarget(kind: .bell, name: "Bell", verb: "ring the bell", pos: V3(15.6, 1.85, 134.2), radius: 0.5),
            YardTarget(kind: .cans, name: "Cans", verb: "knock over the cans", pos: V3(20.5, 1.78, 135.6), radius: 0.5),
            YardTarget(kind: .duck, name: "Duck", verb: "bop the duck", pos: V3(25.9, -0.42, 135.2), radius: 0.62, drift: 1.5),
            YardTarget(kind: .horn, name: "Horn", verb: "honk the boat horn", pos: V3(31, 2.95, 134.9), radius: 0.46),
            YardTarget(kind: .pinwheel, name: "Pinwheel", verb: "spin the pinwheel", pos: V3(35.4, 1.2, 126.6), radius: 0.62),
        ]
    }

    func surface(at p: V3) -> Int? {
        let e: Float = 0.12
        return surfaces.firstIndex { all(p, $0.lo - V3(repeating: e), $0.hi + V3(repeating: e)) }
    }
    private func all(_ p: V3, _ a: V3, _ b: V3) -> Bool { p.x >= a.x && p.y >= a.y && p.z >= a.z && p.x <= b.x && p.y <= b.y && p.z <= b.z }

    func words(_ s: ShotStep) -> String { switch s { case .bank(let i): return "off \(surfaces[i].name)"; case .through(let i): return gates[i].name } }
    /// "Off the boat, under the jetty, ring the bell"
    func sentence(_ r: ShotRoute) -> String {
        var a = r.steps.map(words)
        if r.bend { a.insert("bend it", at: 0) }
        if r.target >= 0 { a.append(targets[r.target].verb) }
        let s = a.joined(separator: ", ")
        return s.prefix(1).uppercased() + s.dropFirst()
    }

    // MARK: Flight

    enum Contact { case none, bounce(V3), stop(RayHit), target(Int, V3), faded }

    /// One tick of a called shot. The aim line, the bots and the real shot all go through here, so the line never lies.
    func advance(_ p: inout Projectile, _ world: CollisionWorld, time: Float, _ steps: inout [ShotStep]) -> Contact {
        p.prev = p.pos; p.age += Match.dt
        if p.age > p.life { p.spent = true; return .faded }
        Ballistics.step(pos: &p.pos, vel: &p.vel, family: p.family, curve: p.curve, dt: Match.dt)
        let r = p.family.ammo.radius, wall = world.raycast(p.prev, p.pos, radius: min(r, 0.05))
        var end = wall?.t ?? 1, hit: Int?
        for (i, t) in targets.enumerated() {
            let c = t.at(time), s = segmentDistance(p.prev, p.pos, c, c)
            if s.dist < t.radius + r && s.t <= end { end = s.t; hit = i }
        }
        let at = p.prev + (p.pos - p.prev) * end
        for (i, g) in gates.enumerated() where !steps.contains(.through(i)) && g.crossed(p.prev, at) { steps.append(.through(i)) }
        if let i = hit { p.pos = at; p.spent = true; return .target(i, at) }
        guard let w = wall else { return .none }
        if Ballistics.bounce(&p, w) {
            if let s = surface(at: w.point), steps.last != .bank(s) { steps.append(.bank(s)) }
            return .bounce(p.pos)
        }
        p.pos = w.point; p.spent = true
        return .stop(w)
    }

    struct Trace {
        var points: [V3] = [], bounces: [Int] = []      // indices into points
        var route = ShotRoute()
        var travelled: Float = 0
    }
    func trace(_ start: Projectile, _ world: CollisionWorld, time: Float, points: Bool = true) -> Trace {
        var p = start, t = time, out = Trace()
        out.route.bend = Self.isBend(p)
        if points { out.points.append(p.pos) }
        while !p.spent {
            let a = p.pos, c = advance(&p, world, time: t, &out.route.steps)
            t += Match.dt; out.travelled += simd_length(p.pos - a)
            if points { out.points.append(p.pos) }
            switch c {
            case .bounce: out.bounces.append(out.points.count - 1)
            case .target(let i, _): out.route.target = i
            default: break
            }
        }
        return out
    }
    static func isBend(_ p: Projectile) -> Bool { p.family == .disc && abs(p.curve) > 0.3 }
}
