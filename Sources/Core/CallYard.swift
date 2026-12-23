import Foundation
import simd

// The trick-shot yards for Call Your Shot (docs/14): four corners of town dressed with things to bank off, pass through and hit.
// Where everything stands is in CallYards.swift. How foam flies through it is here.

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

/// Things that move do it on the match clock, so a shot traced now meets them where they will be.
enum YardMotion: Equatable {
    case still
    case glide(V3, Float)                           // this far either way, at this rate
    case swing(Float, Float, Float, V3)             // rope length, widest angle, rate, direction
    case orbit(Float, Float)                        // radius, rate
    func offset(_ t: Float) -> V3 {
        switch self {
        case .still: return .zero
        case .glide(let far, let rate): return far * sin(t * rate)
        case .swing(let rope, let wide, let rate, let side): let a = wide * sin(t * rate); return side * (rope * sin(a)) + V3(0, rope * (1 - cos(a)), 0)
        case .orbit(let r, let rate): return V3(cos(t * rate) * r, 0, sin(t * rate) * r)
        }
    }
}

struct YardTarget {
    enum Kind: CaseIterable { case bell, cans, duck, horn, pinwheel, weathercock, gopher, frog, gong, golfBall, fish, crab, wheel, lamp, gull, clock, iceCream, pinata, train, hat }
    var kind: Kind, name: String, verb: String
    var pos: V3, radius: Float
    var motion = YardMotion.still
    func at(_ t: Float) -> V3 { pos + motion.offset(t) }
}

/// Something foam passes on its way: under, through, or in one end and out of the other.
struct YardGate {
    enum Shape { case space(V3, V3), hoop(Float, axis: Int), balloon(Float), pipe(Float, out: V3, heading: V3) }
    enum Look { case none, lifeRing, loop, tyre, doughnut }
    var name: String, pos: V3, shape: Shape
    var look = Look.none, motion = YardMotion.still
    func at(_ t: Float) -> V3 { pos + motion.offset(t) }

    /// Where along a → b it happens, if it does.
    func crossed(_ a: V3, _ b: V3, _ time: Float) -> Float? {
        let d = b - a, c = at(time)
        func disc(_ axis: Int, _ r: Float) -> Float? {
            guard abs(d[axis]) > 1e-6, (a[axis] - c[axis]) * (b[axis] - c[axis]) <= 0 else { return nil }
            let t = (c[axis] - a[axis]) / d[axis]
            return simd_length(a + d * t - c) < r ? t : nil
        }
        switch shape {
        case .hoop(let r, let axis): return disc(axis, r)
        case .pipe(let r, _, _): return d.z < 0 ? disc(2, r) : nil          // every mouth faces +z
        case .balloon(let r): let s = segmentDistance(a, b, c, c); return s.dist < r ? s.t : nil
        case .space(let lo, let hi):
            var t0: Float = 0, t1: Float = 1
            for i in 0..<3 {
                if abs(d[i]) < 1e-7 { if a[i] < lo[i] || a[i] > hi[i] { return nil }; continue }
                let u = (lo[i] - a[i]) / d[i], v = (hi[i] - a[i]) / d[i]
                t0 = max(t0, min(u, v)); t1 = min(t1, max(u, v))
                if t0 > t1 { return nil }
            }
            return t0
        }
    }
}

struct YardSurface { var name: String, lo: V3, hi: V3; var springy = false, dull = false }     // springy: anything bounces, and loses nothing. dull: the ground

final class CallYard {
    static let minDistance: Float = 8

    let place: CallPlace
    let prims: [Prim], colliders: [Collider]
    let surfaces: [YardSurface], gates: [YardGate], targets: [YardTarget]
    /// Where you may stand when you set a shot up, where you start, and what you are looking at.
    let lo: V3, hi: V3, start: V3, centre: V3
    let bench: V3, benchStep: V3            // where everybody else waits
    /// Sideways push on all foam, for a breezy turn.
    var wind = V3.zero
    /// Which way you face, and which way that turns props built to be seen from the beach.
    let yaw: Float
    var turn: Float { yaw + .pi }

    init(_ p: CallPlace, _ d: Dressing) {
        place = p; prims = d.map.prims; colliders = d.map.world.colliders
        surfaces = d.surfaces; gates = d.gates; targets = d.targets
        lo = d.lo; hi = d.hi; start = d.start; centre = d.centre; bench = d.bench; benchStep = d.benchStep; yaw = d.yaw
    }

    func surface(at p: V3) -> Int? {
        let e: Float = 0.12
        guard let i = surfaces.firstIndex(where: { all(p, $0.lo - V3(repeating: e), $0.hi + V3(repeating: e)) }) else { return nil }
        // Three giant golf balls are all "the giant golf ball"
        return surfaces.firstIndex { $0.name == surfaces[i].name }
    }
    private func all(_ p: V3, _ a: V3, _ b: V3) -> Bool { p.x >= a.x && p.y >= a.y && p.z >= a.z && p.x <= b.x && p.y <= b.y && p.z <= b.z }

    /// Nothing on this route moves, so it works at any moment.
    func steady(_ r: ShotRoute) -> Bool {
        r.target >= 0 && targets[r.target].motion == .still && r.steps.allSatisfy { if case .through(let i) = $0 { return gates[i].motion == .still }; return true }
    }
    func isDull(_ r: ShotRoute) -> Bool { r.steps.contains { if case .bank(let i) = $0 { return surfaces[i].dull }; return false } }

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

    enum Contact { case none, bounce(V3), stop(RayHit), target(Int, V3), piped(V3), faded }

    /// One tick of a called shot. The aim line, the bots and the real shot all go through here, so the line never lies.
    func advance(_ p: inout Projectile, _ world: CollisionWorld, time: Float, _ steps: inout [ShotStep]) -> Contact {
        p.prev = p.pos; p.age += Match.dt
        if p.age > p.life { p.spent = true; return .faded }
        p.vel += wind * Match.dt
        Ballistics.step(pos: &p.pos, vel: &p.vel, family: p.family, curve: p.curve, dt: Match.dt)
        let r = p.family.ammo.radius, wall = world.raycast(p.prev, p.pos, radius: min(r, 0.05))
        var end = wall?.t ?? 1, hit: Int?
        for (i, t) in targets.enumerated() {
            let c = t.at(time), s = segmentDistance(p.prev, p.pos, c, c)
            if s.dist < t.radius + r && s.t <= end { end = s.t; hit = i }
        }
        let at = p.prev + (p.pos - p.prev) * end
        for (i, g) in gates.enumerated() {
            guard let u = g.crossed(p.prev, at, time) else { continue }
            if !steps.contains(.through(i)) { steps.append(.through(i)) }
            if case .pipe(_, let out, let heading) = g.shape {
                let mouth = p.prev + (at - p.prev) * u
                p.vel = heading * simd_length(p.vel); p.curve = 0; p.pos = out; p.prev = out
                return .piped(mouth)
            }
        }
        if let i = hit { p.pos = at; p.spent = true; return .target(i, at) }
        guard let w = wall else { return .none }
        let s = surface(at: w.point)
        func touched() -> Contact { if let s, steps.last != .bank(s) { steps.append(.bank(s)) }; return .bounce(p.pos) }
        if let s, surfaces[s].springy {
            p.vel -= 2 * simd_dot(p.vel, w.normal) * w.normal; p.curve = 0
            p.pos = w.point + w.normal * 0.03
            return touched()
        }
        if Ballistics.bounce(&p, w) { return touched() }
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
            if points { if case .piped(let mouth) = c { out.points.append(mouth); out.bounces.append(out.points.count - 1) }; out.points.append(p.pos) }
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
