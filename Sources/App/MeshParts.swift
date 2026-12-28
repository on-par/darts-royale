import simd

/// Shapes the blasters and the objects of a match are sculpted from, on top of the primitives in Mesh.swift.
extension Mesh {
    /// One cross-section of a hull: a rounded rectangle `w` by `h` centred on (x, y) at z, with corners of radius `r`.
    struct Rib {
        var z: Float, y: Float, w: Float, h: Float, r: Float, x: Float = 0
        init(_ z: Float, _ y: Float, _ w: Float, _ h: Float, _ r: Float, x: Float = 0) { self.z = z; self.y = y; self.w = w; self.h = h; self.r = r; self.x = x }
    }

    /// A skin stretched over cross-sections along z. Round the corner, flat between ribs unless `smooth`.
    func hull(_ ribs: [Rib], _ rgb: RGB, seg: Int = 4, smooth: Bool = false, caps: Bool = true) {
        guard ribs.count > 1 else { return }
        let col = rgb.linear, dir: Float = ribs[ribs.count - 1].z >= ribs[0].z ? 1 : -1
        func outline(_ s: Rib) -> [(p: V2, n: V2)] {
            let r = max(0.0004, min(s.r, min(s.w, s.h) * 0.49)), hw = s.w / 2 - r, hh = s.h / 2 - r
            var out: [(p: V2, n: V2)] = []
            for (k, c) in [V2(hw, hh), V2(-hw, hh), V2(-hw, -hh), V2(hw, -hh)].enumerated() {
                for i in 0...seg { let a = (Float(k) + Float(i) / Float(seg)) * .pi / 2, n = V2(cos(a), sin(a)); out.append((V2(s.x, s.y) + c + n * r, n)) }
            }
            return out
        }
        let rings = ribs.map(outline), n = rings[0].count
        /// The normal of the skin between rib i and the next, at point j of rib `at`.
        func slope(_ i: Int, _ j: Int, _ at: Int) -> V3 {
            let dz = ribs[i + 1].z - ribs[i].z, d = rings[i + 1][j].p - rings[i][j].p, m = rings[at][j].n
            return safeNormalize(V3(m.x, m.y, -simd_dot(d, m) / (abs(dz) < 1e-6 ? dir * 1e-6 : dz)), V3(0, 1, 0))
        }
        for i in 0..<(ribs.count - 1) {
            var a: [UInt32] = [], b: [UInt32] = []
            for j in 0..<n {
                var na = slope(i, j, i), nb = slope(i, j, i + 1)
                if smooth && i > 0 { na = safeNormalize(na + slope(i - 1, j, i), na) }
                if smooth && i + 2 < ribs.count { nb = safeNormalize(nb + slope(i + 1, j, i + 1), nb) }
                a.append(v(V3(rings[i][j].p.x, rings[i][j].p.y, ribs[i].z), na, col)); b.append(v(V3(rings[i + 1][j].p.x, rings[i + 1][j].p.y, ribs[i + 1].z), nb, col))
            }
            for j in 0..<n { let k = (j + 1) % n; quad(a[j], a[k], b[k], b[j]) }
        }
        guard caps else { return }
        for (i, s) in [(0, -dir), (ribs.count - 1, dir)] as [(Int, Float)] {
            let nz = V3(0, 0, s), c = v(V3(ribs[i].x, ribs[i].y, ribs[i].z), nz, col), e = rings[i].map { v(V3($0.p.x, $0.p.y, ribs[i].z), nz, col) }
            for j in 0..<n { tri(c, e[j], e[(j + 1) % n]) }
        }
    }

    /// A box along z whose long edges are rounded and whose ends are chamfered.
    func pill(_ c: V3, _ s: V3, _ rgb: RGB, r: Float, end: Float = 0.005, seg: Int = 4) {
        let z0 = c.z - s.z / 2, z1 = c.z + s.z / 2, e = min(end, s.z * 0.3, min(s.x, s.y) * 0.3)
        hull([Rib(z0, c.y, s.x - 2 * e, s.y - 2 * e, max(0.0005, r - e), x: c.x), Rib(z0 + e, c.y, s.x, s.y, r, x: c.x), Rib(z1 - e, c.y, s.x, s.y, r, x: c.x), Rib(z1, c.y, s.x - 2 * e, s.y - 2 * e, max(0.0005, r - e), x: c.x)], rgb, seg: seg)
    }

    /// A ring, or part of one from angle `a0` to `a1`, around `axis` (0 x, 1 y, 2 z). `squash` flattens it along its second direction.
    func torus(_ c: V3, R: Float, r: Float, axis: Int = 0, from a0: Float = 0, to a1: Float = 2 * .pi, _ rgb: RGB, seg: Int = 20, pipe: Int = 8, squash: Float = 1) {
        let col = rgb.linear
        let ax: V3 = axis == 0 ? V3(1, 0, 0) : axis == 1 ? V3(0, 1, 0) : V3(0, 0, 1), e1: V3 = axis == 0 ? V3(0, 0, 1) : axis == 1 ? V3(1, 0, 0) : V3(1, 0, 0), e2: V3 = axis == 0 ? V3(0, 1, 0) : axis == 1 ? V3(0, 0, 1) : V3(0, 1, 0)
        var rows: [[UInt32]] = []
        for i in 0...seg {
            let t = a0 + (a1 - a0) * Float(i) / Float(seg), out = e1 * cos(t) + e2 * sin(t), mid = c + e1 * (cos(t) * R) + e2 * (sin(t) * R * squash)
            rows.append((0...pipe).map { k in let p = Float(k) / Float(pipe) * 2 * .pi, n = out * cos(p) + ax * sin(p); return v(mid + n * r, n, col) })
        }
        for i in 0..<seg { for k in 0..<pipe { quad(rows[i][k], rows[i][k + 1], rows[i + 1][k + 1], rows[i + 1][k]) } }
    }

    /// A coil spring from a to b.
    func spring(_ a: V3, _ b: V3, R: Float, r: Float, turns: Float, _ rgb: RGB, seg: Int = 9, pipe: Int = 4) {
        let col = rgb.linear, d = b - a, l = simd_length(d), u = safeNormalize(d, V3(0, 0, 1)), e1 = safeNormalize(simd_cross(u, abs(u.y) < 0.9 ? V3(0, 1, 0) : V3(1, 0, 0)), V3(1, 0, 0)), e2 = simd_cross(u, e1)
        let steps = max(2, Int(turns * Float(seg)))
        var rows: [[UInt32]] = []
        for i in 0...steps {
            let f = Float(i) / Float(steps), t = f * turns * 2 * .pi, out = e1 * cos(t) + e2 * sin(t), mid = a + u * (f * l) + out * R
            rows.append((0...pipe).map { k in let p = Float(k) / Float(pipe) * 2 * .pi, n = out * cos(p) + u * sin(p); return v(mid + n * r, n, col) })
        }
        for i in 0..<steps { for k in 0..<pipe { quad(rows[i][k], rows[i][k + 1], rows[i + 1][k + 1], rows[i + 1][k]) } }
    }

    /// A disc standing out along +x or -x (`side`), such as a screw boss, a badge or a dial. Profile is (radius, height) from the surface outwards.
    func stud(_ p: V3, side: Float, _ profile: [V2], _ rgb: RGB, seg: Int = 10) {
        at(float4x4(translation: p) * float4x4(simd_quatf(angle: -side * .pi / 2, axis: V3(0, 0, 1)))) { lathe(.zero, profile.map { V2($0.x, $0.y) }, rgb, seg: seg) }
    }
    /// A cross-head screw sunk in a boss on the side of a shell.
    func screw(_ p: V3, side: Float, r: Float = 0.006, boss: RGB, head: RGB) {
        stud(p, side: side, [V2(r * 1.75, 0), V2(r * 1.6, r * 0.5), V2(r * 1.05, r * 0.5)], boss, seg: 8)
        stud(p, side: side, [V2(r, 0), V2(r * 0.8, r * 0.6), V2(0, r * 0.6)], head, seg: 6)
        let dark = RGB(0x23262E), x = p.x + side * r * 0.62
        box(V3(x, p.y, p.z), V3(r * 0.12, r * 1.2, r * 0.3), dark, bevel: 0); box(V3(x, p.y, p.z), V3(r * 0.12, r * 0.3, r * 1.2), dark, bevel: 0)
    }

    /// Raised bands round a tube along z: a ribbed sleeve, cooling fins, a knurled collar.
    func bands(_ c: V3, r: Float, from z0: Float, to z1: Float, count: Int, width: Float, _ rgb: RGB, seg: Int = 16) {
        for i in 0..<count { let f = count > 1 ? Float(i) / Float(count - 1) : 0.5; tube(V3(c.x, c.y, z0 + (z1 - z0) * f), r: r, len: width, rgb, seg: seg, bevel: min(0.002, width * 0.3)) }
    }
    /// A row of slots, bars or teeth: the same small box repeated along a line.
    func row(_ a: V3, _ b: V3, count: Int, _ size: V3, _ rgb: RGB, bevel: Float = 0.001) {
        for i in 0..<count { let f = count > 1 ? Float(i) / Float(count - 1) : 0.5; box(a + (b - a) * f, size, rgb, bevel: bevel) }
    }
}
