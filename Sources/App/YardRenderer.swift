import SceneKit
import simd

/// Draws the Call Your Shot yard: props, targets that react when hit, and the dotted aim line.
final class YardRenderer {
    let root = SCNNode()
    private let game: CallShot
    private var targets: [(node: SCNNode, moving: SCNNode, since: Float)] = []
    private var dots: [SCNNode] = [], rings: [SCNNode] = []
    private let spotRing = SCNNode(), ghost = SCNNode()
    private var ghostOf: V3?
    private static func ink(_ c: Int, _ a: CGFloat = 1) -> SCNMaterial { Materials.flatGlow(RGB(c).ui, alpha: a) }
    private let ready = ink(0x7CF24A), idle = ink(0xFFFFFF, 0.8), live = ink(0xFFD23F)

    init(_ g: CallShot) {
        game = g
        for f in Finish.allCases {
            let m = Mesh(); for p in g.yard.prims where p.finish == f { m.append(p) }
            if !m.isEmpty { root.addChildNode(SCNNode(geometry: m.geometry(Materials.of(f)))) }
        }
        lettering("MARLOW POINT", V3(21.5, 3.0, 140.9), 1.25); lettering("SUMMER GAMES", V3(21.5, 1.5, 140.9), 0.95)
        for t in g.yard.targets { let (n, k) = Self.build(t); root.addChildNode(n); targets.append((n, k, 99)) }
        let s = SCNSphere(radius: 1); s.segmentCount = 10; s.materials = [idle]
        for _ in 0..<90 { let n = SCNNode(geometry: s); n.castsShadow = false; n.isHidden = true; dots.append(n); root.addChildNode(n) }
        let r = SCNTorus(ringRadius: 1, pipeRadius: 0.14); r.ringSegmentCount = 24; r.pipeSegmentCount = 6; r.materials = [live]
        for _ in 0..<4 { let n = SCNNode(geometry: r); n.castsShadow = false; n.isHidden = true; rings.append(n); root.addChildNode(n) }
        let c = SCNTorus(ringRadius: 0.55, pipeRadius: 0.035); c.ringSegmentCount = 36; c.materials = [live]; spotRing.geometry = c; spotRing.castsShadow = false; root.addChildNode(spotRing)
        // Hoop
        for gate in g.yard.gates where gate.ring > 0 {
            let h = Mesh(), c = (gate.lo + gate.hi) / 2, R = gate.ring + 0.1
            for i in 0..<24 { let a = Float(i) / 24 * 2 * .pi, b = Float(i + 1) / 24 * 2 * .pi; h.capsule(c + V3(cos(a) * R, sin(a) * R, 0), c + V3(cos(b) * R, sin(b) * R, 0), 0.1, (i / 3) % 2 == 0 ? RGB(0xE63946) : RGB(0xF7F3EA), seg: 10) }
            h.capsule(c + V3(0, R, 0), V3(c.x, 3.2, c.z), 0.02, RGB(0xD8C9A3), seg: 5)
            root.addChildNode(SCNNode(geometry: h.geometry(Materials.gloss)))
        }
    }
    private func lettering(_ s: String, _ p: V3, _ size: CGFloat) {
        let t = SCNText(string: s, extrusionDepth: 0.06), base = UIFont.systemFont(ofSize: size, weight: .black)
        t.font = base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? base; t.flatness = 0.05
        let m = SCNMaterial(); m.lightingModel = .physicallyBased; m.diffuse.contents = RGB(0xFFF6E3).ui; m.roughness.contents = 0.5; t.materials = [m]
        m.shaderModifiers = [.surface: Forge.arguments + "#pragma body\nconstexpr sampler ds(filter::linear, mip_filter::linear, address::repeat); _surface.roughness *= 0.7 + 0.5 * detail.sample(ds, _surface.position.xy * 0.7, 0).b;"]; Forge.dress(m, layer: 0)
        let n = SCNNode(geometry: t), b = t.boundingBox
        n.simdPivot.columns.3 = SIMD4((b.min.x + b.max.x) / 2, (b.min.y + b.max.y) / 2, 0, 1)
        n.simdPosition = p; n.simdOrientation = simd_quatf(angle: .pi, axis: V3(0, 1, 0)); root.addChildNode(n)
    }

    private static func build(_ t: YardTarget) -> (SCNNode, SCNNode) {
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
        }
        k.addChildNode(SCNNode(geometry: m.geometry(mat)))
        return (n, k)
    }
    func struck(_ i: Int) { targets[i].since = 0 }
    var movers: [Mover] { targets.enumerated().map { i, t in let r = game.yard.targets[i].radius + 0.15; return Mover(t.moving, .zero, V3(repeating: r)) } }

    func update(_ m: Match, dt: Float, camera: V3) {
        for i in targets.indices {
            targets[i].since += dt
            let t = targets[i], y = game.yard.targets[i], s = t.since, fade = exp(-s * 1.6)
            t.node.simdPosition = y.at(m.time)
            switch y.kind {
            case .bell: t.moving.simdOrientation = simd_quatf(angle: sin(s * 9) * 0.7 * fade, axis: V3(1, 0, 0))
            case .duck: t.node.simdPosition.y -= sin(min(s * 4, .pi)) * 0.4; t.node.simdOrientation = simd_quatf(angle: cos(m.time * 0.55) > 0 ? -.pi / 2 : .pi / 2, axis: V3(0, 1, 0)) * simd_quatf(angle: sin(s * 11) * 0.5 * fade + sin(m.time * 1.3) * 0.05, axis: V3(0, 0, 1))
            case .horn: t.moving.simdScale = V3(repeating: 1 + 0.25 * fade * abs(sin(s * 24)))
            case .pinwheel: t.moving.simdOrientation *= simd_quatf(angle: (0.5 + 22 * exp(-s * 0.8)) * dt, axis: V3(0, 0, 1))
            case .cans:
                // Tumble, then a stagehand puts them back
                for (k, c) in t.moving.childNodes.enumerated() {
                    let home = V3([-0.27, 0, 0.27, -0.135, 0.135, 0][k], [-0.5, -0.5, -0.5, -0.14, -0.14, 0.22][k], 0), f = Float(k)
                    if s < 1.9 { c.simdPosition = home + V3(sin(f * 2.4) * 1.6 * s, (1.5 + f * 0.35) * s - 5 * s * s, (0.8 + f * 0.25) * s); c.simdOrientation = simd_quatf(angle: s * (5 + f), axis: simd_normalize(V3(1, 0.3, f * 0.4 - 1))) }
                    else { c.simdPosition = home; c.simdOrientation = simd_quatf(angle: 0, axis: V3(0, 1, 0)) }
                }
            }
        }
        spotRing.isHidden = game.call == nil || game.phase == .over
        if let c = game.call { spotRing.simdPosition = c.spot + V3(0, 0.04, 0) }
        line(m, camera)
        // A matcher sees the called path for a moment, then has to remember it
        if let c = game.call, ghostOf != c.path.last {
            ghostOf = c.path.last
            let g = Mesh(); for i in stride(from: 1, to: c.path.count, by: 1) { g.capsule(c.path[i - 1], c.path[i], 0.03, RGB(0xF25F9C), seg: 6) }
            ghost.geometry = g.geometry(Materials.flatGlow(RGB(0xF25F9C).ui, alpha: 0.85)); ghost.castsShadow = false
            if ghost.parent == nil { root.addChildNode(ghost) }
        }
        ghost.opacity = CGFloat(m.player.bot == nil ? game.glimpse : 0); ghost.isHidden = ghost.opacity < 0.01
    }

    /// Planning shows the whole path. When it counts you see it only as far as the first thing it touches.
    private func line(_ m: Match, _ camera: V3) {
        var n = 0, r = 0
        defer { for i in n..<dots.count { dots[i].isHidden = true }; for i in r..<rings.count { rings[i].isHidden = true } }
        let planning = game.phase == .plan, bot = m.player.bot != nil
        guard !bot, planning || game.phase == .attempt, let t = game.preview, t.points.count > 2, planning || game.rules.line != .off else { return }
        let whole = planning || game.rules.line == .long
        let last = whole ? t.points.count - 1 : t.bounces.first ?? t.points.count - 1, reach: Float = whole ? 200 : 11
        dots[0].geometry?.materials = [planning ? (game.problem == nil ? ready : idle) : live]
        var walked: Float = 0, next: Float = 1.3, i = 1
        while i <= last && n < dots.count && walked < reach {
            let a = t.points[i - 1], b = t.points[i], d = simd_length(b - a)
            while next <= walked + d && n < dots.count && next < reach {
                let p = a + (b - a) * ((next - walked) / max(d, 1e-4)), node = dots[n]
                node.isHidden = false; node.simdPosition = p; node.simdScale = V3(repeating: clampf(simd_length(p - camera) * 0.0062, 0.022, 0.16))
                n += 1; next += 0.62
            }
            walked += d; i += 1
        }
        for b in t.bounces.prefix(whole ? 4 : 1) where b <= last && walked < reach + 1 {
            let node = rings[r], p = t.points[b]; node.isHidden = false; node.simdPosition = p
            // Lie flat against whatever it bounced off
            let into = safeNormalize(p - t.points[max(0, b - 1)]), out = b + 1 < t.points.count ? safeNormalize(t.points[b + 1] - p) : -into
            node.simdOrientation = simd_quatf(from: V3(0, 1, 0), to: safeNormalize(out - into, V3(0, 1, 0))); node.simdScale = V3(repeating: clampf(simd_length(p - camera) * 0.013, 0.08, 0.3)); r += 1
        }
    }
}
