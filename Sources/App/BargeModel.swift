import SceneKit
import simd

/// The carrier barge: a striped airship with a wooden gondola, rail cannons, a glass tumbler of numbered balls and the
/// contenders still aboard. Barge space: -z is forward, y = 0 is the deck. Static parts are merged into one mesh per
/// material; only the propellers, the tumbler and the cannons (for recoil) are nodes of their own.
final class BargeModel {
    let node = SCNNode()
    private let props: [SCNNode], balls = SCNNode(), riders = SCNNode(), flash = SCNNode()
    private var cannons: [SCNNode] = [], recoil = [Float](repeating: 0, count: Cannon.count)
    private var aboard: Set<Int> = [], built = false, clock: Float = 0, blink: Float = 0, spin: Float = 0
    private let outfits: (Contender) -> Outfit

    private static let red = RGB(0xD9432A), cream = RGB(0xF6EEDC), navy = RGB(0x1E3A5F), teal = RGB(0x169FB0), brass = RGB(0xD9A441), wood = RGB(0xB9844F), sun = RGB(0xFFC531), rope = RGB(0xCDB48A), dark = RGB(0x23272E)
    static let ballColors = [0xE4572E, 0x169FB0, 0xFFC531, 0x5FA83A, 0xD65DB1, 0x2D6CDF]
    static let tumblerAt = V3(0, 1.72, -5.9)

    init(outfits: @escaping (Contender) -> Outfit) {
        self.outfits = outfits
        let matte = Mesh(), gloss = Mesh(), metal = Mesh(), glow = Mesh()
        Self.envelope(matte, metal, glow); Self.gondola(matte, gloss, metal, glow); Self.rigging(matte, metal, glow)
        for (m, mat) in [(matte, Materials.matte), (gloss, Materials.gloss), (metal, Materials.metal), (glow, Materials.glow)] {
            let n = SCNNode(geometry: m.geometry(mat)); n.castsShadow = mat !== Materials.glow; node.addChildNode(n)
        }
        let pg = Self.propeller()
        props = [-1, 1].map { (s: Float) in let n = SCNNode(geometry: pg); n.simdPosition = V3(s * 4.3, 0.7, 8.0); return n }
        props.forEach(node.addChildNode)
        let cg = Self.barrel()
        for i in 0..<Cannon.count { let n = SCNNode(geometry: cg); n.simdOrientation = simd_quatf(from: V3(0, 1, 0), to: Cannon.aim(i)); n.simdPosition = Cannon.base(i); cannons.append(n); node.addChildNode(n) }
        let bm = Mesh(); var rng = RNG(20)
        for i in 0..<26 { let d = simd_normalize(V3(rng.f(-1, 1), rng.f(-1, 0.55), rng.f(-1, 1))) * rng.f(0.35, 0.72); bm.sphere(d, V3(repeating: 0.29), RGB(Self.ballColors[i % 6]), seg: 9, rings: 6) }
        balls.geometry = bm.geometry(Materials.gloss); balls.simdPosition = Self.tumblerAt; balls.castsShadow = false; node.addChildNode(balls)
        let gm = Mesh(); gm.sphere(.zero, V3(repeating: 1.86), RGB(0xDDF3F7), seg: 28, rings: 16)
        let globe = SCNNode(geometry: gm.geometry(Self.globe)); globe.simdPosition = Self.tumblerAt; globe.castsShadow = false; globe.renderingOrder = 5; node.addChildNode(globe)
        let fm = Mesh()
        for i in 0..<Cannon.count { let b = Cannon.base(i); fm.sphere(b + V3(-Cannon.side(i) * 0.25, 0.75, 0.55), V3(repeating: 0.26), RGB(0xFFF1B8), seg: 8, rings: 6) }
        fm.sphere(Self.tumblerAt + V3(0, 1.18, 0), V3(repeating: 0.34), RGB(0xFFF1B8), seg: 10, rings: 7)
        flash.geometry = fm.geometry(Materials.glow); flash.castsShadow = false; flash.isHidden = true; node.addChildNode(flash)
        node.addChildNode(riders)
    }
    private static let globe: SCNMaterial = { let m = Materials.flatGlow(UIColor(red: 0.82, green: 0.95, blue: 1, alpha: 1), alpha: 0.2); m.writesToDepthBuffer = false; return m }()

    // MARK: Per frame

    func called() { blink = 0.55 }
    func fired(_ cannon: Int) { recoil[cannon] = 1 }
    func update(_ m: Match, alpha: Float, dt: Float) {
        clock += dt; blink = max(0, blink - dt)
        node.simdPosition = m.bargePoint(alpha) + V3(0, sin(clock * 0.9) * 0.12, 0)
        node.simdOrientation = simd_quatf(angle: m.bargeYaw, axis: V3(0, 1, 0)) * simd_quatf(angle: sin(clock * 0.7) * 0.012, axis: V3(0, 0, 1)) * simd_quatf(angle: sin(clock * 0.53) * 0.008, axis: V3(1, 0, 0))
        for (i, p) in props.enumerated() { p.simdOrientation = simd_quatf(angle: clock * (i == 0 ? 9 : -9), axis: V3(0, 0, 1)) }
        // The tumbler lurches each time a ball drops out
        spin += dt * (m.tumblerRunning ? 2.2 + blink * 12 : 0)
        balls.simdOrientation = simd_quatf(angle: spin, axis: simd_normalize(V3(1, 0.15, 0.1)))
        flash.isHidden = !(blink > 0 && Int(blink * 14) % 2 == 0)
        for i in cannons.indices where recoil[i] > 0 {
            recoil[i] = max(0, recoil[i] - dt * 2.6)
            let k = recoil[i]; cannons[i].simdPosition = Cannon.base(i) - Cannon.aim(i) * 0.55 * k * k
        }
        let now = Set(m.contenders.lazy.filter { $0.life == .aboard }.map(\.id))
        if now != aboard || !built { aboard = now; built = true; seat(m) }
    }

    // MARK: Contenders at the rail

    /// Where someone stands. The player gets the front rail on the camera's side.
    static func spot(_ id: Int) -> V3 {
        let side: Float = id % 2 == 0 ? 1 : -1, k = id / 2, outer = k % 2 == 0
        return V3(side * (outer ? 1.75 : 0.72), 0, -4.55 + Float(k / 2) * 1.45 + (outer ? 0 : 0.6))
    }
    /// Low-poly stand-ins, merged into one mesh that is rebuilt when somebody leaves.
    private func seat(_ match: Match) {
        guard !aboard.isEmpty else { riders.geometry = nil; return }
        let m = Mesh()
        for id in aboard.sorted() {
            let c = match.contenders[id], o = outfits(c), p = Self.spot(id), s: Float = p.x > 0 ? 1 : -1, mine = c.team == match.contenders[0].team
            // Face outwards and a little forwards
            m.at(float4x4(translation: p) * float4x4(simd_quatf(angle: -s * (.pi / 2 - 0.55 + Float(id * 7 % 5) * 0.12), axis: V3(0, 1, 0)))) {
                let shirt = RGB(o.shirt), skin = RGB(o.skin)
                for x in [-0.11, 0.11] as [Float] { m.rod(V3(x, 0.08, 0), V3(x * 0.9, 0.88, 0), 0.085, RGB(o.pants), seg: 7); m.box(V3(x, 0.05, -0.05), V3(0.13, 0.1, 0.29), RGB(o.shoes), bevel: 0) }
                m.lathe(V3(0, 0.82, 0), [V2(0, 0), V2(0.17, 0), V2(0.165, 0.2), V2(0.215, 0.48), V2(0.14, 0.62), V2(0, 0.64)], shirt, seg: 10, sz: 0.68, smooth: true)
                m.lathe(V3(0, 1.0, 0), [V2(0.185, 0), V2(0.225, 0.1), V2(0.235, 0.32), V2(0.19, 0.4)], RGB(mine ? 0x35D0FF : 0xE9E4D8), seg: 10, sz: 0.72, smooth: true)
                m.box(V3(0, 1.18, 0.2), V3(0.3, 0.36, 0.13), RGB(o.pants).scaled(0.8), bevel: 0.03)
                let wave = id % 5 == 0
                for x in [-1, 1] as [Float] {
                    let sh = V3(x * 0.23, 1.36, 0), up = wave && x > 0, el = up ? V3(0.38, 1.56, -0.06) : V3(x * 0.29, 1.1, -0.1), ha = up ? V3(0.42, 1.86, -0.08) : V3(x * 0.2, 1.04, -0.38)
                    m.rod(sh, el, 0.058, shirt, seg: 6); m.rod(el, ha, 0.045, skin, seg: 6); m.sphere(ha, V3(repeating: 0.11), skin, seg: 6, rings: 4)
                }
                m.rod(V3(0, 1.42, 0), V3(0, 1.55, 0), 0.06, skin, seg: 6)
                m.sphere(V3(0, 1.65, -0.01), V3(0.2, 0.25, 0.22), skin, seg: 9, rings: 6)
                m.lathe(V3(0, 1.66, 0.01), [V2(0.128, 0), V2(0.13, 0.06), V2(0.1, 0.13), V2(0, 0.17)], RGB(o.helmet), seg: 10, smooth: true)
                m.box(V3(0, 1.67, -0.13), V3(0.2, 0.02, 0.09), RGB(o.helmet), bevel: 0)
            }
        }
        riders.geometry = m.geometry(Materials.matte)
    }

    // MARK: Envelope

    private static let half: Float = 16, girth: Float = 5.1, lift: Float = 10.6
    private static func radius(_ u: Float) -> Float { girth * pow(max(0, sin(.pi * pow(clampf(u, 0, 1), 0.82))), 0.6) }
    private static func skin(_ u: Float, _ a: Float, _ out: Float = 0) -> V3 { let r = radius(u) + out; return V3(cos(a) * r, lift + sin(a) * r * 0.95, -half + 2 * half * u) }
    /// Height of the belly above the deck for a point off the centre line.
    private static func belly(_ x: Float, _ z: Float) -> Float { let r = radius((z + half) / (2 * half)); return lift - sqrt(max(0, r * r - x * x)) * 0.95 }

    private static func envelope(_ m: Mesh, _ metal: Mesh, _ glow: Mesh) {
        let gores = 20, cuts: [Float] = [0, 0.035, 0.18, 0.38, 0.62, 0.82, 0.965], cols = gores * cuts.count, rows = 32
        func angle(_ j: Int) -> Float { (Float(j / cuts.count) + cuts[j % cuts.count]) / Float(gores) * 2 * .pi }
        func u(_ i: Int) -> Float { let t = Float(i) / Float(rows); return (1 - cos(t * .pi)) / 2 }
        m.loft(rows, cols, center: { i, _ in V3(0, lift, -half + 2 * half * u(i)) }) { i, j in
            // Fabric bulges between its seams and between the hoops inside
            let across = abs(sin(angle(j) * Float(gores) / 2)), puff = 1 + 0.035 * pow(across, 0.7) + 0.008 * abs(sin(u(i) * 11 * .pi))
            let r = radius(u(i)) * puff, a = angle(j)
            return V3(cos(a) * r, lift + sin(a) * r * 0.95, -half + 2 * half * u(i))
        } color: { i, j in
            let g = j / cuts.count, seam = j % cuts.count == 0 || j % cuts.count == cuts.count - 1, x = u(i)
            var c = g % 2 == 0 ? red : cream
            if x < 0.045 || x > 0.93 { c = navy } else if x > 0.115 && x < 0.15 || x > 0.80 && x < 0.835 { c = sun } else if x >= 0.835 { c = g % 2 == 0 ? navy : cream }
            return seam ? c.scaled(0.72) : c
        }
        // Foam-target roundels, wrapped onto the fabric
        for s in [-1, 1] as [Float] {
            let rings: [(Float, RGB)] = [(3.1, navy), (2.8, cream), (2.1, red), (1.4, cream), (0.75, sun)]
            for (k, ring) in rings.enumerated() {
                let inner = k + 1 < rings.count ? rings[k + 1].0 : 0
                m.loft(2, 36, center: { _, _ in V3(0, lift, -1.6) }) { i, j in
                    let r = lerpf(inner, ring.0, Float(i) / 2), a = Float(j) / 36 * 2 * .pi, z = -1.6 + cos(a) * r, y = sin(a) * r
                    let R = radius((z + half) / (2 * half)) * 1.036 + 0.05
                    return V3(s * sqrt(max(0.01, R * R - y * y / 0.9025)), lift + y, z)
                } color: { _, _ in ring.1 }
            }
        }
        // Nose cone and mooring ring
        metal.at(float4x4(translation: V3(0, lift, -half + 0.35)) * float4x4(simd_quatf(angle: -.pi / 2, axis: V3(1, 0, 0)))) {
            metal.lathe(.zero, [V2(1.75, -0.35), V2(1.62, 0.05), V2(1.1, 0.35), V2(0.4, 0.5), V2(0.2, 0.55), V2(0.16, 1.1), V2(0, 1.2)], brass, seg: 28, smooth: true)
        }
        // Fins: padded panels with a stiff edge
        for (a, big) in [(Float.pi / 2, Float(1)), (0.12, 0.92), (.pi - 0.12, 0.92), (-.pi / 2, 0.55)] {
            let d = V3(cos(a), sin(a), 0), n = V3(-sin(a), cos(a), 0), root = V3(0, lift, 0)
            func p(_ i: Int, _ j: Int, _ s: Float) -> V3 {
                let t = Float(i) / 8, w = Float(j) / 10, z0 = lerpf(9.2, 12.6, t), z1 = lerpf(15.0, 16.6, t), out = lerpf(1.6, 1.6 + 5.4 * big, t)
                return root + d * out + V3(0, 0, lerpf(z0, z1, w)) + n * (s * 0.30 * sin(w * .pi) * (1 - 0.65 * t))
            }
            for s in [-1, 1] as [Float] { m.loft(8, 10, center: { i, j in p(i, j, 0) - n * s }) { p($0, $1, s) } color: { i, j in i == 7 ? sun : j % 5 == 4 ? navy.scaled(0.8) : i % 4 < 2 ? navy : RGB(0x2A5486) } }
            m.rod(p(0, 0, 0), p(8, 0, 0), 0.10, cream, seg: 7); m.rod(p(8, 0, 0), p(8, 10, 0), 0.10, cream, seg: 7); m.rod(p(8, 10, 0), p(1, 10, 0), 0.08, cream, seg: 7)
            glow.sphere(p(8, 10, 0), V3(repeating: 0.34), RGB(a > 1.5 && a < 1.6 ? 0xFFF1B8 : cos(a) > 0 ? 0x9BFF9B : 0xFF8A70), seg: 8, rings: 6)
        }
        // Festoon lights under the widest seams
        for s in [-1, 1] as [Float] { for i in 0...30 { let u = 0.14 + Float(i) / 30 * 0.66; glow.sphere(skin(u, s > 0 ? -0.42 : .pi + 0.42, 0.28), V3(repeating: 0.17), i % 2 == 0 ? RGB(0xFFE9A8) : RGB(0xFFC98A), seg: 6, rings: 4) } }
    }

    // MARK: Gondola

    private static let bow: Float = -8.4, stern: Float = 7.4
    private static func beam(_ z: Float) -> Float {
        let f = clampf((z - bow) / 5.5, 0, 1), b = clampf((stern - z) / 3, 0, 1)
        return 2.45 * pow(1 - pow(1 - f, 2.3), 0.62) * (0.86 + 0.14 * b)
    }
    private static func edge(_ z: Float, _ s: Float, _ y: Float = 0) -> V3 { V3(s * beam(z), y, z) }

    private static func gondola(_ m: Mesh, _ gloss: Mesh, _ metal: Mesh, _ glow: Mesh) {
        let rows = 26
        func z(_ i: Int) -> Float { let t = Float(i) / Float(rows); return lerpf(bow, stern, t * t * 0.35 + t * 0.65) }
        // Clinker hull: each strake steps out over the one below
        let strakes: [(Float, Float)] = [(1.02, 0.02), (1.06, -0.32), (1.03, -0.34), (1.03, -0.72), (0.98, -0.74), (0.93, -1.12), (0.87, -1.14), (0.72, -1.5), (0.64, -1.52), (0.32, -1.84), (0, -1.95)]
        for s in [-1, 1] as [Float] {
            m.pattern = 3
            m.loft(rows, strakes.count - 1, center: { i, _ in V3(0, 0.4, z(i)) }, smoothAcross: false) { i, j in
                let k = strakes[j], q = z(i), rise = pow(clampf((bow + 4.5 - q) / 4.5, 0, 1), 2) * 0.9
                return V3(s * beam(q) * k.0, k.1 * (1 - rise * 0.75), q)
            } color: { _, j in j < 1 ? cream : j == 2 ? teal : wood.scaled([1.08, 1, 0.94, 1.02][j % 4]) }
            // Transom
            for j in 0..<(strakes.count - 1) { let a = strakes[j], b = strakes[j + 1], w = beam(stern) * s; m.quad(m.v(V3(w * a.0, a.1, stern), V3(0, 0, 1), wood.linear), m.v(V3(w * b.0, b.1, stern), V3(0, 0, 1), wood.linear), m.v(V3(0, b.1, stern), V3(0, 0, 1), wood.linear), m.v(V3(0, a.1, stern), V3(0, 0, 1), wood.linear)) }
            m.pattern = 0
            // Gunwale and rails
            for i in 0..<rows {
                let a = z(i), b = z(i + 1)
                m.rod(edge(a, s, 0.04), edge(b, s, 0.04), 0.11, cream, seg: 7)
                if Cannon.rows.contains(where: { abs($0 - (a + b) / 2) < 0.55 }) { continue }
                for (y, r) in [(1.08, 0.05), (0.72, 0.026), (0.40, 0.026)] as [(Float, Float)] { metal.rod(edge(a, s, y), edge(b, s, y), r, brass, seg: 7) }
            }
            var q = bow + 0.25
            while q < stern { if !Cannon.rows.contains(where: { abs($0 - q) < 0.5 }) { m.rod(edge(q, s), edge(q, s, 1.08), 0.045, cream, seg: 7); metal.sphere(edge(q, s, 1.13), V3(repeating: 0.15), brass, seg: 8, rings: 5) }; q += 0.92 }
            for i in 0..<18 { let q = lerpf(bow + 0.5, stern - 0.2, Float(i) / 17); glow.sphere(edge(q, s * 1.07, -0.20), V3(repeating: 0.12), RGB(0xFFE9A8), seg: 6, rings: 4) }
            // Foam ammo sacks slung over the side
            for (k, q) in [-1.85, 1.85, 5.4].enumerated() { let c = [sun, red, navy][k], p = edge(Float(q), s * 1.13, -0.78); gloss.sphere(p, V3(0.62, 0.86, 0.72), c, seg: 12, rings: 8); m.rod(p + V3(0, 0.4, 0), edge(Float(q), s, 0.1), 0.03, rope, seg: 5); gloss.lathe(p + V3(0, 0.38, 0), [V2(0.14, 0), V2(0.2, 0.12)], c.scaled(0.8), seg: 10) }
        }
        // Deck
        m.pattern = 3
        m.loft(rows, 2, center: { i, _ in V3(0, -3, z(i)) }) { i, j in V3(Float(j - 1) * beam(z(i)), 0.02, z(i)) } color: { _, _ in RGB(0xD2A46C) }
        // Wheelhouse
        m.box(V3(0, 1.1, 5.75), V3(2.5, 2.2, 2.3), cream, bevel: 0.08); m.pattern = 0
        m.box(V3(0, 0.25, 5.75), V3(2.6, 0.5, 2.4), teal, bevel: 0.05); m.box(V3(0, 2.18, 5.75), V3(2.66, 0.14, 2.46), wood, bevel: 0.05)
        m.at(float4x4(translation: V3(0, 2.24, 5.75)) * float4x4(simd_quatf(angle: .pi / 2, axis: V3(1, 0, 0)))) { m.pattern = 0; for k in 0..<9 { let a = Float(k) / 8 * .pi, b = Float(k + 1) / 8 * .pi; if k < 8 { let c = k % 2 == 0 ? red : cream; let q = [V3(cos(a) * 1.5, -1.45, -sin(a) * 0.5), V3(cos(b) * 1.5, -1.45, -sin(b) * 0.5), V3(cos(b) * 1.5, 1.45, -sin(b) * 0.5), V3(cos(a) * 1.5, 1.45, -sin(a) * 0.5)], n = V3(cos((a + b) / 2) * 0.4, 0, -1); m.quad(m.v(q[0], n, c.linear), m.v(q[1], n, c.linear), m.v(q[2], n, c.linear), m.v(q[3], n, c.linear)) } } }
        for s in [-1, 1] as [Float] { for q in [5.2, 6.25] as [Float] { m.box(V3(s * 1.27, 1.32, q), V3(0.06, 0.78, 0.78), wood, bevel: 0.02); glow.box(V3(s * 1.295, 1.32, q), V3(0.04, 0.62, 0.62), RGB(0xFFD98C), bevel: 0); m.box(V3(s * 1.32, 1.32, q), V3(0.03, 0.05, 0.64), wood, bevel: 0); m.box(V3(s * 1.32, 1.32, q), V3(0.03, 0.64, 0.05), wood, bevel: 0) } }
        glow.box(V3(0, 1.45, 6.93), V3(1.3, 0.6, 0.04), RGB(0xFFD98C), bevel: 0); for x in [-0.33, 0, 0.33] as [Float] { m.box(V3(x, 1.45, 6.96), V3(0.05, 0.64, 0.04), wood, bevel: 0) }
        m.box(V3(0, 0.95, 4.57), V3(0.85, 1.75, 0.06), navy, bevel: 0.02); glow.sphere(V3(0, 1.4, 4.53), V3(0.36, 0.36, 0.05), RGB(0xFFD98C), seg: 12, rings: 6); metal.sphere(V3(0.3, 0.95, 4.5), V3(repeating: 0.1), brass, seg: 8, rings: 5)
        // Stern lantern, helm
        metal.rod(V3(0, 2.6, 6.9), V3(0, 3.5, 7.2), 0.05, brass, seg: 7); glow.sphere(V3(0, 3.45, 7.35), V3(0.36, 0.48, 0.36), RGB(0xFFE9A8), seg: 10, rings: 7); metal.lathe(V3(0, 3.66, 7.35), [V2(0.26, 0), V2(0.05, 0.2), V2(0, 0.22)], brass, seg: 10)
        for k in 0..<8 { let a = Float(k) * .pi / 4; m.rod(V3(0, 1.25, 3.85), V3(cos(a) * 0.62, 1.25 + sin(a) * 0.62, 3.85), 0.03, wood, seg: 5); let b = a + .pi / 4; metal.rod(V3(cos(a) * 0.46, 1.25 + sin(a) * 0.46, 3.85), V3(cos(b) * 0.46, 1.25 + sin(b) * 0.46, 3.85), 0.045, brass, seg: 6) }
        m.rod(V3(0, 0, 3.98), V3(0, 1.25, 3.98), 0.12, wood, seg: 8)
        // Transom: a lit stern gallery over a painted target
        m.box(V3(0, -0.42, stern + 0.04), V3(3.5, 0.62, 0.08), cream, bevel: 0.03)
        for x in [-1.2, -0.4, 0.4, 1.2] as [Float] { glow.box(V3(x, -0.42, stern + 0.09), V3(0.6, 0.4, 0.03), RGB(0xFFD98C), bevel: 0); m.box(V3(x, -0.42, stern + 0.11), V3(0.04, 0.42, 0.03), wood, bevel: 0) }
        for (k, c) in [navy, cream, red, sun].enumerated() { let r = 0.52 - Float(k) * 0.13; m.tube(V3(0, -1.2, stern + 0.02 + Float(k) * 0.015), r: r, len: 0.08, c, seg: 22) }
        for s in [-1, 1] as [Float] { metal.sphere(V3(s * 1.95, -0.42, stern + 0.06), V3(0.2, 0.2, 0.12), brass, seg: 10, rings: 6) }
        // Tumbler stand and hoops
        let t = tumblerAt
        gloss.lathe(V3(0, 0, t.z), [V2(1.0, 0), V2(1.0, 0.16), V2(0.72, 0.3), V2(0.5, 0.62), V2(0.62, 0.86), V2(0.4, 0.9)], teal, seg: 24)
        for a in [0, Float.pi / 2] { for k in 0..<28 { let p = Float(k) / 28 * 2 * .pi, q = Float(k + 1) / 28 * 2 * .pi; func h(_ x: Float) -> V3 { t + simd_quatf(angle: a, axis: V3(0, 1, 0)).act(V3(cos(x), sin(x), 0) * 0.97) }; metal.rod(h(p), h(q), 0.045, brass, seg: 6) } }
        metal.lathe(t + V3(0, 0.93, 0), [V2(0.3, 0), V2(0.24, 0.12), V2(0.1, 0.16)], brass, seg: 14)
        // Cannon carriages and air tanks
        for i in 0..<Cannon.count {
            let b = Cannon.base(i), s = Cannon.side(i)
            for q in [-0.42, 0.42] as [Float] { gloss.box(b + V3(-s * 0.1, -0.42, q), V3(0.75, 0.95, 0.09), red, bevel: 0.03); metal.at(float4x4(translation: b + V3(0, 0, q * 1.16))) { metal.tube(.zero, r: 0.14, len: 0.08, brass, seg: 12) } }
            gloss.capsule(b + V3(-s * 0.55, -0.68, -0.36), b + V3(-s * 0.55, -0.68, 0.36), 0.2, sun, seg: 10)
        }
        // Outriggers for the propellers
        for s in [-1, 1] as [Float] {
            let hub = V3(s * 4.3, 0.7, 7.0)
            metal.rod(V3(s * 1.2, 0.5, 6.4), hub, 0.1, brass, seg: 8); metal.rod(V3(s * 1.9, -0.7, 6.6), hub, 0.07, brass, seg: 7); m.rod(V3(s * 1.25, 2.1, 6.2), hub + V3(0, 0.2, 0), 0.03, rope, seg: 5)
            gloss.at(float4x4(translation: hub) * float4x4(simd_quatf(angle: .pi / 2, axis: V3(1, 0, 0)))) { gloss.lathe(.zero, [V2(0, -1.0), V2(0.22, -0.9), V2(0.4, -0.45), V2(0.44, 0.1), V2(0.34, 0.65), V2(0.2, 0.85), V2(0, 0.86)], teal, seg: 18, smooth: true) }
            for k in 0..<32 { let a = Float(k) / 32 * 2 * .pi, b = Float(k + 1) / 32 * 2 * .pi; metal.rod(V3(hub.x + cos(a) * 1.62, hub.y + sin(a) * 1.62, 8.0), V3(hub.x + cos(b) * 1.62, hub.y + sin(b) * 1.62, 8.0), 0.055, brass, seg: 6) }
            for k in 0..<4 { let a = Float(k) * .pi / 2 + .pi / 4; metal.rod(hub, V3(hub.x + cos(a) * 1.62, hub.y + sin(a) * 1.62, 8.0), 0.03, brass, seg: 5) }
        }
    }

    // MARK: Rigging

    private static func rigging(_ m: Mesh, _ metal: Mesh, _ glow: Mesh) {
        let feet: [Float] = [-7.2, -5.2, -1.85, 1.85, 5.2, 7.1]
        for s in [-1, 1] as [Float] {
            var tops: [V3] = []
            for (k, q) in feet.enumerated() {
                let foot = edge(q, s, 1.08)
                for d in [-0.9, 0.9] as [Float] {
                    let tz = q * 1.28 + d, x = s * 2.6, top = V3(x, belly(x, tz) + 0.02, tz)
                    m.rod(foot, top, 0.032, rope, seg: 5); m.lathe(top - V3(0, 0.06, 0), [V2(0, -0.03), V2(0.2, 0), V2(0.2, 0.09)], navy, seg: 8)
                }
                let mid = lerp3(foot, V3(s * 2.6, belly(s * 2.6, q * 1.28), q * 1.28), 0.55); tops.append(mid)
                if k > 0 { // bunting
                    let a = tops[k - 1], b = mid, n = Int(simd_length(b - a) / 0.42)
                    func sag(_ t: Float) -> V3 { lerp3(a, b, t) - V3(0, 0.55 * 4 * t * (1 - t), 0) }
                    for i in 0..<n {
                        let p = sag(Float(i) / Float(n)), q = sag(Float(i + 1) / Float(n)), c = [red, cream, teal, sun][(i + k) % 4].linear, tip = (p + q) / 2 - V3(0, 0.36, 0), f = V3(s, 0.15, 0)
                        m.rod(p, q, 0.016, rope, seg: 4)
                        let e = [p, q, tip], a = e.map { m.v($0, f, c) }, z = e.map { m.v($0, -f, c) }
                        m.tri(a[0], a[1], a[2]); m.tri(z[0], z[1], z[2])
                    }
                }
            }
            // Keel spar under the envelope
            for i in 0..<14 { let a = -9 + Float(i) * 1.3, b = a + 1.3; m.rod(V3(s * 0.7, belly(0.7, a) - 0.12, a), V3(s * 0.7, belly(0.7, b) - 0.12, b), 0.09, wood, seg: 6); if s > 0 { m.rod(V3(-0.7, belly(0.7, a) - 0.12, a), V3(0.7, belly(0.7, a) - 0.12, a), 0.06, wood, seg: 5) } }
        }
    }

    private static func propeller() -> SCNGeometry {
        let m = Mesh()
        m.at(float4x4(simd_quatf(angle: .pi / 2, axis: V3(1, 0, 0)))) { m.lathe(.zero, [V2(0, -0.2), V2(0.2, -0.2), V2(0.2, 0.05), V2(0, 0.32)], brass, seg: 14, smooth: true) }
        for k in 0..<4 {
            m.at(float4x4(simd_quatf(angle: Float(k) * .pi / 2, axis: V3(0, 0, 1)))) {
                for s in [-1, 1] as [Float] { m.loft(6, 2, center: { _, _ in V3(0, 0.8, -s * 3) }) { i, j in let t = Float(i) / 6, w = 0.10 + 0.17 * sin(min(1, t * 1.25) * 2.2), x = Float(j - 1) * w; return V3(x, 0.15 + t * 1.35, x * 0.55 + s * 0.02 * Float(j % 2)) } color: { i, _ in i == 5 ? red : cream } }
            }
        }
        return m.geometry(Materials.gloss)
    }
    /// Points along +y; the breech is at the origin and the muzzle 1.9 m up.
    private static func barrel() -> SCNGeometry {
        let m = Mesh()
        m.lathe(.zero, [V2(0, -0.55), V2(0.12, -0.54), V2(0.16, -0.44), V2(0.3, -0.36), V2(0.42, -0.18), V2(0.42, 0.25)], brass, seg: 24, smooth: true)
        m.lathe(.zero, [V2(0.39, 0.25), V2(0.36, 1.45)], teal, seg: 24)
        for y in [0.25, 0.8, 1.38] as [Float] { m.lathe(V3(0, y, 0), [V2(0.36, -0.07), V2(0.43, -0.05), V2(0.43, 0.05), V2(0.36, 0.07)], brass, seg: 24) }
        m.lathe(.zero, [V2(0.36, 1.45), V2(0.4, 1.62), V2(0.52, 1.86), V2(0.53, 1.92), V2(0.45, 1.92)], brass, seg: 24, smooth: true)
        m.lathe(.zero, [V2(0.45, 1.92), V2(0.33, 1.6), V2(0.31, 0.7), V2(0, 0.7)], dark, seg: 24)
        return m.geometry(Materials.metal)
    }
}

extension Match {
    /// Where the barge is between two simulation steps.
    func bargePoint(_ alpha: Float) -> V3 { barge.from + (barge.to - barge.from) * (barge.t - (1 - alpha) * Match.dt / Match.bargeTime) }
}

extension Mesh {
    /// An open tube: far cheaper than a capsule, for ropes, rails and spars.
    func rod(_ a: V3, _ b: V3, _ r: Float, _ rgb: RGB, seg: Int) {
        let d = safeNormalize(b - a, V3(0, 1, 0)), u = safeNormalize(simd_cross(d, abs(d.y) > 0.9 ? V3(1, 0, 0) : V3(0, 1, 0)), V3(1, 0, 0)), w = simd_cross(d, u), c = rgb.linear
        let ring = (0...seg).map { i -> (UInt32, UInt32) in let t = Float(i) / Float(seg) * 2 * .pi, n = u * cos(t) + w * sin(t); return (v(a + n * r, n, c), v(b + n * r, n, c)) }
        for i in 0..<seg { quad(ring[i].0, ring[i + 1].0, ring[i + 1].1, ring[i].1) }
    }
    /// A grid surface with smooth normals and a flat colour per cell. `center` is a point on the inside, for facing.
    func loft(_ rows: Int, _ cols: Int, center: (Int, Int) -> V3, smoothAcross: Bool = true, point: (Int, Int) -> V3, color: (Int, Int) -> RGB) {
        let w = cols + 1
        var p = [V3](), cellN = [V3]()
        for i in 0...rows { for j in 0...cols { p.append(point(i, j)) } }
        for i in 0..<rows { for j in 0..<cols {
            var n = simd_cross(p[(i + 1) * w + j + 1] - p[i * w + j], p[i * w + j + 1] - p[(i + 1) * w + j])
            let mid = (p[i * w + j] + p[(i + 1) * w + j + 1]) / 2
            if simd_dot(n, mid - center(i, j)) < 0 { n = -n }
            cellN.append(safeNormalize(n, .zero))
        } }
        let closed = simd_length(p[w * (rows / 2)] - p[w * (rows / 2) + cols]) < 1e-3
        func normal(_ i: Int, _ j: Int, _ cj: Int) -> V3 {
            var n = V3.zero
            for a in [i - 1, i] where a >= 0 && a < rows {
                for b in smoothAcross ? [j - 1, j] : [cj] { if b >= 0 && b < cols { n += cellN[a * cols + b] } else if closed { n += cellN[a * cols + (b + cols) % cols] } }
            }
            return safeNormalize(n, V3(0, 1, 0))
        }
        for i in 0..<rows { for j in 0..<cols {
            let c = color(i, j).linear, k = [(i, j), (i, j + 1), (i + 1, j + 1), (i + 1, j)].map { v(p[$0.0 * w + $0.1], normal($0.0, $0.1, j), c) }
            quad(k[0], k[1], k[2], k[3])
        } }
    }
}
