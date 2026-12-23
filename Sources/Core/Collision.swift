import Foundation
import simd

enum Surface: UInt8 { case grass, sand, wood, stone, metal, glass, plastic, water, fabric }

struct Collider {
    enum Kind: UInt8 { case box, cylinder, ramp }
    var kind: Kind = .box
    var lo: V3
    var hi: V3
    var axis: UInt8 = 0       // ramps rise towards 0:+x 1:-x 2:+z 3:-z
    var surface: Surface = .wood
    var bouncy = false        // trampolines

    /// Height of the walkable top at a point (clamped to the footprint).
    @inline(__always) func top(_ x: Float, _ z: Float) -> Float {
        guard kind == .ramp else { return hi.y }
        let t: Float
        switch axis {
        case 0: t = (x - lo.x) / (hi.x - lo.x)
        case 1: t = (hi.x - x) / (hi.x - lo.x)
        case 2: t = (z - lo.z) / (hi.z - lo.z)
        default: t = (hi.z - z) / (hi.z - lo.z)
        }
        return lo.y + (hi.y - lo.y) * clampf(t, 0, 1)
    }
    var rampNormal: V3 {
        let h = hi.y - lo.y
        switch axis {
        case 0: return simd_normalize(V3(-h, hi.x - lo.x, 0))
        case 1: return simd_normalize(V3(h, hi.x - lo.x, 0))
        case 2: return simd_normalize(V3(0, hi.z - lo.z, -h))
        default: return simd_normalize(V3(0, hi.z - lo.z, h))
        }
    }
    @inline(__always) func contains(_ x: Float, _ z: Float, pad: Float) -> Bool {
        if x < lo.x - pad || x > hi.x + pad || z < lo.z - pad || z > hi.z + pad { return false }
        if kind == .cylinder {
            let cx = (lo.x + hi.x) / 2, cz = (lo.z + hi.z) / 2, r = (hi.x - lo.x) / 2 + pad
            return (x - cx) * (x - cx) + (z - cz) * (z - cz) <= r * r
        }
        return true
    }
}

/// Bilinear terrain. The renderer builds its mesh from the same samples.
struct HeightField {
    var origin: Float, step: Float, n: Int
    var h: [Float]
    init(extent: Float, step: Float, _ f: (Float, Float) -> Float) {
        origin = -extent; self.step = step
        n = Int(extent * 2 / step) + 1
        h = []
        h.reserveCapacity(n * n)
        for j in 0..<n { for i in 0..<n { h.append(f(origin + Float(i) * step, origin + Float(j) * step)) } }
    }
    func height(_ x: Float, _ z: Float) -> Float {
        let fx = clampf((x - origin) / step, 0, Float(n) - 1.001), fz = clampf((z - origin) / step, 0, Float(n) - 1.001)
        let i = Int(fx), j = Int(fz), u = fx - Float(i), v = fz - Float(j)
        let a = h[j * n + i], b = h[j * n + i + 1], c = h[(j + 1) * n + i], d = h[(j + 1) * n + i + 1]
        return (a * (1 - u) + b * u) * (1 - v) + (c * (1 - u) + d * u) * v
    }
    func normal(_ x: Float, _ z: Float) -> V3 {
        let e: Float = 0.7
        return simd_normalize(V3(height(x - e, z) - height(x + e, z), 2 * e, height(x, z - e) - height(x, z + e)))
    }
}

struct RayHit { var t: Float; var point: V3; var normal: V3; var surface: Surface }

final class CollisionWorld {
    private(set) var colliders: [Collider] = []
    var terrain: HeightField
    let extent: Float
    private let cell: Float = 8
    private let dim: Int
    private var grid: [[Int32]]
    /// Pop-up forts: few enough to test directly.
    var dynamic: [Collider] = []

    init(terrain: HeightField, extent: Float) {
        self.terrain = terrain; self.extent = extent
        dim = Int(ceil(extent * 2 / 8)) + 1
        grid = Array(repeating: [], count: dim * dim)
    }
    private func ci(_ v: Float) -> Int { max(0, min(dim - 1, Int((v + extent) / cell))) }
    func add(_ c: Collider) {
        let id = Int32(colliders.count)
        colliders.append(c)
        for j in ci(c.lo.z)...ci(c.hi.z) { for i in ci(c.lo.x)...ci(c.hi.x) { grid[j * dim + i].append(id) } }
    }
    /// Visits each collider whose cell overlaps the rectangle. May repeat a collider; callers are idempotent.
    @inline(__always)
    func query(_ x0: Float, _ z0: Float, _ x1: Float, _ z1: Float, _ body: (Collider) -> Void) {
        for j in ci(z0)...ci(z1) { for i in ci(x0)...ci(x1) {
            for id in grid[j * dim + i] { body(colliders[Int(id)]) }
        } }
        for d in dynamic { body(d) }
    }

    /// Highest walkable surface under a point that is not above maxY.
    func ground(_ x: Float, _ z: Float, maxY: Float, pad: Float = 0.2) -> (y: Float, surface: Surface, bouncy: Bool) {
        var y = terrain.height(x, z), s: Surface = z > 128 ? .sand : .grass, b = false
        query(x - pad, z - pad, x + pad, z + pad) { c in
            guard c.contains(x, z, pad: pad) else { return }
            let t = c.top(x, z)
            if t <= maxY && t > y { y = t; s = c.surface; b = c.bouncy }
        }
        return (y, s, b)
    }

    /// Pushes a standing cylinder out of walls. `step` is how high it may step up.
    func resolve(_ p: inout V3, radius: Float, height: Float, step: Float) -> Bool {
        var touched = false
        for _ in 0..<2 {
            let feet = p.y + step, head = p.y + height - 0.12
            var q = p
            query(p.x - radius, p.z - radius, p.x + radius, p.z + radius) { c in
                guard c.lo.y < head, c.hi.y > feet else { return }
                let nx = clampf(q.x, c.lo.x, c.hi.x), nz = clampf(q.z, c.lo.z, c.hi.z)
                if c.kind == .ramp && c.top(nx, nz) <= feet { return }
                if c.kind == .cylinder {
                    let cx = (c.lo.x + c.hi.x) / 2, cz = (c.lo.z + c.hi.z) / 2, r = (c.hi.x - c.lo.x) / 2 + radius
                    let dx = q.x - cx, dz = q.z - cz, d2 = dx * dx + dz * dz
                    if d2 < r * r {
                        let d = max(sqrt(d2), 1e-4)
                        q.x = cx + dx / d * r; q.z = cz + dz / d * r; touched = true
                    }
                    return
                }
                let dx = q.x - nx, dz = q.z - nz, d2 = dx * dx + dz * dz
                if d2 >= radius * radius { return }
                touched = true
                if d2 > 1e-8 {
                    let d = sqrt(d2)
                    q.x = nx + dx / d * radius; q.z = nz + dz / d * radius
                } else {
                    let l = q.x - c.lo.x, r = c.hi.x - q.x, n = q.z - c.lo.z, f = c.hi.z - q.z, m = min(l, r, n, f)
                    if m == l { q.x = c.lo.x - radius } else if m == r { q.x = c.hi.x + radius }
                    else if m == n { q.z = c.lo.z - radius } else { q.z = c.hi.z + radius }
                }
            }
            p = q
        }
        return touched
    }

    /// Lowest ceiling between y0 and y1 above a point.
    func ceiling(_ x: Float, _ z: Float, from y0: Float, to y1: Float, pad: Float = 0.2) -> Float? {
        var best: Float?
        query(x - pad, z - pad, x + pad, z + pad) { c in
            guard c.contains(x, z, pad: pad), c.lo.y >= y0 - 0.15, c.lo.y < y1 else { return }
            if best == nil || c.lo.y < best! { best = c.lo.y }
        }
        return best
    }

    func raycast(_ a: V3, _ b: V3, radius: Float = 0) -> RayHit? {
        let full = b - a, len = simd_length(full)
        guard len > 1e-5 else { return nil }
        let chunks = max(1, Int(ceil(len / 7)))
        for k in 0..<chunks {
            let t0 = Float(k) / Float(chunks), t1 = Float(k + 1) / Float(chunks)
            if let h = castChunk(a + full * t0, a + full * t1, radius) {
                return RayHit(t: t0 + h.t * (t1 - t0), point: h.point, normal: h.normal, surface: h.surface)
            }
        }
        return nil
    }

    private func castChunk(_ a: V3, _ b: V3, _ r: Float) -> RayHit? {
        let d = b - a
        var best: Float = 2, bn = V3(0, 1, 0), bs = Surface.grass
        query(min(a.x, b.x) - r, min(a.z, b.z) - r, max(a.x, b.x) + r, max(a.z, b.z) + r) { c in
            let lo = c.lo - V3(repeating: r), hi = c.hi + V3(repeating: r)
            var tmin: Float = 0, tmax: Float = 1, ax = -1
            for i in 0..<3 {
                if abs(d[i]) < 1e-7 {
                    if a[i] < lo[i] || a[i] > hi[i] { return }
                } else {
                    let inv = 1 / d[i]
                    var t0 = (lo[i] - a[i]) * inv, t1 = (hi[i] - a[i]) * inv
                    if t0 > t1 { swap(&t0, &t1) }
                    if t0 > tmin { tmin = t0; ax = i }
                    tmax = min(tmax, t1)
                    if tmin > tmax { return }
                }
            }
            guard tmin < best else { return }
            switch c.kind {
            case .box:
                guard ax >= 0 else { return }     // started inside: let it leave
                best = tmin; bs = c.surface
                bn = V3(0, 0, 0); bn[ax] = d[ax] > 0 ? -1 : 1
            case .cylinder:
                let cx = (c.lo.x + c.hi.x) / 2, cz = (c.lo.z + c.hi.z) / 2, rr = (c.hi.x - c.lo.x) / 2 + r
                let ox = a.x - cx, oz = a.z - cz
                let A = d.x * d.x + d.z * d.z, B = 2 * (ox * d.x + oz * d.z), C = ox * ox + oz * oz - rr * rr
                if C <= 0 {
                    if ax == 1 { best = tmin; bn = V3(0, d.y > 0 ? -1 : 1, 0); bs = c.surface }
                    return
                }
                guard A > 1e-9 else { return }
                let disc = B * B - 4 * A * C
                guard disc >= 0 else { return }
                let t = (-B - sqrt(disc)) / (2 * A)
                guard t >= 0, t <= 1 else { return }
                let y = a.y + d.y * t
                if y >= lo.y && y <= hi.y {
                    if t < best { best = t; bs = c.surface; bn = simd_normalize(V3(ox + d.x * t, 0, oz + d.z * t)) }
                } else if ax == 1 {
                    let px = ox + d.x * tmin, pz = oz + d.z * tmin
                    if px * px + pz * pz <= rr * rr { best = tmin; bn = V3(0, d.y > 0 ? -1 : 1, 0); bs = c.surface }
                }
            case .ramp:
                // March across the footprint; slopes are planar so a handful of samples plus refinement is exact enough.
                let p0 = a + d * tmin
                if p0.y - r <= c.top(p0.x, p0.z) {
                    if ax >= 0 { best = tmin; bs = c.surface; bn = V3(0, 0, 0); bn[ax] = d[ax] > 0 ? -1 : 1 }
                    return
                }
                let p1 = a + d * tmax
                let g0 = p0.y - r - c.top(p0.x, p0.z), g1 = p1.y - r - c.top(p1.x, p1.z)
                if g1 < 0 {
                    let t = tmin + (tmax - tmin) * g0 / (g0 - g1)
                    if t < best { best = t; bn = c.rampNormal; bs = c.surface }
                }
            }
        }
        // Terrain
        let n = max(1, Int(simd_length(d) / 1.5))
        var prevT: Float = 0, prevG = a.y - r - terrain.height(a.x, a.z)
        if prevG > -0.3 {
            for i in 1...n {
                let t = Float(i) / Float(n), p = a + d * t, g = p.y - r - terrain.height(p.x, p.z)
                if g < 0 {
                    let tt = prevG <= 0 ? prevT : prevT + (t - prevT) * prevG / (prevG - g)
                    if tt < best {
                        let q = a + d * tt
                        best = tt; bn = terrain.normal(q.x, q.z); bs = q.z > 128 ? .sand : .grass
                    }
                    break
                }
                prevT = t; prevG = g
            }
        }
        return best <= 1 ? RayHit(t: best, point: a + d * best, normal: bn, surface: bs) : nil
    }

    func clear(_ a: V3, _ b: V3) -> Bool { raycast(a, b) == nil }
}

// MARK: - Ballistics

struct Projectile {
    var id: Int
    var owner: Int, team: Int
    var family: Family
    var spec: Int                 // blaster index, or -1 for gadgets and turrets
    var pos: V3, prev: V3, vel: V3
    var damage: Float
    var bounces: Int
    var curve: Float = 0
    var age: Float = 0
    var life: Float
    var origin: V3
    var splits = false
    var gadget: GadgetKind?
    var spent = false             // hit something: visual only, turns into ammo
    var hitGrace: Float = 0
}

/// One ballistics step, shared by matches, the range, bots, the aim preview and the tests.
enum Ballistics {
    static func step(pos: inout V3, vel: inout V3, family: Family, curve: Float, dt: Float) {
        let a = family.ammo
        vel.y -= a.gravity * dt
        let s = simd_length(vel)
        vel *= max(0, 1 - a.drag * s * dt)
        if curve != 0 {
            // Rotate the horizontal heading: discs bend at a constant rate and never gain speed.
            let w = curve * dt, c = cos(w), sn = sin(w)
            vel = V3(vel.x * c - vel.z * sn, vel.y, vel.x * sn + vel.z * c)
        }
        pos += vel * dt
    }
    static func reflect(_ v: V3, _ n: V3, family: Family) -> V3 {
        let r = v - 2 * simd_dot(v, n) * n
        return r * (family == .ball ? 0.8 : 0.85)
    }
    /// Foam meets a wall: true if it bounced on, false if it is finished.
    static func bounce(_ p: inout Projectile, _ w: RayHit) -> Bool {
        let along = -simd_dot(simd_normalize(p.vel), w.normal), discSkip = p.family == .disc && along < 0.45
        guard p.bounces > 0 && p.gadget != .sock && (p.family == .ball || p.gadget == .burst || discSkip) else { return false }
        p.bounces -= 1
        p.vel = reflect(p.vel, w.normal, family: p.family)
        p.pos = w.point + w.normal * 0.03
        if p.family == .disc && w.normal.y > 0.7 { p.vel.y = max(p.vel.y, 0.6) }
        p.curve = 0
        return true
    }
    /// Time to cover a distance and the drop over it, by integration. Used for lead and hold-over.
    static func solve(family: Family, speed: Float, distance: Float) -> (time: Float, drop: Float) {
        var p = V3.zero, v = V3(0, 0, -speed), t: Float = 0
        let dt: Float = 1 / 60
        while -p.z < distance && t < 4 { step(pos: &p, vel: &v, family: family, curve: 0, dt: dt); t += dt }
        return (t, -p.y)
    }
}
