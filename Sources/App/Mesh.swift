import SceneKit
import simd

extension RGB {
    /// Vertex colours are linear; everything we author is sRGB.
    var linear: SIMD4<Float> {
        func f(_ c: Float) -> Float { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return SIMD4(f(r), f(g), f(b), 1)
    }
    var ui: UIColor { UIColor(red: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: 1) }
}

/// Accumulates primitives into one vertex buffer. The texture coordinate carries the surface pattern id and a packed accent colour.
final class Mesh {
    var pos: [SIMD3<Float>] = [], nrm: [SIMD3<Float>] = [], col: [SIMD4<Float>] = [], uv: [SIMD2<Float>] = []
    var idx: [UInt32] = []
    var xf = matrix_identity_float4x4
    var pattern: Float = 0
    var accent: Float = 0

    var isEmpty: Bool { idx.isEmpty }
    static func pack(_ c: RGB) -> Float { Float(Int(c.r * 15.99) * 256 + Int(c.g * 15.99) * 16 + Int(c.b * 15.99)) }

    @discardableResult
    func v(_ p: V3, _ n: V3, _ c: SIMD4<Float>) -> UInt32 {
        let q = xf * SIMD4(p, 1), m = xf * SIMD4(n, 0)
        pos.append(V3(q.x, q.y, q.z)); nrm.append(safeNormalize(V3(m.x, m.y, m.z), V3(0, 1, 0))); col.append(c); uv.append(V2(pattern, accent))
        return UInt32(pos.count - 1)
    }
    /// Winding is fixed from the normals so callers never have to think about it.
    func tri(_ a: UInt32, _ b: UInt32, _ c: UInt32) {
        let pa = pos[Int(a)], g = simd_cross(pos[Int(b)] - pa, pos[Int(c)] - pa)
        let n = nrm[Int(a)] + nrm[Int(b)] + nrm[Int(c)]
        if simd_dot(g, n) >= 0 { idx += [a, b, c] } else { idx += [a, c, b] }
    }
    func quad(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ d: UInt32) { tri(a, b, c); tri(a, c, d) }
    func face(_ ps: [V3], _ c: SIMD4<Float>) {
        let n = safeNormalize(simd_cross(ps[1] - ps[0], ps[2] - ps[0]))
        let i = ps.map { v($0, n, c) }
        for k in 1..<(ps.count - 1) { idx += [i[0], i[k], i[k + 1]] }
    }

    func at(_ m: float4x4, _ body: () -> Void) { let old = xf; xf = xf * m; body(); xf = old }

    func box(_ c: V3, _ s: V3, _ rgb: RGB, bevel: Float = 0.03) {
        let col = rgb.linear, h = s / 2, b = min(bevel, min(h.x, h.y, h.z) * 0.9)
        if b < 0.004 {
            for a in 0..<3 { for sg in [-1, 1] as [Float] {
                var n = V3.zero; n[a] = sg
                let u = (a + 1) % 3, w = (a + 2) % 3
                var i: [UInt32] = []
                for (su, sw) in [(-1, -1), (1, -1), (1, 1), (-1, 1)] as [(Float, Float)] {
                    var p = V3.zero; p[a] = sg * h[a]; p[u] = su * h[u]; p[w] = sw * h[w]
                    i.append(v(c + p, n, col))
                }
                quad(i[0], i[1], i[2], i[3])
            } }
            return
        }
        // Each corner has three vertices, one per face; faces keep flat normals and chamfers interpolate between them.
        var id = [[UInt32]](repeating: [0, 0, 0], count: 8)
        for k in 0..<8 {
            let sg = V3(k & 1 == 0 ? -1 : 1, k & 2 == 0 ? -1 : 1, k & 4 == 0 ? -1 : 1)
            for a in 0..<3 {
                var p = sg * (h - V3(repeating: b)); p[a] = sg[a] * h[a]
                var n = V3.zero; n[a] = sg[a]
                id[k][a] = v(c + p, n, col)
            }
        }
        for a in 0..<3 {
            let u = 1 << ((a + 1) % 3), w = 1 << ((a + 2) % 3)
            for s in 0...1 { let o = s << a; quad(id[o][a], id[o | u][a], id[o | u | w][a], id[o | w][a]) }
        }
        for a in 0..<3 { // edges running along axis a
            let u = (a + 1) % 3, w = (a + 2) % 3
            for su in 0...1 { for sw in 0...1 {
                let o = su << u | sw << w, p = o | 1 << a
                quad(id[o][u], id[p][u], id[p][w], id[o][w])
            } }
        }
        for k in 0..<8 { tri(id[k][0], id[k][1], id[k][2]) }
    }

    /// Lathe around the y axis: profile is (radius, y) from bottom to top.
    func lathe(_ c: V3, _ profile: [V2], _ rgb: RGB, seg: Int = 14, sx: Float = 1, sz: Float = 1, smooth: Bool = false) {
        let col = rgb.linear
        func ring(_ p: V2, _ n: V2) -> [UInt32] {
            (0...seg).map { i in
                let a = Float(i) / Float(seg) * 2 * .pi
                return v(c + V3(cos(a) * p.x * sx, p.y, sin(a) * p.x * sz), V3(cos(a) * n.x / sx, n.y, sin(a) * n.x / sz), col)
            }
        }
        func edge(_ i: Int) -> V2 { let d = profile[i + 1] - profile[i]; return simd_length(d) < 1e-6 ? V2(1, 0) : simd_normalize(V2(d.y, -d.x)) }
        for i in 0..<(profile.count - 1) {
            let n = edge(i)
            let n0 = smooth && i > 0 ? simd_normalize(n + edge(i - 1)) : n, n1 = smooth && i + 2 < profile.count ? simd_normalize(n + edge(i + 1)) : n
            let a = ring(profile[i], n0), b = ring(profile[i + 1], n1)
            for k in 0..<seg {
                if profile[i].x > 1e-5 { tri(a[k], a[k + 1], b[k]) }
                if profile[i + 1].x > 1e-5 { tri(a[k + 1], b[k + 1], b[k]) }
            }
        }
    }
    func cylinder(_ c: V3, r: Float, h: Float, _ rgb: RGB, seg: Int = 14, bevel: Float = 0, sz: Float = 1) {
        let b = min(bevel, min(r, h / 2) * 0.8)
        lathe(c, b > 0 ? [V2(0, -h / 2), V2(r - b, -h / 2), V2(r, -h / 2 + b), V2(r, h / 2 - b), V2(r - b, h / 2), V2(0, h / 2)] : [V2(0, -h / 2), V2(r, -h / 2), V2(r, h / 2), V2(0, h / 2)], rgb, seg: seg, sz: sz)
    }
    func sphere(_ c: V3, _ s: V3, _ rgb: RGB, seg: Int = 14, rings: Int = 9) {
        let p = (0...rings).map { i -> V2 in let a = Float(i) / Float(rings) * .pi - .pi / 2; return V2(max(0, cos(a)) * 0.5, sin(a) * 0.5) }
        at(float4x4(translation: c) * float4x4(scale: s)) { lathe(.zero, p, rgb, seg: seg, smooth: true) }
    }
    /// Tube along an arbitrary segment with rounded ends.
    func capsule(_ a: V3, _ b: V3, _ r: Float, _ rgb: RGB, r2: Float? = nil, seg: Int = 10) {
        let d = b - a, l = simd_length(d), q = simd_quatf(from: V3(0, 1, 0), to: safeNormalize(d, V3(0, 1, 0))), e = r2 ?? r
        var p: [V2] = []
        for i in 0...4 { let t = Float(i) / 4 * .pi / 2; p.append(V2(sin(t) * r, -cos(t) * r)) }
        for i in 0...4 { let t = Float(i) / 4 * .pi / 2; p.append(V2(cos(t) * e, l + sin(t) * e)) }
        p[0].x = 0; p[p.count - 1].x = 0
        at(float4x4(translation: a) * float4x4(q)) { lathe(.zero, p, rgb, seg: seg, smooth: true) }
    }
    /// Cylinder along z.
    func tube(_ c: V3, r: Float, len: Float, _ rgb: RGB, seg: Int = 14, bevel: Float = 0.006, hollow: Float = 0) {
        at(float4x4(translation: c) * float4x4(simd_quatf(angle: .pi / 2, axis: V3(1, 0, 0)))) {
            if hollow > 0 {
                // Muzzle faces -z, which is -y before the rotation
                lathe(.zero, [V2(0, -len / 2 + 0.03), V2(hollow, -len / 2 + 0.03)], RGB(0x15171B), seg: seg)
                lathe(.zero, [V2(hollow, -len / 2 + 0.03), V2(hollow, -len / 2), V2(r - bevel, -len / 2), V2(r, -len / 2 + bevel), V2(r, len / 2 - bevel), V2(r - bevel, len / 2), V2(0, len / 2)], rgb, seg: seg)
            } else { cylinder(.zero, r: r, h: len, rgb, seg: seg, bevel: bevel) }
        }
    }
    func blob(_ c: V3, _ s: V3, _ rgb: RGB, seed: Float) {
        // Displaced low-poly sphere; darker underneath for free ambient occlusion.
        let seg = 11, rings = 7
        var rows: [[UInt32]] = []
        for j in 0...rings {
            let b = Float(j) / Float(rings) * .pi - .pi / 2
            rows.append((0...seg).map { i in
                let a = Float(i % seg) / Float(seg) * 2 * .pi
                let n = V3(cos(b) * cos(a), sin(b), cos(b) * sin(a))
                let k = 0.5 * (1 + 0.13 * sin(n.x * 5 + seed) * cos(n.z * 6 + seed * 1.7) + 0.09 * sin(n.y * 9 + n.x * 7 + seed))
                let shade = 0.62 + 0.38 * smooth01(n.y * 0.5 + 0.5)
                return v(c + n * k * s, n, rgb.scaled(shade).linear)
            })
        }
        for j in 0..<rings { for i in 0..<seg {
            if j > 0 { tri(rows[j][i], rows[j][i + 1], rows[j + 1][i]) }
            if j < rings - 1 { tri(rows[j][i + 1], rows[j + 1][i + 1], rows[j + 1][i]) }
        } }
    }
    /// A card of leaves. Texture coordinates run 100...101 by 0...1, which the surface shader reads as a leaf cluster.
    private func card(_ c: V3, _ n: V3, _ up: V3, _ size: Float, _ rgb: RGB, _ soft: V3) {
        let r = safeNormalize(simd_cross(up, n), V3(1, 0, 0)) * size, u = safeNormalize(simd_cross(n, r), V3(0, 1, 0)) * size, k = rgb.linear, was = (pattern, accent)
        var q: [UInt32] = []
        for (x, y) in [(-1, -1), (1, -1), (1, 1), (-1, 1)] as [(Float, Float)] { pattern = 100 + (x + 1) / 2; accent = (y + 1) / 2; q.append(v(c + r * x + u * y, soft, k)) }
        (pattern, accent) = was
        idx += [q[0], q[1], q[2], q[0], q[2], q[3], q[0], q[2], q[1], q[0], q[3], q[2]]
    }
    private func leaves(_ p: Prim) {
        let s = p.size, big = (s.x + s.y + s.z) / 3; guard s.y > 0.2 else { return }
        var rng = RNG(UInt64(abs(p.pos.x * 97 + p.pos.z * 31 + p.pos.y * 7) * 10) + 1)
        let count = Int(clampf(big * big * 13, 16, 110)), size = clampf(big * 0.17, 0.16, 0.42)
        for i in 0..<count {
            let y = 1 - 1.85 * (Float(i) + 0.5) / Float(count), a = Float(i) * 2.39996, r = sqrt(max(0, 1 - y * y)), n = V3(cos(a) * r, y, sin(a) * r)
            let tilt = safeNormalize(n + V3(rng.f(-0.7, 0.7), rng.f(-0.3, 0.7), rng.f(-0.7, 0.7))), shade = (0.66 + 0.42 * smooth01(y * 0.5 + 0.5)) * rng.f(0.86, 1.14)
            card(n * s * 0.5 * rng.f(0.86, 1.04), tilt, V3(rng.f(-1, 1), 1, rng.f(-1, 1)), size * rng.f(0.8, 1.25), p.color.scaled(shade), safeNormalize(n + V3(0, 0.25, 0)))
        }
    }
    private func needles(_ p: Prim) {
        let h = p.size / 2; var rng = RNG(UInt64(abs(p.pos.x * 53 + p.pos.z * 17 + p.pos.y * 5) * 10) + 1); let count = Int(clampf(h.x * 34, 18, 64))
        for i in 0..<count {
            let t = pow((Float(i) + 0.5) / Float(count), 1.5), a = Float(i) * 2.39996, r = lerpf(h.x, h.x * 0.14, t), o = V3(cos(a), 0, sin(a))
            card(o * r * 0.92 + V3(0, lerpf(-h.y, h.y * 0.95, t) - 0.05, 0), safeNormalize(o * 0.5 + V3(0, 1, 0)), o, lerpf(0.52, 0.24, t) * rng.f(0.85, 1.2), p.color.scaled(rng.f(0.78, 1.12)), safeNormalize(o + V3(0, 0.5, 0)))
        }
    }
    private func smooth01(_ x: Float) -> Float { smooth(0, 1, x) }

    func append(_ p: Prim) {
        pattern = Float(p.pattern.rawValue)
        accent = 0
        let h = p.size / 2, c = p.color.linear
        let m = float4x4(translation: p.pos) * float4x4(simd_quatf(angle: p.yaw, axis: V3(0, 1, 0)))
        switch p.kind {
        case .box: at(m) { box(.zero, p.size, p.color, bevel: p.bevel) }
        case .cylinder: cylinder(p.pos, r: h.x, h: p.size.y, p.color, seg: h.x > 1.2 ? 28 : 12, bevel: min(0.04, h.x * 0.2))
        case .cone: at(m) { if p.finish == .foliage { needles(p) }; lathe(.zero, [V2(0, -h.y), V2(h.x, -h.y), V2(h.x * 0.12, h.y), V2(0, h.y)], p.finish == .foliage ? p.color.scaled(0.6) : p.color, seg: 12) }
        case .sphere: let big = simd_reduce_max(p.size) > 1.5; sphere(p.pos, p.size, p.color, seg: big ? 32 : 14, rings: big ? 20 : 9)
        case .blob: at(m) { let leafy = p.finish == .foliage && p.size.y > 0.2; blob(.zero, leafy ? p.size * 0.86 : p.size, leafy ? p.color.scaled(0.62) : p.color, seed: p.pos.x * 1.3 + p.pos.z * 0.7); if p.finish == .foliage { leaves(p) } }
        case .grass:
            at(m) {
                for i in 0..<14 {
                    let a = Float(i) * 2.399, r: Float = 0.05 + 0.034 * Float(i), o = V3(cos(a) * r, 0, sin(a) * r), side = V3(-sin(a), 0, cos(a)) * 0.022
                    let tip = o * 1.5 + V3(cos(a) * 0.10, p.size.y * (0.55 + 0.2 * Float(i % 4)), sin(a) * 0.10), n = V3(0, 1, 0)
                    let x = v(o - side, n, p.color.scaled(0.72).linear), y = v(o + side, n, p.color.scaled(0.72).linear), z = v(tip, n, p.color.scaled(1.15).linear)
                    idx += [x, y, z, x, z, y]
                }
            }
        case .gableX, .gableZ:
            let gx = p.kind == .gableX
            func q(_ a: Float, _ y: Float, _ b: Float) -> V3 { p.pos + (gx ? V3(a * h.x, y * h.y, b * h.z) : V3(b * h.x, y * h.y, a * h.z)) }
            let end = RGB(0xF2EADB).linear
            for s in [-1, 1] as [Float] {
                let n = gx ? simd_normalize(V3(0, h.z, s * p.size.y)) : simd_normalize(V3(s * p.size.y, h.x, 0))
                quad(v(q(-1, -1, s), n, c), v(q(1, -1, s), n, c), v(q(1, 1, 0), n, c), v(q(-1, 1, 0), n, c))
                let e = gx ? V3(s, 0, 0) : V3(0, 0, s)
                pattern = 0
                tri(v(q(s, -1, -1), e, end), v(q(s, -1, 1), e, end), v(q(s, 1, 0), e, end))
                pattern = Float(p.pattern.rawValue)
            }
            let d = V3(0, -1, 0)
            quad(v(q(-1, -1, -1), d, c), v(q(1, -1, -1), d, c), v(q(1, -1, 1), d, c), v(q(-1, -1, 1), d, c))
        case .ramp:
            let lo = p.pos - h, hi = p.pos + h
            // Corner heights: solid wedge rising toward the axis direction
            func top(_ x: Bool, _ z: Bool) -> Float {
                switch p.axis { case 0: return x ? hi.y : lo.y; case 1: return x ? lo.y : hi.y; case 2: return z ? hi.y : lo.y; default: return z ? lo.y : hi.y }
            }
            let cs: [(Bool, Bool)] = [(false, false), (true, false), (true, true), (false, true)]
            let t = cs.map { V3($0.0 ? hi.x : lo.x, top($0.0, $0.1), $0.1 ? hi.z : lo.z) }, b = t.map { V3($0.x, lo.y, $0.z) }
            let tn = Collider(kind: .ramp, lo: lo, hi: hi, axis: p.axis).rampNormal
            let ti = t.map { v($0, tn, c) }
            quad(ti[0], ti[1], ti[2], ti[3])
            for (i, n) in [V3(0, 0, -1), V3(1, 0, 0), V3(0, 0, 1), V3(-1, 0, 0)].enumerated() {
                let j = (i + 1) % 4
                if t[i].y - b[i].y < 0.001 && t[j].y - b[j].y < 0.001 { continue }
                quad(v(b[i], n, c), v(b[j], n, c), v(t[j], n, c), v(t[i], n, c))
            }
            let bi = b.map { v($0, V3(0, -1, 0), c) }
            quad(bi[0], bi[1], bi[2], bi[3])
        }
    }

    func geometry(_ m: SCNMaterial) -> SCNGeometry {
        func src<T>(_ a: [T], _ s: SCNGeometrySource.Semantic, _ n: Int) -> SCNGeometrySource {
            SCNGeometrySource(data: a.withUnsafeBytes { Data($0) }, semantic: s, vectorCount: a.count, usesFloatComponents: true, componentsPerVector: n, bytesPerComponent: 4, dataOffset: 0, dataStride: MemoryLayout<T>.stride)
        }
        let e = SCNGeometryElement(data: idx.withUnsafeBytes { Data($0) }, primitiveType: .triangles, primitiveCount: idx.count / 3, bytesPerIndex: 4)
        let g = SCNGeometry(sources: [src(pos, .vertex, 3), src(nrm, .normal, 3), src(col, .color, 4), src(uv, .texcoord, 2)], elements: [e])
        g.materials = [m]
        return g
    }
}

extension float4x4 {
    init(translation t: V3) { self = matrix_identity_float4x4; columns.3 = SIMD4(t, 1) }
    init(scale s: V3) { self = float4x4(diagonal: SIMD4(s, 1)) }
}
