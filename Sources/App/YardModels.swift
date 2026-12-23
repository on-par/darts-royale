import SceneKit
import simd

/// One Call Your Shot yard as you see it: the props, the things to pass, and the targets, which react when they are hit.
final class YardSet {
    let root = SCNNode()
    private let yard: CallYard
    private var targets: [(node: SCNNode, moving: SCNNode, since: Float)] = []
    private var gates: [(node: SCNNode, since: Float)] = []
    private var streamers: [SCNNode] = []

    init(_ y: CallYard) {
        yard = y
        for f in Finish.allCases {
            let m = Mesh(); for p in y.prims where p.finish == f { m.append(p) }
            if !m.isEmpty { root.addChildNode(SCNNode(geometry: m.geometry(Materials.of(f)))) }
        }
        switch y.place {
        case .golf: lettering("CRAZY GOLF", V3(-37, 3.85, 42.8), 0.95)
        case .docks: break
        case .square: lettering("OLD TOWN FAIR", V3(-0.7, 4.7, -15.5), 0.72)
        default: lettering("MARLOW POINT", V3(21.5, 3.0, 140.9), 1.25); lettering("SUMMER GAMES", V3(21.5, 1.5, 140.9), 0.95)
        }
        for t in y.targets { let (n, k) = Self.build(t); n.simdOrientation = facing; root.addChildNode(n); targets.append((n, k, 99)); if case .orbit(let r, _) = t.motion { track(t.pos, r) } }
        for g in y.gates { let n = Self.build(g); n.simdPosition = g.pos; root.addChildNode(n); gates.append((n, 99)) }
        // Paper streamers that only come out in a breeze
        for i in 0..<26 { let m = Mesh(); m.box(.zero, V3(0.3, 0.012, 0.055), [RGB(0xF25F9C), RGB(0xFFC531), RGB(0xF7F3EA), RGB(0x1FA7A8)][i % 4], bevel: 0); let n = SCNNode(geometry: m.geometry(Materials.gloss)); n.castsShadow = false; n.isHidden = true; root.addChildNode(n); streamers.append(n) }
    }
    private var facing: simd_quatf { simd_quatf(angle: yard.turn, axis: V3(0, 1, 0)) }

    /// A hoop around one axis: 0 x, 1 y, 2 z.
    static func ring(_ m: Mesh, _ c: V3, _ R: Float, _ r: Float, _ axis: Int, seg: Int = 28, _ color: (Int) -> RGB) {
        func p(_ i: Int) -> V3 { let a = Float(i) / Float(seg) * 2 * .pi, u = cos(a) * R, v = sin(a) * R; return c + (axis == 0 ? V3(0, v, u) : axis == 1 ? V3(u, 0, v) : V3(u, v, 0)) }
        for i in 0..<seg { m.capsule(p(i), p(i + 1), r, color(i), seg: 10) }
    }
    private func track(_ c: V3, _ r: Float) {
        let m = Mesh(); for s in [-0.17, 0.17] as [Float] { Self.ring(m, V3(c.x, 0.06, c.z), r + s, 0.022, 1, seg: 60) { _ in RGB(0x8C949C) } }
        let t = Mesh(); for i in 0..<56 { let a = Float(i) / 56 * 2 * .pi; t.at(float4x4(translation: V3(c.x + cos(a) * r, 0.025, c.z + sin(a) * r)) * simd_float4x4(simd_quatf(angle: -a, axis: V3(0, 1, 0)))) { t.box(.zero, V3(0.52, 0.04, 0.12), RGB(0x7D5C3C), bevel: 0.01) } }
        root.addChildNode(SCNNode(geometry: m.geometry(Materials.metal))); root.addChildNode(SCNNode(geometry: t.geometry(Materials.matte)))
    }

    private static func build(_ g: YardGate) -> SCNNode {
        let n = SCNNode(), m = Mesh(); var mat = Materials.gloss
        switch g.shape {
        case .balloon(let r):
            let c = SCNNode(); c.name = "balloon"; n.addChildNode(c)
            m.sphere(.zero, V3(1.86, 2.1, 1.86) * r, RGB(0xF23F5D), seg: 30, rings: 20); m.lathe(V3(0, -r * 1.05, 0), [V2(0.02, 0.06), V2(0.07, -0.05), V2(0, -0.04)], RGB(0xC92A46), seg: 12)
            c.addChildNode(SCNNode(geometry: m.geometry(mat)))
            let s = Mesh(); s.capsule(V3(0, -g.pos.y + 0.15, 0), V3(0, -r * 1.05, 0), 0.008, RGB(0xF7F3EA), seg: 5); s.cylinder(V3(0, -g.pos.y + 0.12, 0), r: 0.16, h: 0.24, RGB(0x24476B), bevel: 0.03); n.addChildNode(SCNNode(geometry: s.geometry(Materials.gloss)))
            return n
        case .pipe(let r, let out, let heading):
            // In at the bottom, up the back and out of the top, with a fat collar at each end
            let red = RGB(0xE5343F), lip = RGB(0xFFC531), e = out - g.pos, back = V3(0, 0, -1.9), R: Float = 0.62
            m.capsule(V3(0, 0, -1.3), back, R, red, seg: 26); m.capsule(back, V3(0, e.y, e.z), R, red, seg: 26); m.capsule(V3(0, e.y, e.z), V3(0, e.y, e.z) + heading * 0.2, R, red, seg: 26)
            m.at(simd_float4x4(simd_quatf(angle: .pi / 2, axis: V3(1, 0, 0)))) { m.lathe(.zero, [V2(r, -0.7), V2(r, 0), V2(R + 0.08, 0), V2(R + 0.08, -0.3), V2(R, -0.3), V2(R, -0.72)], red, seg: 32) }
            Self.ring(m, V3(0, 0, 0.0), R + 0.02, 0.09, 2) { _ in lip }; Self.ring(m, e, R, 0.09, 0) { _ in lip }
            let d = Mesh(); d.at(simd_float4x4(simd_quatf(angle: .pi / 2, axis: V3(1, 0, 0)))) { d.cylinder(V3(0, -0.5, 0), r: r, h: 0.02, RGB(0x1A0C10), seg: 30) }; d.at(float4x4(translation: e + heading * 0.02) * simd_float4x4(simd_quatf(angle: .pi / 2, axis: V3(0, 0, 1)))) { d.cylinder(.zero, r: R - 0.03, h: 0.02, RGB(0x1A0C10), seg: 30) }
            n.addChildNode(SCNNode(geometry: d.geometry(Materials.matte)))
        case .hoop(let r, let axis):
            let R = r + 0.1
            switch g.look {
            case .tyre:
                mat = Materials.matte; let k = RGB(0x24262B); ring(m, .zero, r + 0.15, 0.16, axis, seg: 34) { i in i % 2 == 0 ? k : k.scaled(1.35) }; m.capsule(V3(0, r + 0.25, 0), V3(0, 4.85, 0), 0.03, RGB(0xD8C9A3), seg: 7)
                let w = Mesh(); for s in [-0.13, 0.13] as [Float] { ring(w, axis == 0 ? V3(s, 0, 0) : V3(0, 0, s), r + 0.14, 0.04, axis) { _ in RGB(0xF7F3EA) } }; n.addChildNode(SCNNode(geometry: w.geometry(Materials.gloss)))
            case .doughnut:
                ring(m, .zero, r + 0.24, 0.24, axis, seg: 36) { _ in RGB(0xD79A4F) }; ring(m, V3(0, 0, 0.07), r + 0.24, 0.215, axis, seg: 36) { _ in RGB(0xF58FB4) }
                for i in 0..<44 { let a = Float(i) * 2.39996, q = r + 0.24 + 0.13 * sin(Float(i) * 1.7), p = V3(cos(a) * q, sin(a) * q, 0.07 + sqrt(max(0, 0.215 * 0.215 - (q - r - 0.24) * (q - r - 0.24)))); m.capsule(p, p + V3(sin(a * 7), cos(a * 7), 0) * 0.08, 0.017, [RGB(0xFFC531), RGB(0x1FA7A8), RGB(0xF7F3EA), RGB(0x8E5BD0)][i % 4], seg: 5) }
            case .loop:
                ring(m, .zero, R, 0.1, axis, seg: 30) { ($0 / 3) % 2 == 0 ? RGB(0xFFC531) : RGB(0x24476B) }; m.capsule(V3(0, -g.pos.y, 0), V3(0, -R, 0), 0.07, RGB(0x24476B)); m.cylinder(V3(0, -g.pos.y + 0.06, 0), r: 0.42, h: 0.12, RGB(0x24476B), seg: 22, bevel: 0.03)
            default:
                ring(m, .zero, R, 0.1, axis, seg: 24) { ($0 / 3) % 2 == 0 ? RGB(0xE63946) : RGB(0xF7F3EA) }; m.capsule(V3(0, R, 0), V3(0, 3.2 - g.pos.y, 0), 0.02, RGB(0xD8C9A3), seg: 5)
            }
        case .space: return n
        }
        n.addChildNode(SCNNode(geometry: m.geometry(mat)))
        return n
    }
    private func lettering(_ s: String, _ p: V3, _ size: CGFloat) {
        let t = SCNText(string: s, extrusionDepth: 0.06), base = UIFont.systemFont(ofSize: size, weight: .black)
        t.font = base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? base; t.flatness = 0.05
        let m = SCNMaterial(); m.lightingModel = .physicallyBased; m.diffuse.contents = RGB(0xFFF6E3).ui; m.roughness.contents = 0.5; t.materials = [m]
        m.shaderModifiers = [.surface: Forge.arguments + "#pragma body\nconstexpr sampler ds(filter::linear, mip_filter::linear, address::repeat); _surface.roughness *= 0.7 + 0.5 * detail.sample(ds, _surface.position.xy * 0.7, 0).b;"]; Forge.dress(m, layer: 0)
        let n = SCNNode(geometry: t), b = t.boundingBox
        n.simdPivot.columns.3 = SIMD4((b.min.x + b.max.x) / 2, (b.min.y + b.max.y) / 2, 0, 1)
        n.simdPosition = p; n.simdOrientation = simd_quatf(angle: .pi + yard.turn, axis: V3(0, 1, 0)); root.addChildNode(n)
    }

    static func build(_ t: YardTarget) -> (SCNNode, SCNNode) {
        let n = SCNNode(), k = SCNNode(), m = Mesh(); n.simdPosition = t.pos; n.addChildNode(k)
        var mat = Materials.gloss
        switch t.kind {
        case .bell:
            mat = Materials.metal; k.simdPosition = V3(0, 0.5, 0)
            m.lathe(V3(0, -0.9, 0), [V2(0.46, 0), V2(0.42, 0.06), V2(0.33, 0.24), V2(0.28, 0.55), V2(0.2, 0.74), V2(0.05, 0.82)], RGB(0xE0A93B), seg: 28, smooth: true); m.sphere(V3(0, -0.9, 0), V3(repeating: 0.2), RGB(0x8A6420))
        case .cans:
            for (x, y, c) in [(-0.27, -0.5, 0xE63946), (0, -0.5, 0x2D7DD2), (0.27, -0.5, 0xFFC531), (-0.135, -0.14, 0x2A9D8F), (0.135, -0.14, 0xE4572E), (0, 0.22, 0xD65DB1)] as [(Float, Float, Int)] {
                let c1 = Mesh(); c1.cylinder(V3(0, 0.17, 0), r: 0.125, h: 0.34, RGB(c), seg: 18, bevel: 0.012); c1.cylinder(V3(0, 0.17, 0), r: 0.127, h: 0.13, RGB(0xF7F3EA), seg: 18); c1.cylinder(V3(0, 0.335, 0), r: 0.11, h: 0.02, RGB(0xC9CDD2), seg: 18)
                let cn = SCNNode(geometry: c1.geometry(Materials.gloss)); cn.simdPosition = V3(x, y, 0); k.addChildNode(cn)
            }
            return (n, k)
        case .duck:
            let y = RGB(0xFFD21F); m.blob(V3(0, 0, 0), V3(0.95, 0.62, 1.2), y, seed: 0); m.sphere(V3(0, 0, 0), V3(0.92, 0.66, 1.18), y, seg: 22, rings: 14); m.sphere(V3(0, 0.5, -0.32), V3(0.58, 0.56, 0.58), y, seg: 20, rings: 12)
            m.sphere(V3(0, 0.45, -0.64), V3(0.26, 0.1, 0.24), RGB(0xF0762B), seg: 14, rings: 8); m.sphere(V3(0, 0.12, 0.6), V3(0.34, 0.3, 0.4), y)
            for s in [-1, 1] as [Float] { m.sphere(V3(s * 0.19, 0.58, -0.53), V3(repeating: 0.09), RGB(0x15171B)); m.sphere(V3(s * 0.44, 0.06, 0.08), V3(0.16, 0.34, 0.66), RGB(0xF6BE12)) }
        case .horn:
            mat = Materials.metal; m.lathe(V3(0, 0, 0), [V2(0.05, -0.5), V2(0.08, -0.2), V2(0.14, 0.05), V2(0.26, 0.24), V2(0.38, 0.32)], RGB(0xE0A93B), seg: 26, smooth: true)
            m.sphere(V3(0, -0.6, 0), V3(repeating: 0.32), RGB(0xC22B2B)); k.simdOrientation = simd_quatf(angle: -.pi / 2, axis: V3(1, 0, 0))
            let st = Mesh(); st.box(V3(0, -0.3, 0.1), V3(0.09, 0.5, 0.09), RGB(0x2F3640)); n.addChildNode(SCNNode(geometry: st.geometry(Materials.gloss)))
        case .pinwheel:
            for i in 0..<8 { let a = Float(i) * .pi / 4, c = [RGB(0xE63946), RGB(0xFFC531), RGB(0x2D7DD2), RGB(0x2A9D8F)][i % 4]; m.at(simd_float4x4(simd_quatf(angle: a, axis: V3(0, 0, 1)))) { m.box(V3(0.31, 0.09, 0.02), V3(0.5, 0.2, 0.02), c, bevel: 0.008) } }
            m.sphere(.zero, V3(repeating: 0.16), RGB(0xF7F3EA))
        case .weathercock:
            mat = Materials.metal; let gold = RGB(0xE0A93B), iron = RGB(0x2F3640)
            let st = Mesh(); st.capsule(V3(0, -0.8, 0), V3(0, -0.2, 0), 0.035, iron, seg: 8); for a in [0, 1] as [Float] { st.capsule(V3(a - 1, -0.5, -a) * 0.4, V3(1 - a, -0.5, a) * 0.4, 0.02, iron, seg: 6) }; n.addChildNode(SCNNode(geometry: st.geometry(Materials.metal)))
            m.sphere(V3(0, 0, 0), V3(0.72, 0.44, 0.16), gold, seg: 20); m.sphere(V3(-0.3, 0.27, 0), V3(0.3, 0.34, 0.14), gold); m.capsule(V3(-0.42, 0.28, 0), V3(-0.56, 0.24, 0), 0.05, RGB(0xF2C04F), r2: 0.01, seg: 8)
            for i in 0..<3 { m.sphere(V3(-0.36 + Float(i) * 0.08, 0.47, 0), V3(0.12, 0.16, 0.08), RGB(0xC22B2B)) }
            for i in 0..<4 { let a = Float(i) * 0.33 + 0.1; m.capsule(V3(0.25, 0.04, 0), V3(0.25 + cos(a) * 0.42, 0.04 + sin(a) * 0.5, 0), 0.07, gold, r2: 0.03, seg: 8) }
            m.capsule(V3(-0.6, -0.26, 0), V3(0.6, -0.26, 0), 0.025, iron, seg: 6); m.capsule(V3(-0.6, -0.26, 0), V3(-0.78, -0.26, 0), 0.09, iron, r2: 0.005, seg: 8)
        case .gopher:
            mat = Materials.matte; let f = RGB(0xA8733F), l = RGB(0xE3C08E)
            m.sphere(V3(0, -0.45, 0), V3(0.7, 1.3, 0.62), f, seg: 20, rings: 14); m.sphere(V3(0, 0.12, 0), V3(0.72, 0.66, 0.64), f, seg: 20, rings: 14); m.sphere(V3(0, -0.4, -0.12), V3(0.5, 0.95, 0.46), l, seg: 16); m.sphere(V3(0, 0.03, -0.27), V3(0.4, 0.26, 0.26), l, seg: 16)
            m.sphere(V3(0, 0.09, -0.4), V3(0.13, 0.09, 0.08), RGB(0x2A1C16)); m.box(V3(0, -0.1, -0.375), V3(0.11, 0.13, 0.03), RGB(0xFBF7EF), bevel: 0.01)
            for s in [-1, 1] as [Float] { m.sphere(V3(s * 0.15, 0.22, -0.28), V3(repeating: 0.11), RGB(0x15171B)); m.sphere(V3(s * 0.165, 0.245, -0.327), V3(repeating: 0.03), RGB(0xFFFFFF)); m.sphere(V3(s * 0.29, 0.36, 0), V3(0.17, 0.17, 0.1), f); m.sphere(V3(s * 0.3, -0.28, -0.27), V3(0.15, 0.2, 0.14), f) }
        case .frog:
            let g = RGB(0x5DB53C), l = RGB(0xCDE68A)
            m.blob(V3(0, -0.35, 0.1), V3(1.5, 1.0, 1.2), g, seed: 0); m.sphere(V3(0, -0.32, -0.1), V3(1.15, 0.86, 1.05), l, seg: 22, rings: 14)
            for s in [-1, 1] as [Float] { m.sphere(V3(s * 0.62, -0.5, 0), V3(0.55, 0.6, 0.95), g, seg: 18); m.sphere(V3(s * 0.52, -0.73, -0.55), V3(0.5, 0.16, 0.5), g); m.sphere(V3(s * 0.36, 0.62, -0.02), V3(0.4, 0.42, 0.38), g); m.sphere(V3(s * 0.36, 0.65, -0.14), V3(0.28, 0.3, 0.2), RGB(0xFFFFFF)); m.sphere(V3(s * 0.35, 0.64, -0.22), V3(0.13, 0.17, 0.09), RGB(0x15171B)) }
            // The mouth is wide open: a dark bowl with a lip and a tongue
            m.sphere(V3(0, 0.12, -0.02), V3(1.2, 0.86, 1.0), g, seg: 24, rings: 14); m.sphere(V3(0, 0.08, -0.2), V3(0.92, 0.6, 0.76), RGB(0x6E1F2B), seg: 22, rings: 12); m.sphere(V3(0, -0.08, -0.42), V3(0.5, 0.16, 0.42), RGB(0xF27A8A))
            for i in 0..<22 { let a = Float(i) / 22 * 2 * .pi, b = Float(i + 1) / 22 * 2 * .pi; func q(_ t: Float) -> V3 { V3(cos(t) * 0.46, 0.08 + sin(t) * 0.31, -0.42 + 0.1 * abs(cos(t))) }; m.capsule(q(a), q(b), 0.055, g, seg: 8) }
        case .gong:
            mat = Materials.metal; k.simdPosition = V3(0, 0.62, 0)
            m.at(simd_float4x4(simd_quatf(angle: -.pi / 2, axis: V3(1, 0, 0)))) { m.lathe(V3(0, 0, -0.62), [V2(0, 0.1), V2(0.13, 0.1), V2(0.17, 0.05), V2(0.5, 0.04), V2(0.56, 0), V2(0.56, -0.06), V2(0.5, -0.02), V2(0, -0.02)], RGB(0xC98F2E), seg: 34, smooth: true) }
            for s in [-0.25, 0.25] as [Float] { m.capsule(V3(s, 0.2, 0), V3(s, -0.13, 0), 0.015, RGB(0xD8C9A3), seg: 6) }
        case .golfBall: m.sphere(.zero, V3(repeating: 1.04), RGB(0xFDFDFB), seg: 30, rings: 20)
            for i in 0..<70 { let y = 1 - 2 * (Float(i) + 0.5) / 70, r = sqrt(1 - y * y), a = Float(i) * 2.39996; m.sphere(V3(cos(a) * r, y, sin(a) * r) * 0.51, V3(repeating: 0.09), RGB(0xD9DDE2), seg: 8, rings: 5) }
        case .fish:
            let b = RGB(0x3E9CBF), l = RGB(0xE8F3F5); k.simdPosition = .zero
            m.sphere(V3(0, -0.02, 0), V3(0.44, 1.2, 0.72), b, seg: 24, rings: 16); m.sphere(V3(0, -0.04, 0.13), V3(0.4, 1.02, 0.52), l, seg: 20, rings: 14)
            m.sphere(V3(0, -0.72, 0), V3(0.12, 0.34, 0.8), RGB(0xF2A541), seg: 14); m.sphere(V3(0, -0.02, -0.4), V3(0.07, 0.6, 0.3), RGB(0xF2A541)); m.capsule(V3(0, 0.56, 0), V3(0, 0.66, 0), 0.12, RGB(0xF27A8A), seg: 12)
            for s in [-1, 1] as [Float] { m.sphere(V3(s * 0.17, 0.34, -0.04), V3(repeating: 0.19), RGB(0xFFFFFF)); m.sphere(V3(s * 0.23, 0.35, -0.05), V3(0.09, 0.11, 0.11), RGB(0x15171B)); m.sphere(V3(s * 0.24, -0.08, 0.08), V3(0.06, 0.34, 0.2), RGB(0xF2A541)) }
            let st = Mesh(); st.capsule(V3(0, 0.66, 0), V3(0, 4.2, 0), 0.025, RGB(0x4A4F57), seg: 6); st.sphere(V3(0, 0.72, 0), V3(repeating: 0.14), RGB(0xC9CDD2)); n.addChildNode(SCNNode(geometry: st.geometry(Materials.gloss)))
        case .crab:
            let c = RGB(0xE4502E), d = RGB(0xC93E20)
            m.sphere(V3(0, 0.02, 0), V3(0.96, 0.5, 0.68), c, seg: 24, rings: 14)
            for s in [-1, 1] as [Float] {
                m.capsule(V3(s * 0.14, 0.18, -0.16), V3(s * 0.17, 0.44, -0.22), 0.03, c, seg: 8); m.sphere(V3(s * 0.17, 0.48, -0.23), V3(repeating: 0.16), RGB(0xFFFFFF)); m.sphere(V3(s * 0.17, 0.48, -0.3), V3(repeating: 0.08), RGB(0x15171B))
                m.capsule(V3(s * 0.4, 0.04, -0.15), V3(s * 0.64, 0.2, -0.3), 0.055, d, seg: 8); m.sphere(V3(s * 0.7, 0.36, -0.32), V3(0.3, 0.36, 0.18), c, seg: 16); m.sphere(V3(s * 0.6, 0.52, -0.33), V3(0.12, 0.26, 0.12), d)
                for i in 0..<3 { let z = Float(i) * 0.2 - 0.12; m.capsule(V3(s * 0.38, -0.05, z), V3(s * 0.62, 0.02, z * 1.3), 0.035, d, seg: 7); m.capsule(V3(s * 0.62, 0.02, z * 1.3), V3(s * 0.7, -0.33, z * 1.5), 0.035, d, r2: 0.015, seg: 7) }
            }
        case .wheel:
            let w = RGB(0x9A5B2C), g = RGB(0xE0A93B); YardSet.ring(m, .zero, 0.42, 0.05, 2) { _ in w }; YardSet.ring(m, V3(0, 0, -0.045), 0.42, 0.018, 2) { _ in g }
            for i in 0..<8 { let a = Float(i) * .pi / 4, d = V3(cos(a), sin(a), 0); m.capsule(d * 0.06, d * 0.44, 0.03, w, seg: 8); m.capsule(d * 0.46, d * 0.62, 0.032, w, r2: 0.045, seg: 8) }
            m.sphere(.zero, V3(0.22, 0.22, 0.16), g)
        case .lamp:
            let i = RGB(0x24476B); m.lathe(.zero, [V2(0, 0.5), V2(0.06, 0.46), V2(0.3, 0.28), V2(0.32, 0.22), V2(0, 0.22)], i, seg: 20); m.lathe(.zero, [V2(0, -0.24), V2(0.28, -0.24), V2(0.26, -0.32), V2(0, -0.34)], i, seg: 20); m.sphere(V3(0, 0.52, 0), V3(repeating: 0.1), i)
            for j in 0..<4 { let a = Float(j) * .pi / 2 + .pi / 4; m.capsule(V3(cos(a) * 0.27, -0.26, sin(a) * 0.27), V3(cos(a) * 0.27, 0.25, sin(a) * 0.27), 0.02, i, seg: 6) }
            let dull = Mesh(); dull.sphere(.zero, V3(0.4, 0.46, 0.4), RGB(0xCFC9B4), seg: 18); n.addChildNode(SCNNode(geometry: dull.geometry(Materials.gloss)))
            let lit = Mesh(); lit.sphere(.zero, V3(0.42, 0.48, 0.42), RGB(0xFFE9A8), seg: 18); let ln = SCNNode(geometry: lit.geometry(Materials.of(.glow))); ln.name = "lit"; ln.isHidden = true; n.addChildNode(ln)
        case .gull:
            let w = RGB(0xF7F3EA), g = RGB(0x9AA5AF); k.simdPosition = V3(0, -0.42, 0)
            m.at(float4x4(translation: V3(0, 0.42, 0))) {
                m.sphere(V3(0, 0.02, 0), V3(0.8, 0.42, 0.42), w, seg: 20); m.sphere(V3(-0.32, 0.3, 0), V3(repeating: 0.3), w, seg: 16); m.capsule(V3(-0.44, 0.29, 0), V3(-0.62, 0.25, 0), 0.045, RGB(0xF2A541), r2: 0.015, seg: 8); m.capsule(V3(-0.28, 0.1, 0), V3(-0.32, 0.26, 0), 0.12, w, seg: 12)
                for s in [-1, 1] as [Float] { m.sphere(V3(-0.36, 0.34, s * 0.13), V3(repeating: 0.05), RGB(0x15171B)); m.sphere(V3(0.1, 0.08, s * 0.19), V3(0.74, 0.28, 0.1), g, seg: 16); m.capsule(V3(0, -0.12, s * 0.09), V3(0, -0.38, s * 0.09), 0.02, RGB(0xF2A541), seg: 6) }
                m.box(V3(0, -0.4, 0), V3(0.5, 0.06, 0.34), RGB(0x8A623F), bevel: 0.01)
            }
        case .clock:
            let i = RGB(0x2F4858); m.at(simd_float4x4(simd_quatf(angle: .pi / 2, axis: V3(1, 0, 0)))) { m.cylinder(.zero, r: 0.62, h: 0.3, i, seg: 36, bevel: 0.04); m.cylinder(.zero, r: 0.53, h: 0.33, RGB(0xFBF7EF), seg: 36) }
            for j in 0..<12 { let a = Float(j) * .pi / 6; m.at(simd_float4x4(simd_quatf(angle: a, axis: V3(0, 0, 1)))) { m.box(V3(0, 0.44, -0.17), V3(j % 3 == 0 ? 0.05 : 0.025, 0.1, 0.02), i, bevel: 0) } }
            for (name, len, w) in [("hour", 0.26, 0.05), ("minute", 0.4, 0.034)] as [(String, Float, Float)] { let h = Mesh(); h.box(V3(0, len / 2 - 0.04, -0.19), V3(w, len, 0.02), RGB(0x15171B), bevel: 0); let hn = SCNNode(geometry: h.geometry(Materials.gloss)); hn.name = name; k.addChildNode(hn) }
        case .iceCream:
            let st = Mesh(); st.lathe(.zero, [V2(0, -1.85), V2(0.1, -1.85), V2(0.42, -0.34), V2(0.46, -0.3), V2(0.46, -0.2), V2(0, -0.2)], RGB(0xD9A05B), seg: 26); for y in [-1.4, -1.1, -0.8, -0.5] as [Float] { YardSet.ring(st, V3(0, y, 0), 0.105 + (y + 1.85) * 0.212, 0.012, 1) { _ in RGB(0xB97F3D) } }
            st.sphere(V3(0, -0.2, 0), V3(0.84, 0.3, 0.84), RGB(0xFFF1DC), seg: 24); n.addChildNode(SCNNode(geometry: st.geometry(Materials.gloss)))
            m.blob(V3(0, 0.12, 0), V3(1.0, 0.86, 1.0), RGB(0xF58FB4), seed: 3); m.sphere(V3(0, 0.12, 0), V3(0.98, 0.84, 0.98), RGB(0xF58FB4), seg: 26, rings: 16); m.sphere(V3(0.04, 0.6, 0), V3(repeating: 0.22), RGB(0xC8202F)); m.capsule(V3(0.04, 0.68, 0), V3(0.12, 0.86, 0), 0.012, RGB(0x4E8B3F), seg: 6)
            for i in 0..<26 { let y = 0.95 - Float(i) * 0.045, r = sqrt(1 - y * y), a = Float(i) * 2.39996, q = V3(cos(a) * r * 0.49, 0.12 + y * 0.42, sin(a) * r * 0.49); m.capsule(q, q + V3(sin(a * 3), 0.2, cos(a * 5)) * 0.06, 0.013, [RGB(0xFFC531), RGB(0x1FA7A8), RGB(0xF7F3EA), RGB(0xE4572E)][i % 4], seg: 5) }
        case .pinata:
            // A five-pointed paper star with a frill at each tip
            let cs = [RGB(0xF25F9C), RGB(0xFFC531), RGB(0x1FA7A8), RGB(0xE4572E), RGB(0x8E5BD0)]
            for i in 0..<5 { let a = Float(i) / 5 * 2 * .pi + .pi / 2, d = V3(cos(a), sin(a), 0)
                for j in 0..<5 { let t = Float(j) / 5; m.capsule(d * (0.1 + t * 0.52), d * (0.1 + (t + 0.2) * 0.52), 0.24 * (1 - t) + 0.02, j % 2 == 0 ? cs[i] : RGB(0xFFF6E3), r2: 0.24 * (1 - t - 0.2) + 0.03, seg: 14) }
                for j in 0..<6 { let b = Float(j) - 2.5; m.capsule(d * 0.62, d * 0.8 + V3(-d.y, d.x, 0) * b * 0.045 + V3(0, 0, b * 0.02), 0.012, cs[(i + 1) % 5], seg: 5) } }
            m.sphere(.zero, V3(0.62, 0.62, 0.56), cs[1], seg: 22)
            let st = Mesh(); st.capsule(V3(0, 0.6, 0), V3(0, 2.6, 0), 0.02, RGB(0xD8C9A3), seg: 6); n.addChildNode(SCNNode(geometry: st.geometry(Materials.matte)))
        case .train:
            let r = RGB(0xD62F2F), i = RGB(0x24262B), g = RGB(0xE0A93B)
            m.box(V3(0, -0.14, 0.02), V3(0.42, 0.12, 0.98), i); m.capsule(V3(0, 0.08, -0.34), V3(0, 0.08, 0.1), 0.18, r, seg: 18); m.capsule(V3(0, 0.08, -0.5), V3(0, 0.08, -0.46), 0.14, i, seg: 16); m.box(V3(0, 0.2, 0.3), V3(0.46, 0.56, 0.38), r, bevel: 0.04); m.box(V3(0, 0.51, 0.3), V3(0.56, 0.07, 0.5), g, bevel: 0.03); m.box(V3(0, 0.3, 0.3), V3(0.48, 0.2, 0.22), RGB(0x1D2733), bevel: 0.02)
            m.lathe(V3(0, 0.2, -0.34), [V2(0.06, 0), V2(0.06, 0.2), V2(0.11, 0.3), V2(0, 0.3)], i, seg: 14); m.sphere(V3(0, 0.27, -0.08), V3(repeating: 0.16), g)
            for s in [-1, 1] as [Float] { for z in [-0.34, -0.02, 0.32] as [Float] { m.at(float4x4(translation: V3(s * 0.23, -0.19, z)) * simd_float4x4(simd_quatf(angle: .pi / 2, axis: V3(0, 0, 1)))) { m.cylinder(.zero, r: 0.13, h: 0.06, g, seg: 16, bevel: 0.01) } } }
        case .hat:
            let st = Mesh(), c = RGB(0xCFC3AE); st.sphere(V3(0, -0.36, 0), V3(0.42, 0.52, 0.46), c, seg: 22, rings: 14); st.capsule(V3(0, -0.8, 0), V3(0, -0.55, 0), 0.1, c); st.lathe(.zero, [V2(0, -2.0), V2(0.24, -2.0), V2(0.2, -1.5), V2(0.34, -1.05), V2(0.3, -0.86), V2(0.1, -0.78), V2(0, -0.78)], c, seg: 24, sx: 1.15, sz: 0.8, smooth: true); st.sphere(V3(0, -0.38, -0.22), V3(0.08, 0.13, 0.12), c)
            for s in [-1, 1] as [Float] { st.capsule(V3(s * 0.12, -0.5, -0.22), V3(0.02 * s, -0.47, -0.245), 0.025, RGB(0x4A3426), r2: 0.03, seg: 8) }
            n.addChildNode(SCNNode(geometry: st.geometry(Materials.matte)))
            m.lathe(V3(0, -0.18, 0), [V2(0, 0), V2(0.44, 0), V2(0.46, 0.02), V2(0.44, 0.045), V2(0.27, 0.05), V2(0.25, 0.3), V2(0.29, 0.56), V2(0.27, 0.58), V2(0, 0.58)], RGB(0x23252B), seg: 30); m.lathe(V3(0, -0.12, 0), [V2(0.272, 0), V2(0.265, 0.11)], RGB(0xC22B2B), seg: 30)
        }
        k.addChildNode(SCNNode(geometry: m.geometry(mat)))
        return (n, k)
    }
    func struck(_ i: Int) { targets[i].since = 0 }
    func popped(_ i: Int) { gates[i].since = 0 }
    var movers: [Mover] {
        targets.enumerated().map { i, t in let r = yard.targets[i].radius + 0.2; return Mover(t.moving, .zero, V3(repeating: r)) }
            + gates.indices.filter { yard.gates[$0].motion != .still }.map { Mover(gates[$0].node, .zero, V3(repeating: 1)) }
    }
    /// Off it flies, then a stagehand puts it back.
    private func tossed(_ n: SCNNode, _ s: Float, spin: V3) {
        if s < 1.9 { n.simdPosition = V3(0.5 * s, 3.4 * s - 5.5 * s * s, 4.5 * s); n.simdOrientation = simd_quatf(angle: s * 7, axis: simd_normalize(spin)); n.simdScale = V3(repeating: 1) }
        else { n.simdPosition = .zero; n.simdOrientation = simd_quatf(angle: 0, axis: V3(0, 1, 0)); n.simdScale = V3(repeating: smooth(1.9, 2.25, s)) }
    }

    func update(_ time: Float, dt: Float) {
        for i in targets.indices {
            targets[i].since += dt
            let t = targets[i], y = yard.targets[i], s = t.since, fade = exp(-s * 1.6)
            t.node.simdPosition = y.at(time)
            // Things on ropes lean with the rope
            if case .swing(let rope, let wide, let rate, let side) = y.motion { _ = rope; t.node.simdOrientation = simd_quatf(angle: wide * sin(time * rate), axis: simd_cross(V3(0, 1, 0), side) * -1) * facing }
            switch y.kind {
            case .bell: t.moving.simdOrientation = simd_quatf(angle: sin(s * 9) * 0.7 * fade, axis: V3(1, 0, 0))
            case .gong: t.moving.simdOrientation = simd_quatf(angle: sin(s * 8) * 0.55 * fade, axis: V3(1, 0, 0))
            case .duck: t.node.simdPosition.y += 0.04 * sin(time * 1.9) - sin(min(s * 4, .pi)) * 0.4; t.node.simdOrientation = simd_quatf(angle: cos(time * 0.55) > 0 ? -.pi / 2 : .pi / 2, axis: V3(0, 1, 0)) * simd_quatf(angle: sin(s * 11) * 0.5 * fade + sin(time * 1.3) * 0.05, axis: V3(0, 0, 1))
            case .horn: t.moving.simdScale = V3(repeating: 1 + 0.25 * fade * abs(sin(s * 24)))
            case .pinwheel, .wheel: t.moving.simdOrientation *= simd_quatf(angle: ((y.kind == .wheel ? 0 : 0.5) + 22 * exp(-s * 0.8)) * dt, axis: V3(0, 0, 1))
            case .weathercock: t.moving.simdOrientation = simd_quatf(angle: 0.25 * sin(time * 0.7) + 24 * (1 - exp(-s * 1.1)) * (s < 50 ? 1 : 0), axis: V3(0, 1, 0))
            case .gopher, .frog: let q = sin(min(s * 7, .pi)) * 0.35; t.moving.simdScale = V3(1 + q * 0.6, 1 - q, 1 + q * 0.6); t.moving.simdOrientation = simd_quatf(angle: sin(s * 18) * 0.3 * fade, axis: V3(0, 0, 1))
            case .golfBall: tossed(t.moving, s, spin: V3(1, 0.2, 0))
            case .iceCream: tossed(t.moving, s, spin: V3(1, 0, 0.5))
            case .hat: tossed(t.moving, s, spin: V3(1, 0.4, 0.3))
            case .fish: t.moving.simdOrientation = simd_quatf(angle: 0.3 * sin(time * 0.8) + 14 * (1 - exp(-s * 1.3)) * (s < 50 ? 1 : 0), axis: V3(0, 1, 0)) * simd_quatf(angle: sin(s * 16) * 0.35 * fade, axis: V3(1, 0, 0))
            case .crab: let up = sin(min(s * 5, .pi)); t.moving.simdPosition = V3(0, up * 0.6 + 0.02 * abs(sin(time * 13)), 0); t.moving.simdOrientation = simd_quatf(angle: sin(time * 13) * 0.05 + sin(s * 20) * 0.35 * fade, axis: V3(0, 0, 1))
            case .lamp: t.node.childNode(withName: "lit", recursively: false)?.isHidden = !(s < 3 && (s > 0.35 || Int(s * 24) % 2 == 0)); t.moving.simdOrientation = simd_quatf(angle: sin(s * 10) * 0.2 * fade, axis: V3(1, 0, 0))
            case .gull: t.moving.simdOrientation = simd_quatf(angle: s < 2 ? min(1.45, 6 * s * s) : 1.45 * (1 - smooth(2, 2.4, s)), axis: V3(1, 0, 0))
            case .clock:
                t.moving.simdOrientation = simd_quatf(angle: sin(s * 13) * 0.18 * fade, axis: V3(0, 0, 1))
                let run = s < 2.5 ? time - s : time; for c in t.moving.childNodes { if c.name == "minute" { c.simdOrientation = simd_quatf(angle: run * 0.5, axis: V3(0, 0, 1)) } else if c.name == "hour" { c.simdOrientation = simd_quatf(angle: run * 0.5 / 12 + 2, axis: V3(0, 0, 1)) } }
            case .pinata: t.moving.simdOrientation = simd_quatf(angle: 0.35 * sin(time * 0.9) + 16 * (1 - exp(-s * 1.2)) * (s < 50 ? 1 : 0), axis: V3(0, 1, 0)); t.moving.simdScale = V3(repeating: 1 + 0.3 * fade * abs(sin(s * 14)))
            case .train:
                let d = y.at(time + 0.02) - y.at(time); t.node.simdOrientation = simd_quatf(angle: yawPitch(d).yaw, axis: V3(0, 1, 0)); t.moving.simdPosition = V3(0, sin(min(s * 6, .pi)) * 0.45, 0); t.moving.simdOrientation = simd_quatf(angle: sin(s * 15) * 0.4 * fade + sin(time * 9) * 0.015, axis: V3(0, 0, 1))
            case .cans:
                for (k, c) in t.moving.childNodes.enumerated() {
                    let home = V3([-0.27, 0, 0.27, -0.135, 0.135, 0][k], [-0.5, -0.5, -0.5, -0.14, -0.14, 0.22][k], 0), f = Float(k)
                    if s < 1.9 { c.simdPosition = home + V3(sin(f * 2.4) * 1.6 * s, (1.5 + f * 0.35) * s - 5 * s * s, (0.8 + f * 0.25) * s); c.simdOrientation = simd_quatf(angle: s * (5 + f), axis: simd_normalize(V3(1, 0.3, f * 0.4 - 1))) }
                    else { c.simdPosition = home; c.simdOrientation = simd_quatf(angle: 0, axis: V3(0, 1, 0)) }
                }
            }
        }
        for i in gates.indices {
            gates[i].since += dt
            let g = yard.gates[i], n = gates[i].node, s = gates[i].since
            n.simdPosition = g.at(time)
            if case .swing(_, let wide, let rate, let side) = g.motion { n.simdOrientation = simd_quatf(angle: wide * sin(time * rate), axis: simd_cross(V3(0, 1, 0), side) * -1) }
            if let b = n.childNode(withName: "balloon", recursively: false) { b.simdScale = V3(repeating: s < 1.2 ? 0.001 : smooth(1.2, 2.6, s)); b.simdOrientation = simd_quatf(angle: 0.05 * sin(time * 1.1), axis: V3(0, 0, 1)) }
        }
        let w = yard.wind, blowing = simd_length(w) > 0.1, along = safeNormalize(w, V3(1, 0, 0)), deep = safeNormalize(flat(yard.centre - yard.start))
        for (i, n) in streamers.enumerated() {
            n.isHidden = !blowing; guard blowing else { continue }
            let f = Float(i), far = (f * 7.31 + time * (3.6 + sin(f) * 0.7)).truncatingRemainder(dividingBy: 26) - 13
            n.simdPosition = yard.start + deep * (3 + (f * 3.77).truncatingRemainder(dividingBy: 15)) + along * far + V3(0, 1 + (f * 1.37).truncatingRemainder(dividingBy: 3.6) + 0.25 * sin(time * 2 + f), 0)
            n.simdOrientation = simd_quatf(angle: time * 3 + f, axis: simd_normalize(V3(sin(f), 0.6, cos(f))))
        }
    }
}
