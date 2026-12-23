import SceneKit
import simd

/// Draws the Call Your Shot yard: props, targets that react when hit, and the dotted aim line.
final class YardRenderer {
    let root = SCNNode()
    private let game: CallShot
    private let sets: [YardSet]
    private var shown = -1
    private var here: YardSet { sets[game.stop] }
    private var dots: [SCNNode] = [], rings: [SCNNode] = []
    private let spotRing = SCNNode(), ghost = SCNNode()
    private var ghostOf: V3?
    private static func ink(_ c: Int, _ a: CGFloat = 1) -> SCNMaterial { Materials.flatGlow(RGB(c).ui, alpha: a) }
    private let ready = ink(0x7CF24A), idle = ink(0xFFFFFF, 0.8), live = ink(0xFFD23F)

    init(_ g: CallShot) {
        game = g; sets = g.yards.map(YardSet.init)
        for v in sets { v.root.isHidden = true; root.addChildNode(v.root) }
        let s = SCNSphere(radius: 1); s.segmentCount = 10; s.materials = [idle]
        for _ in 0..<140 { let n = SCNNode(geometry: s); n.castsShadow = false; n.isHidden = true; dots.append(n); root.addChildNode(n) }
        let r = SCNTorus(ringRadius: 1, pipeRadius: 0.14); r.ringSegmentCount = 24; r.pipeSegmentCount = 6; r.materials = [live]
        for _ in 0..<6 { let n = SCNNode(geometry: r); n.castsShadow = false; n.isHidden = true; rings.append(n); root.addChildNode(n) }
        let c = SCNTorus(ringRadius: 0.55, pipeRadius: 0.035); c.ringSegmentCount = 36; c.materials = [live]; spotRing.geometry = c; spotRing.castsShadow = false; root.addChildNode(spotRing)
    }
    func struck(_ i: Int) { here.struck(i) }
    func popped(_ i: Int) { here.popped(i) }
    var movers: [Mover] { here.movers }

    func update(_ m: Match, dt: Float, camera: V3, ease: MatchRenderer.Ease?) {
        if shown != game.stop { shown = game.stop; for (i, v) in sets.enumerated() { v.root.isHidden = i != shown }; ghostOf = nil; ghost.geometry = nil }
        here.update(m.time, dt: dt)
        spotRing.isHidden = game.call == nil || game.phase == .over
        if let c = game.call { spotRing.simdPosition = c.spot + V3(0, 0.04, 0) }
        line(m, camera, ease)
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
    private func line(_ m: Match, _ camera: V3, _ ease: MatchRenderer.Ease?) {
        var n = 0, r = 0
        defer { for i in n..<dots.count { dots[i].isHidden = true }; for i in r..<rings.count { rings[i].isHidden = true } }
        let planning = game.phase == .plan, bot = m.player.bot != nil
        guard !bot, planning || game.phase == .attempt, let t = game.preview, t.points.count > 2, planning || game.line != .off else { return }
        let whole = planning || game.line == .long
        let last = whole ? t.points.count - 1 : t.bounces.first ?? t.points.count - 1, reach: Float = whole ? 200 : 11
        dots[0].geometry?.materials = [planning ? (game.problem == nil ? ready : idle) : live]
        // Leaves the barrel you see, along the same path the foam will be drawn on
        func at(_ i: Int) -> V3 { ease.map { t.points[i] + $0.at(Float(i) * Match.dt) } ?? t.points[i] }
        var walked: Float = 0, next: Float = 0.12, i = 1
        while i <= last && n < dots.count && walked < reach {
            let a = at(i - 1), b = at(i), d = simd_length(b - a)
            while next <= walked + d && n < dots.count && next < reach {
                let p = a + (b - a) * ((next - walked) / max(d, 1e-4)), node = dots[n]
                node.isHidden = false; node.simdPosition = p; node.simdScale = V3(repeating: clampf(simd_length(p - camera) * 0.0062, 0.006, 0.16))
                n += 1; next += min(0.62, 0.1 + next * 0.22)      // close together at the barrel
            }
            walked += d; i += 1
        }
        for b in t.bounces.prefix(whole ? 6 : 1) where b <= last && walked < reach + 1 {
            let node = rings[r], p = t.points[b]; node.isHidden = false; node.simdPosition = p
            // Lie flat against whatever it bounced off
            let into = safeNormalize(p - t.points[max(0, b - 1)]), out = b + 1 < t.points.count ? safeNormalize(t.points[b + 1] - p) : -into
            node.simdOrientation = simd_quatf(from: V3(0, 1, 0), to: safeNormalize(out - into, V3(0, 1, 0))); node.simdScale = V3(repeating: clampf(simd_length(p - camera) * 0.013, 0.08, 0.3)); r += 1
        }
    }
}
