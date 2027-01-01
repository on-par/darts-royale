import SceneKit
import simd

/// How the person on the other device looks, as sent across.
struct Rival: Codable {
    var outfit = Outfit(), paint = Paint()
    init(outfit: Outfit, paint: Paint) { self.outfit = outfit; self.paint = paint }
    /// Colours and patterns are only trusted if this build knows them.
    init(_ d: Data) {
        guard let r = try? JSONDecoder().decode(Rival.self, from: d) else { return }
        outfit = r.outfit; var p = r.paint
        if !Paint.patterns.indices.contains(p.pattern) { p.pattern = 0 }; if !Paint.finishes.indices.contains(p.finish) { p.finish = 0 }
        p.body &= 0xFFFFFF; p.accent &= 0xFFFFFF; p.trim &= 0xFFFFFF; paint = p
    }
    var data: Data { (try? JSONEncoder().encode(self)) ?? Data() }
}

/// Mirrors the simulation into the scene: contenders, foam in flight, loot, the Soak and effects.
final class MatchRenderer {
    let match: Match
    let root = SCNNode()
    private var chars: [Int: CharacterNode] = [:]
    private var pickups: [Int: SCNNode] = [:], chests: [Int: SCNNode] = [:], forts: [Int: SCNNode] = [:]
    private var shots: [Int: SCNNode] = [:], shotPool: [String: [SCNNode]] = [:]
    private var stuck: [SCNNode] = [], stuckIndex = 0
    private var targets: [SCNNode] = [], turret: SCNNode?
    private let soakNode = SCNNode(), nextRing = SCNNode()
    private(set) var barge: BargeModel?
    private let ribbon = SCNNode()
    private var yard: YardRenderer?
    func struck(_ i: Int) { yard?.struck(i) }
    func popped(_ i: Int) { yard?.popped(i) }
    private var fx: [(node: SCNNode, life: Float, total: Float, vel: V3, grow: Float, spin: Float)] = []
    private var ribbonTrace: [Int: [V3]] = [:]
    var hidePlayer = false
    var showRibbon = true
    let paint: Paint, outfit: Outfit, rival: Rival?
    private var frame = 0, lastCamera = V3.zero

    init(_ m: Match, paint: Paint, outfit: Outfit, rival: Rival? = nil) {
        match = m; self.rival = rival; self.paint = paint; self.outfit = outfit
        for c in m.contenders { addCharacter(c) }
        buildSoak(); buildTargets()
        if let g = m.call { let y = YardRenderer(g); yard = y; root.addChildNode(y.root) }
        if m.mode.isRoyale { let b = BargeModel { $0.id == 0 ? outfit : Outfit.rival($0.outfit) }; barge = b; root.addChildNode(b.node) }
        root.addChildNode(ribbon)
        for (i, v) in m.map.vending.enumerated() where m.mode != .range { root.addChildNode(Self.vending(v, i)) }
    }
    /// The owner's look, their friend's, or somebody made up.
    private func outfit(_ c: Contender) -> Outfit { c.id == match.seat ? outfit : rival?.outfit ?? Outfit.rival(c.outfit) }
    private func paint(_ c: Contender) -> Paint? { c.blaster.tier > 3 ? nil : c.id == match.seat ? paint : rival?.paint }
    func relation(_ c: Contender) -> Relation { c.id == match.seat ? .own : c.team == match.owner.team ? .friend : .enemy }
    private func addCharacter(_ c: Contender) {
        let n = CharacterNode(outfit: outfit(c), relation: relation(c))
        chars[c.id] = n; root.addChildNode(n.root)
    }

    // MARK: Per frame

    func update(dt: Float, alpha: Float, camera: V3) {
        frame += 1; lastCamera = camera
        for c in match.contenders {
            if chars[c.id] == nil { addCharacter(c) }
            let n = chars[c.id]!
            n.setBlaster(c.blaster, paint: paint(c))
            n.update(c, dt: dt, alpha: alpha, distance: simd_length(c.pos - camera))
            if c.id == match.me && hidePlayer { n.root.isHidden = true }
            if simd_length_squared(c.pos - camera) > 170 * 170 && c.life != .aboard { n.root.isHidden = true }
        }
        if chars.count > match.contenders.count { for k in chars.keys where !match.contenders.contains(where: { $0.id == k }) { chars[k]?.root.removeFromParentNode(); chars[k] = nil } }
        updateShots(alpha)
        if frame % 4 == 0 { updatePickups(camera) }
        for (_, n) in pickups where !n.isHidden { n.simdOrientation = simd_quatf(angle: match.time * 0.9 + n.simdPosition.x, axis: V3(0, 1, 0)) }
        updateChests(); updateForts(); updateSoak(); updateTargets(); updateFX(dt)
        let me = match.player, tip = barrelTip(me)
        reach = tip.map { $0 - me.muzzle + me.pos - lerp3(me.prevPos, me.pos, alpha) }
        var ease: Ease?
        if let p = match.call?.preview?.points.first, let tip { ease = Ease(offset: tip - p, time: easeTime(0)) }
        yard?.update(match, dt: dt, camera: camera, ease: ease)
        if let b = barge { if match.barge.t < 1.19 { b.update(match, alpha: alpha, dt: dt) } else { b.node.removeFromParentNode(); barge = nil } }
    }
    /// Somebody left through a cannon.
    func launched(_ id: Int) {
        guard let c = match.contenders.first(where: { $0.id == id }) else { return }
        barge?.fired(c.cannon)
        let out = match.bargeTurn(Cannon.aim(c.cannon))
        for i in 0..<5 { let k = Float(i); spawn(Self.puffGeo, c.pos + out * (k * 0.35 - 0.3), life: 0.34 + k * 0.05, vel: out * (1.5 + k * 1.1) + V3(sin(k * 2.4 + c.pos.x), cos(k * 1.9), cos(k * 2.4)) * 1.3, scale: 0.35, grow: 1.7) }
        if simd_length_squared(c.pos - lastCamera) < 80 * 80 { confetti(c.pos, id == 0 ? 26 : 8, speed: 6) }
    }
    /// Everything that needs its own motion in the temporal and blur passes.
    var movers: [Mover] {
        var m = chars.values.filter { !$0.root.isHidden }.map(\.mover)
        m += shots.values.map { Mover($0, .zero, V3(0.17, 0.17, 0.3)) }; m += targets.map { Mover($0, V3(0, 0.1, 0), V3(0.8, 0.9, 0.3)) }
        if let b = barge { m.append(Mover(b.node, .zero, V3(16, 22, 24))) }
        return m + (yard?.movers ?? [])
    }
    func character(_ id: Int) -> CharacterNode? { chars[id] }
    /// Which of the six people someone is, for their voice.
    func person(_ id: Int) -> Int { match.contenders.first { $0.id == id }.flatMap { outfit($0).person } ?? 0 }

    // MARK: Foam

    private static func foam(_ f: Family) -> SCNNode {
        let m = Mesh(), tip = RGB(0xFF7A2F); m.made([(tip, .foam)])
        /// A soft tip pointing down the barrel: a collar, a dome, and the dimple of a suction cup.
        func head(_ z: Float, _ r: Float, _ c: RGB, seg: Int) {
            m.at(float4x4(translation: V3(0, 0, z)) * float4x4(simd_quatf(angle: -.pi / 2, axis: V3(1, 0, 0)))) { m.lathe(.zero, [V2(r * 0.74, -r * 0.25), V2(r * 0.94, 0), V2(r, r * 0.5), V2(r * 0.9, r * 1.1), V2(r * 0.64, r * 1.5), V2(r * 0.34, r * 1.62), V2(0, r * 1.5)], c, seg: seg, smooth: true) }
        }
        switch f {
        case .dart:
            m.tube(V3(0, 0, 0.02), r: 0.022, len: 0.16, RGB(0x2F9BFF), seg: 12, bevel: 0.004); m.tube(V3(0, 0, 0.094), r: 0.0245, len: 0.01, RGB(0x1F78D1), seg: 12, bevel: 0.002); m.tube(V3(0, 0, 0.1005), r: 0.012, len: 0.002, RGB(0x15171B), seg: 8, bevel: 0)
            head(-0.058, 0.03, tip, seg: 12)
        case .jumbo:
            m.tube(V3(0, 0, 0.04), r: 0.052, len: 0.3, RGB(0xE63946), seg: 16, bevel: 0.008); for z in [-0.04, 0.1] as [Float] { m.tube(V3(0, 0, z), r: 0.054, len: 0.014, RGB(0xF7F3EA), seg: 16, bevel: 0.003) }
            head(-0.108, 0.064, RGB(0xFFD166), seg: 16); for i in 0..<3 { let a = Float(i) * 2.09; m.box(V3(cos(a) * 0.06, sin(a) * 0.06, 0.15), V3(0.05, 0.05, 0.08), RGB(0xFFD166), bevel: 0.012) }
        case .ball:
            m.sphere(.zero, V3(repeating: 0.13), RGB(0xFFE14D), seg: 16, rings: 10); m.torus(.zero, R: 0.0635, r: 0.0035, axis: 1, RGB(0xE0B92C), seg: 16, pipe: 4)       // the seam where its two halves were moulded
        case .disc:
            m.cylinder(.zero, r: 0.13, h: 0.035, RGB(0x7CF24A), seg: 24, bevel: 0.012); m.cylinder(V3(0, 0.004, 0), r: 0.075, h: 0.036, RGB(0xF7F3EA), seg: 20, bevel: 0.004); m.torus(V3(0, 0.014, 0), R: 0.104, r: 0.006, axis: 1, RGB(0x5FD531), seg: 24, pipe: 4)
        case .rocket:
            m.tube(V3(0, 0, 0.08), r: 0.075, len: 0.42, RGB(0xFF7A2F), seg: 18, bevel: 0.01); for z in [-0.06, 0.2] as [Float] { m.tube(V3(0, 0, z), r: 0.078, len: 0.022, RGB(0xF7F3EA), seg: 18, bevel: 0.004) }
            m.sphere(V3(0, 0, -0.14), V3(0.17, 0.17, 0.22), RGB(0xF7F3EA), seg: 18, rings: 11); for i in 0..<4 { let a = Float(i) * .pi / 2; m.box(V3(cos(a) * 0.1, sin(a) * 0.1, 0.24), V3(abs(cos(a)) * 0.12 + 0.02, abs(sin(a)) * 0.12 + 0.02, 0.12), RGB(0x24C8DB), bevel: 0.008) }
        }
        let n = SCNNode(geometry: m.geometry(Materials.matte)); return n
    }
    private static let foamProto: [SCNNode] = Family.allCases.map(foam)
    private static func trailGeo(_ r: Relation) -> SCNGeometry {
        let g = SCNCone(topRadius: 0.0, bottomRadius: 0.045, height: 1); g.radialSegmentCount = 7
        g.materials = [Materials.flatGlow(RGB(r.hex).ui, alpha: 0.55, doubleSided: false)]; g.firstMaterial!.writesToDepthBuffer = false
        return g
    }
    private static let trails: [SCNGeometry] = [Relation.own, .friend, .enemy].map(trailGeo)
    private static let sockNode: SCNNode = { let m = Mesh(); m.capsule(V3(-0.06, 0, 0), V3(0.07, 0, 0), 0.085, RGB(0xF7F3EA), seg: 14); for i in 0..<3 { m.cylinder(V3(0.02 + Float(i) * 0.03, 0, 0), r: 0.092, h: 0.02, RGB(0xE63946)) }; return SCNNode(geometry: m.geometry(Materials.matte)) }()
    private static let burstNode: SCNNode = { let m = Mesh(); m.sphere(.zero, V3(repeating: 0.24), RGB(0xD65DB1), seg: 18, rings: 11); for i in 0..<8 { let a = Float(i) * 0.785; m.sphere(V3(cos(a) * 0.1, sin(Float(i)) * 0.06, sin(a) * 0.1), V3(repeating: 0.07), RGB(0xFFE14D), seg: 7, rings: 5) }; return SCNNode(geometry: m.geometry(Materials.gloss)) }()

    private func key(_ p: Projectile) -> String { p.gadget == .sock ? "sock" : p.gadget == .burst ? "burst" : "f\(p.family.rawValue)" }
    /// The simulation fires from your shoulder in every view. Foam, and the aim line, are drawn leaving the barrel you see and eased onto the real path before it reaches anything.
    struct Ease {
        var offset: V3, time: Float
        private func u(_ age: Float) -> Float { clampf(age / time, 0, 1) }
        func at(_ age: Float) -> V3 { let u = u(age); return offset * (1 - u * u * (3 - 2 * u)) }
        func velocity(_ age: Float) -> V3 { let u = u(age); return offset * (-6 * u * (1 - u) / time) }
    }
    /// First person: where the barrel in your hands ends. Otherwise it is read from the blaster your Contender holds.
    var barrel: V3?
    /// How far off the thing you aim at is.
    var range: Float = 14
    private var eased: [Int: Ease] = [:], reach: V3?     // from the simulated muzzle to the drawn one, as of the last frame: before any kick
    private func barrelTip(_ c: Contender) -> V3? {
        if let b = barrel { return b }
        guard c.life == .active, let n = chars[c.id], !n.root.isHidden, let b = n.blasterNode else { return nil }
        return b.simdConvertPosition(BlasterModel.muzzle(c.blaster), to: nil)
    }
    /// Seconds a shot takes to settle onto its real path: always done before the first thing it touches.
    private func easeTime(_ speed: Float) -> Float {
        guard let t = match.call?.preview, t.points.count > 1 else { return clampf(range * 0.7, 1, 9) / max(1, speed) }
        let first = Float(t.bounces.first ?? t.points.count - 1) * Match.dt, v = simd_length(t.points[1] - t.points[0]) / Match.dt
        return max(0.01, min(first * 0.85, 9 / max(1, v)))
    }
    private func updateShots(_ alpha: Float) {
        var live = Set<Int>()
        let myTeam = match.owner.team
        for p in match.projectiles {
            live.insert(p.id)
            var n = shots[p.id]
            if n == nil {
                let k = key(p)
                if let r = shotPool[k]?.popLast() { n = r; r.isHidden = false }
                else {
                    n = SCNNode(); n!.name = k
                    let proto = k == "sock" ? Self.sockNode : k == "burst" ? Self.burstNode : Self.foamProto[p.family.rawValue]
                    let c = proto.clone(); c.name = "foam"; n!.addChildNode(c)
                    let t = SCNNode(); t.name = "trail"; t.castsShadow = false; n!.addChildNode(t); root.addChildNode(n!)
                }
                n!.childNode(withName: "trail", recursively: false)!.geometry = Self.trails[p.owner == match.me ? 0 : p.team == myTeam ? 1 : 2]
                shots[p.id] = n
                if let r = reach, p.owner == match.me, p.gadget == nil, p.age < 0.1 { eased[p.id] = Ease(offset: r + match.player.muzzle - p.origin, time: easeTime(simd_length(p.vel))) }
            }
            let node = n!, sp = simd_length(p.vel)
            var pos = lerp3(p.prev, p.pos, alpha), d = safeNormalize(p.vel), from = p.origin
            if let e = eased[p.id] {
                let age = max(0, p.age - (1 - alpha) * Match.dt)
                from += e.offset; pos += e.at(age); d = safeNormalize(p.vel + e.velocity(age), d)
            }
            node.simdPosition = pos
            node.simdOrientation = simd_quatf(from: V3(0, 0, -1), to: abs(d.z) > 0.9999 && d.z > 0 ? V3(0.001, 0, 0.9999) : d)
            let foam = node.childNode(withName: "foam", recursively: false)!
            switch p.family {
            case .disc: foam.simdOrientation = simd_quatf(angle: p.age * 25, axis: V3(0, 1, 0)) * simd_quatf(angle: 0.02, axis: V3(1, 0, 0))
            case .ball: foam.simdOrientation = simd_quatf(angle: p.age * 18, axis: V3(1, 0, 0))
            default: foam.simdOrientation = simd_quatf(angle: sin(p.age * 38) * 0.05, axis: V3(1, 0, 0)) * simd_quatf(angle: p.age * 9, axis: V3(0, 0, 1))
            }
            // Trail grows out of the muzzle so point-blank shots do not poke through the blaster
            let len = min(sp * 0.075, simd_length(pos - from)), t = node.childNode(withName: "trail", recursively: false)!
            t.isHidden = len < 0.1
            t.simdScale = V3(1, max(0.01, len), 1)
            t.simdPosition = V3(0, 0, len / 2 + 0.05); t.simdOrientation = simd_quatf(angle: .pi / 2, axis: V3(1, 0, 0))
            if (match.mode == .range || match.mode == .callShot) && p.owner == match.me && showRibbon && frame % 2 == 0 { ribbonTrace[p.id, default: [from]].append(pos) }
        }
        for (id, n) in shots where !live.contains(id) {
            n.isHidden = true; shots[id] = nil; eased[id] = nil; shotPool[n.name!, default: []].append(n)
            if let tr = ribbonTrace.removeValue(forKey: id), tr.count > 3 { drawRibbon(tr) }
        }
    }
    /// The arc trainer: your last shots hang in the air for a moment.
    private func drawRibbon(_ pts: [V3]) {
        let m = Mesh()
        for i in stride(from: 1, to: pts.count, by: 1) { m.capsule(pts[i - 1], pts[i], 0.014, RGB(0x35D0FF), seg: 5) }
        let n = SCNNode(geometry: m.geometry(Materials.flatGlow(RGB(0x35D0FF).ui, alpha: 0.6))); n.castsShadow = false
        ribbon.addChildNode(n)
        n.runAction(.sequence([.wait(duration: 1.2), .fadeOut(duration: 1.2), .removeFromParentNode()]))
        if ribbon.childNodes.count > 6 { ribbon.childNodes[0].removeFromParentNode() }
    }
    func stick(_ p: V3, _ n: V3, _ f: Family) {
        guard f == .dart || f == .jumbo else { return }
        let node = Self.foamProto[f.rawValue].clone()
        node.simdPosition = p + n * 0.05
        node.simdOrientation = simd_quatf(from: V3(0, 0, -1), to: safeNormalize(-n + V3(0.05, 0.1, 0.02)))
        if stuck.count < 48 { stuck.append(node) } else { stuck[stuckIndex % 48].removeFromParentNode(); stuck[stuckIndex % 48] = node; stuckIndex += 1 }
        root.addChildNode(node)
        node.runAction(.sequence([.wait(duration: 7), .fadeOut(duration: 0.6), .hide()]))
    }

    // MARK: Loot

    private static var pickupProto: [String: SCNNode] = [:]
    private static func ring(_ c: RGB, _ r: Float = 0.42) -> SCNNode {
        let g = SCNTorus(ringRadius: CGFloat(r), pipeRadius: 0.018); g.ringSegmentCount = 26; g.pipeSegmentCount = 6; g.materials = [Materials.flatGlow(c.ui)]
        let n = SCNNode(geometry: g); n.castsShadow = false; return n
    }
    private static func pickupNode(_ k: PickupKind) -> SCNNode {
        let key: String
        switch k {
        case .ammo(let f, let n): key = "a\(f.rawValue)-\(n > 5)-\(n == 1)"
        case .blaster(let b): key = "b\(b.spec)-\(b.tier)-\(b.mods.rawValue)"
        case .mod(let m): key = "m\(m.rawValue)"
        case .padding(let n): key = "p\(n)"
        case .snack(let s): key = "s\(s.rawValue)"
        case .gadget(let g, _): key = "g\(g.rawValue)"
        case .ticket: key = "t"
        }
        if let p = pickupProto[key] { return p.clone() }
        let n = SCNNode(), m = Mesh()
        switch k {
        case .ammo(let f, let count):
            if count > 5 {
                let c = [RGB(0x2F9BFF), RGB(0xE63946), RGB(0xFFC531), RGB(0x5FC93A), RGB(0xFF7A2F)][f.rawValue], white = RGB(0xF7F3EA)
                m.box(V3(0, 0.16, 0), V3(0.42, 0.22, 0.3), c, bevel: 0.03); m.box(V3(0, 0.17, 0), V3(0.44, 0.07, 0.32), white, bevel: 0.012); m.box(V3(0, 0.285, 0), V3(0.44, 0.035, 0.32), c.scaled(0.86), bevel: 0.012)       // a tub, its label, and a lid that overhangs
                for x in [-1, 1] as [Float] { m.torus(V3(x * 0.215, 0.2, 0), R: 0.05, r: 0.011, axis: 0, from: .pi, to: 2 * .pi, white, seg: 8, pipe: 5); for z in [-1, 1] as [Float] { m.cylinder(V3(x * 0.15, 0.03, z * 0.1), r: 0.03, h: 0.05, c.scaled(0.7), seg: 8) } }
                m.box(V3(0, 0.265, -0.158), V3(0.09, 0.07, 0.016), white, bevel: 0.006)
                for i in 0..<3 { let c = foamProto[f.rawValue].clone(); c.simdPosition = V3(Float(i - 1) * 0.12, 0.36, 0); c.simdOrientation = simd_quatf(angle: .pi / 2, axis: V3(1, 0, 0)); c.simdScale = V3(repeating: 0.9); n.addChildNode(c) }
            } else { for i in 0..<(count == 1 ? 1 : 3) { let c = foamProto[f.rawValue].clone(); c.simdPosition = V3(Float(i) * 0.09 - 0.05, 0.06, Float(i % 2) * 0.1); c.simdOrientation = simd_quatf(angle: Float(i) * 1.4, axis: V3(0, 1, 0)); c.simdScale = V3(repeating: 1.3); n.addChildNode(c) } }
        case .blaster(let b):
            let g = BlasterModel.node(b); g.simdPosition = V3(0, 0.62, 0.05); g.simdScale = V3(repeating: 1.35); g.simdOrientation = simd_quatf(angle: 0.25, axis: V3(1, 0, 0)); n.addChildNode(g)
            let c = TierColor.rgb(b.tier); let r = ring(c); r.simdPosition.y = 0.06; n.addChildNode(r)
            let beam = SCNCylinder(radius: 0.05, height: 1); beam.radialSegmentCount = 8; beam.materials = [Materials.flatGlow(c.ui, alpha: 0.35, add: true)]
            let bn = SCNNode(geometry: beam); let h: Float = [0.8, 1.6, 2.6, 4, 9][b.tier]; bn.simdScale = V3(1, h, 1); bn.simdPosition.y = h / 2; bn.castsShadow = false; n.addChildNode(bn)
        case .mod(let md):
            m.box(V3(0, 0.35, 0), V3(0.3, 0.3, 0.09), RGB(0x2B2F3A), bevel: 0.04); m.tube(V3(0, 0.35, 0), r: 0.09, len: 0.13, RGB(0xB06CFF), seg: 20, bevel: 0.012); for s in [-1, 1] as [Float] { m.torus(V3(0, 0.35, s * 0.05), R: 0.105, r: 0.008, axis: 2, RGB(0xF7F3EA), seg: 20, pipe: 5); for (x, y) in [(-1, -1), (1, -1), (-1, 1), (1, 1)] as [(Float, Float)] { m.sphere(V3(x * 0.115, 0.35 + y * 0.115, s * 0.046), V3(0.03, 0.03, 0.014), RGB(0xB9C2CC), seg: 8, rings: 4) } }
            m.box(V3(0, 0.35, 0), V3(md == .barrel ? 0.36 : 0.2, 0.05, 0.12), RGB(0xF7F3EA), bevel: 0.01); n.addChildNode({ let r = ring(RGB(0xB06CFF), 0.3); r.simdPosition.y = 0.06; return r }())
        case .padding(let amount):
            let c = [25: RGB(0x8ED1FC), 50: RGB(0x3FA7FF), 100: RGB(0xB06CFF)][amount] ?? RGB(0x8ED1FC)
            m.lathe(V3(0, 0.12, 0), [V2(0.15, 0), V2(0.19, 0.05), V2(0.22, 0.3), V2(0.2, 0.42), V2(0.13, 0.46)], c, seg: 20, sz: 0.65, smooth: true); for i in 0..<3 { m.box(V3(0, 0.22 + Float(i) * 0.1, -0.14), V3(0.26, 0.05, 0.03), RGB(0xF7F3EA), bevel: 0.012); m.box(V3(0.1, 0.22 + Float(i) * 0.1, -0.157), V3(0.04, 0.036, 0.012), RGB(0x2B2F3A), bevel: 0.004) }; for x in [-1, 1] as [Float] { m.torus(V3(x * 0.1, 0.57, 0), R: 0.05, r: 0.022, axis: 0, from: 0, to: .pi, c.scaled(0.86), seg: 8, pipe: 6) }
        case .snack(let s):
            switch s {
            case .juice: m.box(V3(0, 0.28, 0), V3(0.17, 0.26, 0.11), RGB(0xFF9F1C), bevel: 0.015); for z in [-1, 1] as [Float] { m.box(V3(0, 0.28, z * 0.056), V3(0.11, 0.12, 0.004), RGB(0x80B918), bevel: 0) }; m.box(V3(0, 0.416, 0), V3(0.17, 0.012, 0.02), RGB(0xE0890F), bevel: 0.004); m.capsule(V3(0.04, 0.4, 0), V3(0.05, 0.5, 0), 0.01, RGB(0xF7F3EA), seg: 8); m.capsule(V3(0.05, 0.5, 0), V3(0.085, 0.53, 0), 0.01, RGB(0xE63946), seg: 8)
            case .sandwich: for (y, c, h) in [(0.2, RGB(0xE0B071), 0.05), (0.24, RGB(0x80B918), 0.02), (0.27, RGB(0xE63946), 0.025), (0.3, RGB(0xFFD166), 0.02), (0.34, RGB(0xE0B071), 0.05)] as [(Float, RGB, Float)] { m.box(V3(0, y, 0), V3(0.3, h, 0.28), c, bevel: 0.015) }
            case .pop: m.capsule(V3(0, 0.3, 0), V3(0, 0.46, 0), 0.075, RGB(0xF25F9C), seg: 16); m.capsule(V3(0, 0.42, 0), V3(0, 0.47, 0), 0.077, RGB(0x4CC9F0), seg: 16); m.capsule(V3(0, 0.345, 0), V3(0, 0.36, 0), 0.0765, RGB(0xFFE14D), seg: 16); m.box(V3(0, 0.17, 0), V3(0.035, 0.16, 0.012), RGB(0xE0B071), bevel: 0.005)
            }
        case .gadget(let g, _):
            switch g {
            case .burst: let c = burstNode.clone(); c.simdPosition.y = 0.3; c.simdScale = V3(repeating: 1.3); n.addChildNode(c)
            case .sock: let c = sockNode.clone(); c.simdPosition.y = 0.3; c.simdScale = V3(repeating: 1.5); n.addChildNode(c)
            case .fort: m.box(V3(0, 0.28, 0), V3(0.34, 0.26, 0.2), RGB(0xE63946), bevel: 0.05); m.box(V3(0, 0.28, 0), V3(0.36, 0.07, 0.22), RGB(0xFFD166), bevel: 0.02); m.torus(V3(0, 0.41, 0), R: 0.06, r: 0.012, axis: 2, from: 0, to: .pi, RGB(0x2D7DD2), seg: 10, pipe: 5); m.cylinder(V3(0.13, 0.42, 0), r: 0.022, h: 0.03, RGB(0xF7F3EA), seg: 10, bevel: 0.004)
            case .vacuum: m.sphere(V3(0, 0.26, 0.05), V3(0.26, 0.22, 0.3), RGB(0x2A9D8F), seg: 20, rings: 12); m.tube(V3(0, 0.3, -0.18), r: 0.05, len: 0.2, RGB(0xF7F3EA), seg: 16, hollow: 0.035); m.bands(V3(0, 0.3, 0), r: 0.054, from: -0.25, to: -0.13, count: 4, width: 0.012, RGB(0x2B2F3A), seg: 16); m.torus(V3(0, 0.37, 0.07), R: 0.05, r: 0.012, axis: 0, from: 0, to: .pi, RGB(0x2B2F3A), seg: 10, pipe: 5); for x in [-1, 1] as [Float] { m.stud(V3(x * 0.12, 0.2, 0.09), side: x, [V2(0.05, 0), V2(0.05, 0.02), V2(0.03, 0.028), V2(0, 0.028)], RGB(0x2B2F3A), seg: 12) }
            }
        case .ticket: m.box(V3(0, 0.3, 0), V3(0.3, 0.16, 0.02), RGB(0xFFD166), bevel: 0.006); m.box(V3(0, 0.3, 0), V3(0.24, 0.1, 0.024), RGB(0xE63946), bevel: 0.004); for x in [-0.09, 0.09] as [Float] { m.box(V3(x, 0.3, 0), V3(0.006, 0.13, 0.026), RGB(0xF7F3EA), bevel: 0) }
        }
        if !m.isEmpty { n.addChildNode(SCNNode(geometry: m.geometry(Materials.gloss))) }
        pickupProto[key] = n
        return n.clone()
    }
    private var kinds: [Int: String] = [:]
    private func updatePickups(_ cam: V3) {
        var live = Set<Int>()
        for p in match.pickups {
            live.insert(p.id)
            let d = simd_length_squared(p.pos - cam)
            var tall = false
            if case .blaster(let b) = p.kind, b.tier >= 3 { tall = true }
            let vis = d < (p.spent ? 24 * 24 : tall ? 140 * 140 : 55 * 55)
            if !vis { pickups[p.id]?.isHidden = true; continue }
            var sig = ""
            if case .ammo(_, let c) = p.kind { sig = "\(c > 5)\(c == 1)" }
            if let n = pickups[p.id], kinds[p.id] == sig { n.isHidden = false }
            else {
                pickups[p.id]?.removeFromParentNode()
                let n = Self.pickupNode(p.kind); n.simdPosition = p.pos
                if p.spent { n.enumerateHierarchy { c, _ in c.castsShadow = false } }
                pickups[p.id] = n; kinds[p.id] = sig; root.addChildNode(n)
            }
        }
        for (id, n) in pickups where !live.contains(id) { n.removeFromParentNode(); pickups[id] = nil; kinds[id] = nil }
    }

    private static func chestNode(_ k: ChestKind) -> SCNNode {
        let n = SCNNode(), base = Mesh(), lid = Mesh(), c = [RGB(0xE4572E), RGB(0x2D7DD2), RGB(0xFFC531)][k == .toy ? 0 : k == .supply ? 1 : 2], s: Float = k == .toy ? 1 : 1.45
        base.box(V3(0, 0.25 * s, 0), V3(1.0, 0.5, 0.66) * s, c, bevel: 0.05); base.box(V3(0, 0.25 * s, 0), V3(1.03, 0.09, 0.69) * s, RGB(0xF7F3EA), bevel: 0.02)
        let gold = RGB(0xFFD166), steel = RGB(0xB9C2CC); base.made([(gold, .brass), (steel, .steel)]); lid.made([(gold, .brass)])
        for x in [-0.36, 0.36] as [Float] { base.box(V3(x * s, 0.25 * s, 0), V3(0.1, 0.52, 0.7) * s, gold, bevel: 0.02); for z in [-1, 1] as [Float] { for y in [0.1, 0.4] as [Float] { base.sphere(V3(x * s, y * s, z * 0.352 * s), V3(0.04, 0.04, 0.02) * s, steel, seg: 8, rings: 4) } } }
        for x in [-0.14, 0.14] as [Float] { base.box(V3(x * s, 0.25 * s, 0), V3(0.012, 0.44, 0.668) * s, c.scaled(0.62), bevel: 0) }       // gaps between the planks
        for x in [-1, 1] as [Float] { base.torus(V3(x * 0.515 * s, 0.33 * s, 0), R: 0.1 * s, r: 0.022 * s, axis: 0, from: .pi, to: 2 * .pi, steel, seg: 10, pipe: 6); for z in [-1, 1] as [Float] { base.box(V3(x * 0.43 * s, 0.025 * s, z * 0.26 * s), V3(0.12, 0.07, 0.1) * s, c.scaled(0.6), bevel: 0.015); base.box(V3(x * 0.49 * s, 0.25 * s, z * 0.32 * s), V3(0.05, 0.5, 0.05) * s, gold, bevel: 0.012) } }       // handles, feet and corner posts
        base.box(V3(0, 0.4 * s, -0.337 * s), V3(0.2, 0.17, 0.03) * s, steel, bevel: 0.012)       // the plate the lock sits on
        lid.lathe(.zero, [V2(0, -0.5), V2(0.3, -0.5), V2(0.33, -0.47), V2(0.33, 0.47), V2(0.3, 0.5), V2(0, 0.5)].map { $0 * s }, c.scaled(1.08), seg: 26)
        for y in [-0.36, 0.36] as [Float] { lid.cylinder(V3(0, y * s, 0), r: 0.342 * s, h: 0.1 * s, gold, seg: 26, bevel: 0.006) }; for y in [-0.14, 0.14] as [Float] { lid.cylinder(V3(0, y * s, 0), r: 0.333 * s, h: 0.012 * s, c.scaled(0.62), seg: 26) }
        let b = SCNNode(geometry: base.geometry(Materials.gloss)); n.addChildNode(b)
        let l = SCNNode(); l.name = "lid"; l.simdPosition = V3(0, 0.5 * s, 0.33 * s); let lg = SCNNode(geometry: lid.geometry(Materials.gloss)); lg.simdOrientation = simd_quatf(angle: .pi / 2, axis: V3(0, 0, 1)); lg.simdPosition = V3(0, -0.02, -0.33 * s); l.addChildNode(lg); n.addChildNode(l)
        let g = Mesh(); g.sphere(V3(0, 0.45 * s, -0.36 * s), V3(0.14, 0.14, 0.06), RGB(0xFFF3B0)); let gl = SCNNode(geometry: g.geometry(Materials.glow)); gl.name = "lock"; n.addChildNode(gl)
        if k != .toy {
            let ch = Mesh(); ch.pattern = 8; ch.sphere(V3(0, 4.2, 0), V3(4, 1.7, 4), c, seg: 28, rings: 12); ch.pattern = 0
            for (x, z) in [(-1, -1), (1, -1), (-1, 1), (1, 1)] as [(Float, Float)] { ch.capsule(V3(x * 0.5, 1, z * 0.4), V3(x * 1.3, 4, z * 1.3), 0.015, RGB(0x333333), seg: 5) }
            let cn = SCNNode(geometry: ch.geometry(Materials.matte)); cn.name = "chute"; n.addChildNode(cn)
            let beam = SCNCylinder(radius: 0.3, height: 60); beam.radialSegmentCount = 12; beam.materials = [Materials.flatGlow(c.ui, alpha: 0.22, add: true)]; let bn = SCNNode(geometry: beam); bn.name = "beam"; bn.simdPosition.y = 30; bn.castsShadow = false; n.addChildNode(bn)
        }
        return n
    }
    private func updateChests() {
        for c in match.chests {
            var n = chests[c.id]
            if n == nil { n = Self.chestNode(c.kind); chests[c.id] = n; root.addChildNode(n!); n!.simdOrientation = simd_quatf(angle: c.kind == .toy ? Float(c.id % 4) * 0.4 : 0, axis: V3(0, 1, 0)) }
            n!.simdPosition = c.pos + V3(0, c.fall, 0)
            if let ch = n!.childNode(withName: "chute", recursively: false) { ch.isHidden = c.fall <= 0 }
            if c.opened, let l = n!.childNode(withName: "lid", recursively: false), l.simdOrientation.angle < 1.7 {
                l.simdOrientation = simd_quatf(angle: min(1.8, l.simdOrientation.angle + 0.12), axis: V3(1, 0, 0))
                n!.childNode(withName: "lock", recursively: false)?.isHidden = true; n!.childNode(withName: "beam", recursively: false)?.isHidden = true
            }
        }
    }
    private static func vending(_ p: V3, _ i: Int) -> SCNNode {
        let m = Mesh(), c = [RGB(0xE63946), RGB(0x2D7DD2), RGB(0x2A9D8F)][i % 3]; m.made([(c, .paint), (RGB(0x1D2733), .glass), (RGB(0xB9C2CC), .chrome)])
        m.box(V3(0, 1, 0), V3(1.05, 2, 0.8), c, bevel: 0.08); m.box(V3(-0.12, 1.2, -0.4), V3(0.66, 1.1, 0.04), RGB(0x1D2733), bevel: 0.02); m.box(V3(0, 0.35, -0.4), V3(0.7, 0.2, 0.05), RGB(0x15171B), bevel: 0.02)
        for r in 0..<4 { for k in 0..<4 { m.sphere(V3(-0.36 + Float(k) * 0.16, 0.8 + Float(r) * 0.26, -0.43), V3(0.1, 0.15, 0.05), [RGB(0xFFD166), RGB(0xFF7A2F), RGB(0x5FD068), RGB(0x35D0FF)][(r + k) % 4], seg: 10, rings: 6) }; m.box(V3(-0.12, 0.69 + Float(r) * 0.26, -0.425), V3(0.64, 0.016, 0.03), RGB(0xB9C2CC), bevel: 0.004) }       // snacks on their shelves
        let rim = c.scaled(0.72)
        for x in [-0.455, 0.215] as [Float] { m.box(V3(x, 1.2, -0.415), V3(0.03, 1.14, 0.04), rim, bevel: 0.008) }; for y in [0.64, 1.76] as [Float] { m.box(V3(-0.12, y, -0.415), V3(0.7, 0.03, 0.04), rim, bevel: 0.008) }       // the frame round the glass
        m.box(V3(0.36, 0.95, -0.41), V3(0.14, 0.2, 0.03), RGB(0x1D2733), bevel: 0.008); for i in 0..<6 { m.box(V3(0.33 + Float(i % 2) * 0.06, 0.89 + Float(i / 2) * 0.06, -0.428), V3(0.04, 0.04, 0.012), RGB(0xF7F3EA), bevel: 0.004) }       // keypad
        m.box(V3(0.36, 0.72, -0.412), V3(0.07, 0.016, 0.03), RGB(0x15171B), bevel: 0.002); m.box(V3(0, 0.35, -0.428), V3(0.6, 0.12, 0.012), RGB(0x2B3440), bevel: 0.004); m.box(V3(0, 0.05, 0), V3(1.0, 0.1, 0.74), RGB(0x1D2733), bevel: 0.01)       // coin slot, the flap, and a kick plate
        for x in [-1, 1] as [Float] { m.row(V3(x * 0.526, 1.5, 0.12), V3(x * 0.526, 1.5, 0.3), count: 5, V3(0.006, 0.3, 0.02), rim, bevel: 0.001) }
        let n = SCNNode(geometry: m.geometry(Materials.gloss)), g = Mesh(); g.box(V3(0, 1.88, -0.41), V3(0.8, 0.16, 0.03), RGB(0xFFF1C9), bevel: 0.02); g.box(V3(0.36, 1.2, -0.42), V3(0.1, 0.3, 0.03), RGB(0x7CF5FF), bevel: 0.01); n.addChildNode(SCNNode(geometry: g.geometry(Materials.glow)))
        n.simdPosition = p
        let both = n.clone(); both.simdOrientation = simd_quatf(angle: .pi, axis: V3(0, 1, 0)); both.simdPosition = .zero; n.addChildNode(both)
        return n
    }
    private func updateForts() {
        for f in match.forts {
            var n = forts[f.id]
            if n == nil {
                let m = Mesh(); for i in 0..<4 { let y = 0.24 + Float(i) * 0.46; m.capsule(V3(-1.5, y, 0), V3(1.5, y, 0), 0.25, i % 2 == 0 ? RGB(0xE63946) : RGB(0xFFD166), seg: 16); for x in [-0.75, 0, 0.75] as [Float] { m.torus(V3(x, y, 0), R: 0.25, r: 0.014, axis: 0, i % 2 == 0 ? RGB(0xB92B36) : RGB(0xE0B040), seg: 16, pipe: 4) } }
                m.cylinder(V3(0.9, 0.24, -0.26), r: 0.035, h: 0.05, RGB(0xF7F3EA), seg: 8)       // where you blow it up
                for s in [-1, 1] as [Float] { m.capsule(V3(s * 1.5, 0.1, 0), V3(s * 1.5, 1.9, 0), 0.28, RGB(0x2D7DD2), seg: 16); m.lathe(V3(s * 1.5, 2.1, 0), [V2(0.3, 0), V2(0.2, 0.2), V2(0.08, 0.42), V2(0, 0.5)], RGB(0xFFD166), seg: 16, smooth: true); for y in [0.6, 1.4] as [Float] { m.torus(V3(s * 1.5, y, 0), R: 0.28, r: 0.014, axis: 1, RGB(0x2462A8), seg: 16, pipe: 4) } }
                n = SCNNode(geometry: m.geometry(Materials.gloss)); n!.simdPosition = f.pos; if !f.alongX { n!.simdOrientation = simd_quatf(angle: .pi / 2, axis: V3(0, 1, 0)) }
                forts[f.id] = n; root.addChildNode(n!)
            }
            let t = clampf((match.time - f.born) / 0.8, 0.05, 1), w = f.health < 80 ? 0.85 + 0.03 * sin(match.time * 20) : 1
            n!.simdScale = V3(1, t * w, 1)
        }
        for (id, n) in forts where !match.forts.contains(where: { $0.id == id }) { n.runAction(.sequence([.scale(to: 0.05, duration: 0.25), .removeFromParentNode()])); forts[id] = nil }
    }

    // MARK: Soak

    private func buildSoak() {
        let g = SCNTube(innerRadius: 0.9995, outerRadius: 1, height: 1); g.radialSegmentCount = 96
        let m = SCNMaterial(); m.lightingModel = .constant; m.isDoubleSided = true; m.writesToDepthBuffer = false; m.diffuse.contents = UIColor.white; m.blendMode = .alpha
        m.shaderModifiers = [.geometry: "#pragma varyings\nfloat3 wpos;\n#pragma body\nout.wpos = (scn_node.modelTransform * _geometry.position).xyz;", .fragment: """
        #pragma transparent
        #pragma body
        float t = scn_frame.time; float h = in.wpos.y; float a = (in.wpos.x + in.wpos.z) * 0.6 + (in.wpos.x - in.wpos.z) * 0.35;
        float s = 0.5 + 0.5 * sin(a * 2.4 + sin(h * 0.7 - t * 5.0) * 1.2); s *= 0.55 + 0.45 * sin(h * 3.0 - t * 14.0 + a * 1.7);
        float fall = 1.0 - smoothstep(2.0, 26.0, h);
        float3 rain = 0.5 + 0.5 * cos(6.2832 * (h * 0.09 + float3(0.0, 0.33, 0.67)));
        float band = smoothstep(7.0, 9.0, h) * (1.0 - smoothstep(14.0, 17.0, h));
        float3 c = mix(float3(0.62, 0.88, 1.0) + s * 0.25, rain, band * 0.45);
        float al = (0.20 + 0.34 * s) * fall + 0.25 * (1.0 - smoothstep(0.0, 1.8, h));
        _output.color = float4(c * al, al);
        """]
        g.materials = [m]; soakNode.geometry = g; soakNode.castsShadow = false; soakNode.renderingOrder = 50
        root.addChildNode(soakNode)
        let r = SCNTorus(ringRadius: 1, pipeRadius: 0.004); r.ringSegmentCount = 96; r.materials = [Materials.flatGlow(.white, alpha: 0.5)]; nextRing.geometry = r; nextRing.castsShadow = false
        root.addChildNode(nextRing)
        soakNode.isHidden = match.mode == .range || match.mode == .callShot; nextRing.isHidden = true
    }
    private func updateSoak() {
        guard match.mode != .range, match.mode != .callShot else { return }
        let s = match.soak
        // From the air the far-off wall only shimmers; it matters once you are down
        soakNode.isHidden = match.player.life == .aboard || match.player.life == .gliding && s.stage == 0 && !s.shrinking
        soakNode.simdPosition = V3(s.center.x, 13, s.center.y); soakNode.simdScale = V3(max(0.3, s.radius), 30, max(0.3, s.radius))
    }

    // MARK: Range

    private func buildTargets() {
        guard match.mode == .range else { return }
        for t in match.map.targets {
            let m = Mesh(), r = t.radius
            for (k, c) in [RGB(0xF7F3EA), RGB(0xE63946), RGB(0xF7F3EA), RGB(0xE63946)].enumerated() { m.tube(V3(0, 0, -Float(k) * 0.012 + 0.02), r: r * (1 - Float(k) * 0.24), len: 0.05, c, seg: 32, bevel: 0.008) }
            m.tube(V3(0, 0, 0.03), r: r * 1.04, len: 0.03, RGB(0x2B2F3A), seg: 32, bevel: 0.008); m.tube(V3(0, 0, -0.022), r: r * 0.06, len: 0.02, RGB(0x2B2F3A), seg: 12)
            m.pattern = 3; m.box(V3(0, -r - 0.3, 0.05), V3(0.07, 0.7, 0.05), RGB(0x7A5638), bevel: 0.01); m.pattern = 0; m.box(V3(0, -r - 0.02, 0.05), V3(0.12, 0.08, 0.03), RGB(0xB9C2CC), bevel: 0.008)
            let holder = SCNNode(), face = SCNNode(geometry: m.geometry(Materials.gloss)); face.name = "face"
            // Faces +z: toward the firing line
            face.simdOrientation = simd_quatf(angle: .pi, axis: V3(0, 1, 0)); holder.addChildNode(face); root.addChildNode(holder); targets.append(holder)
        }
        let t = Mesh(); t.tube(V3(0, 0, -0.3), r: 0.2, len: 0.8, RGB(0xF2A541), seg: 24, hollow: 0.13); t.bands(V3(0, 0, 0), r: 0.215, from: -0.6, to: -0.3, count: 3, width: 0.04, RGB(0xF7F3EA), seg: 24); t.sphere(V3(0, 0, 0.1), V3(repeating: 0.6), RGB(0x2D6CDF), seg: 24, rings: 14); t.torus(V3(0, 0, 0.1), R: 0.3, r: 0.02, axis: 1, RGB(0xF7F3EA), seg: 24, pipe: 5)
        let n = SCNNode(geometry: t.geometry(Materials.gloss)); n.simdPosition = V3(44, 1.6, -46.8); root.addChildNode(n); turret = n
    }
    private func updateTargets() {
        guard match.mode == .range else { return }
        for (i, n) in targets.enumerated() {
            let t = match.map.targets[i]
            n.simdPosition = t.at(match.time)
            n.isHidden = !t.active && t.downFor <= 0
            let f = n.childNodes[0], goal: Float = t.downFor > 0 ? -1.45 : 0
            let cur = f.value(forKey: "tilt") as? Float ?? 0, next = cur + (goal - cur) * 0.3
            f.setValue(next, forKey: "tilt")
            f.simdOrientation = simd_quatf(angle: next, axis: V3(1, 0, 0)) * simd_quatf(angle: .pi, axis: V3(0, 1, 0))
        }
        if let t = turret { let d = safeNormalize(match.player.chest - t.simdPosition); t.simdOrientation = simd_quatf(from: V3(0, 0, -1), to: abs(d.z) > 0.999 && d.z > 0 ? simd_normalize(V3(0.03, 0, 1)) : d) }
    }

    // MARK: Effects

    private static let puffGeo: SCNGeometry = { let g = SCNSphere(radius: 0.5); g.segmentCount = 10; g.materials = [Materials.flatGlow(.white, alpha: 0.75)]; return g }()
    private static let ringGeo: SCNGeometry = { let g = SCNTorus(ringRadius: 0.5, pipeRadius: 0.03); g.ringSegmentCount = 28; g.pipeSegmentCount = 6; g.materials = [Materials.flatGlow(UIColor(red: 1, green: 0.9, blue: 0.55, alpha: 1), alpha: 0.9)]; return g }()
    private static let confetti: [SCNGeometry] = [0xE63946, 0xFFD166, 0x24C8DB, 0x80B918, 0xD65DB1, 0xF7F3EA].map { let g = SCNPlane(width: 0.1, height: 0.07); g.materials = [Materials.flatGlow(RGB($0).ui, doubleSided: true)]; return g }
    private func spawn(_ g: SCNGeometry, _ p: V3, life: Float, vel: V3 = .zero, scale: Float = 1, grow: Float = 0, spin: Float = 0) {
        guard fx.count < 220 else { return }
        let n = SCNNode(geometry: g); n.simdPosition = p; n.simdScale = V3(repeating: scale); n.castsShadow = false; root.addChildNode(n)
        fx.append((n, life, life, vel, grow, spin))
    }
    func puff(_ p: V3, size: Float = 0.25, up: Float = 0.5) { for i in 0..<3 { let a = Float(i) * 2.1 + p.x; spawn(Self.puffGeo, p, life: 0.28, vel: V3(cos(a) * 0.8, up, sin(a) * 0.8), scale: size * 0.5, grow: size * 2.4) } }
    func pop(_ p: V3, normal: V3, big: Bool = false) {
        spawn(Self.ringGeo, p + normal * 0.05, life: 0.22, scale: 0.1, grow: big ? 5 : 2.4); fx[max(0, fx.count - 1)].node.simdOrientation = simd_quatf(from: V3(0, 1, 0), to: normal.y < -0.99 ? V3(0, 1, 0) : normal)
    }
    func confetti(_ p: V3, _ n: Int, speed: Float = 4.5) { for i in 0..<n { let a = Float(i) * 2.399, u = Float((i * 37) % 100) / 100; spawn(Self.confetti[i % 6], p, life: 1.5 + u, vel: V3(cos(a) * speed * (0.3 + u), speed * (0.7 + u * 0.8), sin(a) * speed * (0.3 + u)), spin: 5 + u * 8) } }
    private func updateFX(_ dt: Float) {
        for i in fx.indices.reversed() {
            fx[i].life -= dt
            let e = fx[i]
            if e.life <= 0 { e.node.removeFromParentNode(); fx.remove(at: i); continue }
            e.node.simdPosition += e.vel * dt
            if e.spin > 0 { fx[i].vel = e.vel * (1 - 1.6 * dt) + V3(0, -5 * dt, 0); e.node.simdOrientation *= simd_quatf(angle: e.spin * dt, axis: simd_normalize(V3(1, 0.4, 0.2))) }
            else { e.node.simdScale += V3(repeating: e.grow * dt) }
            e.node.opacity = CGFloat(min(1, e.life / e.total * 1.8))
        }
    }
}
