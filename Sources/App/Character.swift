import SceneKit
import simd

/// Everything about how a contender looks. Nothing here changes a match.
struct Outfit: Codable, Hashable {
    var shirt = 0x3F6C8F, pants = 0x3B3F45, helmet = 0xE8E4DA, skin = 0xD9A27A, shoes = 0x5A6068
    var person: Int? = 0   // which face and build
    var hair = 0, hairColor = 0x4A2E1E, beard = 0, top = 1, bottom = 0, head = 0, glasses = true

    static let hairs = ["Swept back", "Ponytail", "Long", "Curls", "Buzz cut", "Shaved"], beards = ["Clean", "Stubble", "Full beard"]
    static let tops = ["T-shirt", "Long sleeve", "Hoodie"], bottoms = ["Trousers", "Shorts"], heads = ["Helmet", "Cap", "Headband", "Nothing"]
    static let skins = [0xF1C6A2, 0xD9A27A, 0xC68B5F, 0xA8704A, 0x8D5A3B, 0x6B4229, 0x4F3020], hairColors = [0x15110F, 0x2A1A12, 0x4A2E1E, 0x6B4423, 0x8A3A1C, 0xC09050, 0xE2C68C, 0x8C8A88, 0xE6E4E0, 0x2A9DA8, 0xD0508A, 0x6A4FC0]
    static let cloth = [0x3F6C8F, 0x2C3442, 0x2A2D33, 0x3B3F45, 0x9A9384, 0xD8D4CA, 0x6B5F4A, 0x4F6B4A, 0x2F5D57, 0x5A4A78, 0x8A3B2E, 0xC9553A, 0xE0B040, 0xB8486C]

    /// Ready-made clothes. They leave your face, hair and skin alone.
    static let kitNames = ["Field", "Street", "Court", "Boardwalk", "Night shift", "Trail", "Varsity", "Marshal"]
    static let presets: [Outfit] = [
        Outfit(), Outfit(shirt: 0x5A4A78, pants: 0x2C3442, helmet: 0xE0B040, shoes: 0xC9C5BC, top: 2, head: 1, glasses: false),
        Outfit(shirt: 0xC9553A, pants: 0x2A2D33, helmet: 0xE8E4DA, shoes: 0xD8D4CA, top: 0, bottom: 1, head: 2, glasses: false), Outfit(shirt: 0xD8D4CA, pants: 0x6B5F4A, helmet: 0x2F5D57, shoes: 0x9A7A4A, top: 0, bottom: 1, head: 1),
        Outfit(shirt: 0x2A2D33, pants: 0x2B2E33, helmet: 0x2F3640, shoes: 0x3A3D44, top: 2, head: 3), Outfit(shirt: 0x4F6B4A, pants: 0x5A5040, helmet: 0xD9762B, shoes: 0x7A3B32, top: 1, head: 0),
        Outfit(shirt: 0x8A3B2E, pants: 0x9A9384, helmet: 0x2C3442, shoes: 0xD8D4CA, top: 1, bottom: 1, head: 1, glasses: false), Outfit(shirt: 0xE0B040, pants: 0x3E4A5C, helmet: 0x7A2F35, shoes: 0x2D4A6A, top: 0, head: 0),
    ]
    mutating func wear(_ k: Outfit) { shirt = k.shirt; pants = k.pants; helmet = k.helmet; shoes = k.shoes; top = k.top; bottom = k.bottom; head = k.head; glasses = k.glasses }
    func wears(_ k: Outfit) -> Bool { var a = self; a.wear(k); return a == self }

    init() {}
    /// A whole new person from a number: the same number always gives the same one.
    init(seed: UInt64) {
        var s = seed &* 0x9E3779B97F4A7C15 &+ 0x632BE59BD9B4E019
        func roll(_ n: Int) -> Int { s ^= s >> 30; s = s &* 0xBF58476D1CE4E5B9; s ^= s >> 27; s = s &* 0x94D049BB133111EB; s ^= s >> 31; return Int(s >> 33) % n }
        wear(Outfit.presets[roll(Outfit.presets.count)])
        shirt = Outfit.cloth[roll(Outfit.cloth.count)]; pants = Outfit.cloth[roll(8)]
        let who = roll(6), man = who % 2 == 1
        person = who; skin = Outfit.skins[roll(Outfit.skins.count)]; hairColor = Outfit.hairColors[roll(9)]
        if Outfit.skins.firstIndex(of: skin)! > 3 { hairColor = Outfit.hairColors[roll(3)] }
        hair = man ? [0, 0, 3, 4, 4, 5][roll(6)] : [0, 1, 1, 2, 2, 3][roll(6)]; beard = man ? roll(3) : 0
    }
    /// Rivals and squadmates.
    static func rival(_ i: Int) -> Outfit { Outfit(seed: UInt64(i + 1)) }

    /// The meshes this look is made of, as named by tools/build_people.py.
    var pieces: [String] {
        var p = ["base", "top\(top)", "bot\(bottom)"]
        let hat = head < 2
        switch hair { case 1: p += ["swept", "tail"]; case 2: p += ["swept", "long"]; case 3: p.append(hat ? "curlsU" : "curls"); case 4: p.append("buzz"); case 5: break; default: p.append("swept") }
        switch head {
        case 0: p.append("helmet"); case 1: p.append("cap")
        case 2: p += hair == 3 ? ["bandBare", "bare"] : hair > 3 ? ["bandBare", "crownBare"] : ["band", "crown"]
        default: p.append("bare")
        }
        if beard == 2 { p.append("beard") }
        if glasses { p.append("glasses") }
        return p
    }
}
extension Outfit {
    init(shirt: Int, pants: Int, helmet: Int, shoes: Int, top: Int, bottom: Int = 0, head: Int, glasses: Bool = true) {
        self.init(); self.shirt = shirt; self.pants = pants; self.helmet = helmet; self.shoes = shoes; self.top = top; self.bottom = bottom; self.head = head; self.glasses = glasses
    }
    /// Profiles saved by an older build know fewer fields; whatever is missing keeps its default. Numbers out of range would name a mesh that is not there.
    init(from d: Decoder) throws {
        self.init(); let c = try d.container(keyedBy: CodingKeys.self)
        func get(_ k: CodingKeys, _ v: inout Int, _ n: Int = .max) { if let x = try? c.decodeIfPresent(Int.self, forKey: k), x >= 0, x < n { v = x } }
        get(.shirt, &shirt); get(.pants, &pants); get(.helmet, &helmet); get(.skin, &skin); get(.shoes, &shoes); get(.hairColor, &hairColor)
        person = nil; var who = -1; get(.person, &who, 6); if who >= 0 { person = who }
        get(.hair, &hair, Outfit.hairs.count); get(.beard, &beard, Outfit.beards.count); get(.top, &top, Outfit.tops.count); get(.bottom, &bottom, Outfit.bottoms.count); get(.head, &head, Outfit.heads.count)
        if let g = try? c.decodeIfPresent(Bool.self, forKey: .glasses) { glasses = g }
    }
}

/// Colourblind-safe team relation: blue for yours, orange for theirs.
enum Relation: Int { case own, friend, enemy
    var hex: Int { [0x35D0FF, 0x35D0FF, 0xFF6B2C][rawValue] }
}

/// A contender: a skinned person whose limbs are solved every frame, so feet plant and both hands hold the blaster.
final class CharacterNode {
    let root = SCNNode()
    let blasterHolder = SCNNode()
    private(set) var blasterNode: SCNNode?
    private let body = SCNNode(), rig: Rig, chute = SCNNode()
    private var pads: [SCNNode] = []
    private var blasterKey = "", phase: Float = 0, clock = Float.random(in: 0...9), crouch: Float = 0, kick: Float = 0, outTime: Float = 0, down: Float = 0, rise: Float = 0, swing: Float = 0, lower: Float = 0, moving: Float = 0, air: Float = 0, aimUp: Float = 0
    private var hurt: Float = 0, hurtSide: Float = 0, face: Float = 0, leanF: Float = 0, leanS: Float = 0, shape = Shape.pistol

    /// A ram-air wing: eleven inflated cells on an arc, dark intakes along the front, lines gathered to two risers.
    private static let chuteGeo: SCNGeometry = {
        let m = Mesh(), cells = 11, sub = 4, loop = 12
        func arc(_ t: Float) -> (V3, V3, Float) { let a = (t - 0.5) * 1.9, up = V3(sin(a), cos(a), 0); return (V3(0, 0.55, 0) + up * 2.75, up, 1 - 0.42 * pow(abs(t - 0.5) * 2, 2.6)) }
        func wing(_ t: Float, _ k: Int) -> V3 {   // k runs from the tail over the top to the nose and back underneath
            let (o, up, chord) = arc(t), u = Float(k) / Float(loop) * 2, x = u <= 1 ? 1 - u : u - 1, puff = 0.72 + 0.28 * pow(abs(sin(t * Float(cells) * .pi)), 0.6)
            let thick = 0.30 * chord * puff * (sqrt(x) * 1.6 - x * 1.6 + (x < 0.02 ? 0.02 : 0)) * 2.2
            return o + up * (u <= 1 ? thick : -thick * 0.30) + V3(0, 0, (x * 1.75 - 0.72) * chord)
        }
        let hues = [RGB(0x169FB0), RGB(0xF6EEDC), RGB(0xE4572E), RGB(0xF6EEDC), RGB(0xFFC531), RGB(0xF6EEDC)]
        m.loft(cells * sub, loop, center: { i, _ in arc(Float(i) / Float(cells * sub)).0 + V3(0, 0, 0.1) }) { wing(Float($0) / Float(cells * sub), $1) } color: { i, k in
            let c = hues[abs(i / sub - cells / 2) % 6]
            return k == loop / 2 ? RGB(0x2B3440) : i % sub == 0 ? c.scaled(0.9) : k >= loop / 2 ? c.scaled(0.82) : c
        }
        for t in [Float(0), 1] { for k in 1..<(loop / 2) { let n = V3(t == 0 ? -1 : 1, -0.3, 0), c = hues[5].scaled(0.9).linear; m.quad(m.v(wing(t, k), n, c), m.v(wing(t, k + 1), n, c), m.v(wing(t, loop - k - 1), n, c), m.v(wing(t, loop - k), n, c)) } }
        for i in 0...cells { let t = Float(i) / Float(cells), s: Float = i * 2 < cells ? -1 : 1; for k in [loop - 2, loop / 2 + 2] { m.rod(V3(s * 0.27, 1.02, -0.12), wing(t, k), 0.007, RGB(0x3A4048), seg: 3) } }
        for s in [-1, 1] as [Float] { m.rod(V3(s * 0.27, 0.90, -0.12), V3(s * 0.27, 1.06, -0.12), 0.022, RGB(0xE4572E), seg: 6); m.rod(V3(s * 0.13, 0.52, 0.04), V3(s * 0.27, 1.04, -0.12), 0.014, RGB(0x2B3440), seg: 5) }
        return m.geometry(Materials.matte)
    }()
    private static let padGeo: SCNGeometry = { let m = Mesh(); m.sphere(.zero, V3(0.15, 0.09, 0.17), RGB(0xE9EEF2), seg: 16, rings: 10); return m.geometry(Materials.gloss) }()

    init(outfit: Outfit, relation: Relation) {
        rig = Rig(outfit: outfit, relation: relation)
        root.addChildNode(body); body.addChildNode(rig.root); body.addChildNode(blasterHolder)
        for (b, s) in [(Rig.leftArm, Float(-1)), (Rig.rightArm, 1)] {
            let n = SCNNode(geometry: Self.padGeo); n.simdPosition = V3(s * 0.02, 0.035, 0); n.isHidden = true; rig.bones[b].addChildNode(n); pads.append(n)
        }
        chute.geometry = Self.chuteGeo; chute.isHidden = true; chute.simdPosition.y = 0.9; root.addChildNode(chute)
    }
    func setBlaster(_ b: Blaster, paint: Paint?) {
        let k = "\(b.spec)-\(b.tier)-\(b.mods.rawValue)-\(paint?.hashValueKey ?? "")"
        guard k != blasterKey else { return }
        blasterKey = k; shape = b.info.shape
        blasterNode?.removeFromParentNode()
        let n = BlasterModel.node(b, paint: paint)
        blasterHolder.addChildNode(n); blasterNode = n
    }
    func fired() { kick = 1 }
    func noodle() { swing = 1 }
    /// The box that carries this Contender's motion. A crawl trails its feet well behind.
    var mover: Mover { Mover(root, V3(0, 1.02, 0), V3(0.75, 0.98, down > 0 || rise > 0 ? 1.2 : 0.85)) }
    /// Rock back from a dart. `from` is where it came from, in the world.
    func flinch(from: V3) { hurt = 1; let d = root.simdConvertVector(safeNormalize(flat(from - root.simdPosition)), from: nil); hurtSide = d.x }

    func update(_ c: Contender, dt: Float, alpha: Float, distance: Float = 0) {
        let p = lerp3(c.prevPos, c.pos, alpha)
        root.simdPosition = p; root.simdOrientation = simd_quatf(angle: c.yaw, axis: V3(0, 1, 0))
        root.isHidden = c.life == .aboard
        if root.isHidden { return }
        clock += dt
        let gliding = c.life == .gliding, k = min(1, dt * 12)
        chute.isHidden = !gliding
        rig.level(c.vest <= 0 ? 0 : min(4, Int(ceil(c.vest / 25)))); rig.detail(distance)
        for n in pads { n.isHidden = c.padding <= 0 }
        kick = max(0, kick - dt * 9); swing = max(0, swing - dt * 3); hurt = max(0, hurt - dt * 3.2)
        let v = flat(c.vel), speed = simd_length(v), fwd = simd_dot(v, flat(direction(yaw: c.yaw, pitch: 0))), side = simd_dot(v, rightOf(yaw: c.yaw))

        var s = Rig.Pose()
        moving += ((speed > (c.life == .downed ? 0.05 : 0.4) ? 1 : 0) - moving) * min(1, dt * 9)
        // Which way your feet travel, as the body sees it
        let way = speed > 0.05 ? V3(side, 0, -fwd) / speed : V3(0, 0, -1)
        // Down: on hands and knees until somebody helps. Each hand moves with the opposite knee.
        if c.life == .downed {
            down += dt; phase = fract(phase + speed * dt / Gait.crawlStride)
            let t = smooth(down * 2.2), sway = sin(phase * 2 * .pi) * moving, breath = sin(clock * 1.7) * 0.006
            func limb(_ i: Int) -> V3 { let g = Gait.crawl(fract(phase + (i == 0 ? 0 : 0.5))); return (way * g.along + V3(0, g.lift, 0)) * moving }
            s.hips = V3(sway * 0.02, lerpf(0.90, 0.50, t), 0.24 * t); s.hipsQ = rx(-1.30 * t) * ry(sway * 0.08)
            s.chestQ = rx(-1.38 * t) * ry(-sway * 0.08); s.headQ = rx(-0.45 * t) * ry(sin(clock * 0.9) * 0.12 * (1 - moving))
            for i in 0..<2 { let x: Float = i == 0 ? -0.12 : 0.12; s.foot[i] = lerp3(V3(x, 0.071, 0), V3(x, 0.08, 0.68) + limb(i), t); s.footQ[i] = rx(-2.85 * t); s.knee[i] = V3(x, -t, -1) }
            rig.legs(&s); s.hips.y += breath; rig.torso(s)
            for (i, x) in [(0, Float(-0.20)), (1, 0.20)] { rig.hand(i, at: lerp3(V3(x * 1.3, 0.80, -0.1), V3(x, 0.03, -0.30) + limb(1 - i), t), fingers: V3(-x * 0.5, -0.05, -1), palm: V3(0, -1, 0), elbow: V3(x * 3, 0.2, 1)) }
            rig.commit(); blasterHolder.isHidden = true; body.simdTransform = matrix_identity_float4x4
            return
        }
        // No longer down: the bones ease from the crawl to whatever comes next, and arrive as `rise` runs out
        if down > 0 { down = 0; rise = 0.35 }
        let settle = rise > dt ? dt / rise : 1; rise = max(0, rise - dt)
        // Out: sit down and wave, then fade. From a crawl, go straight for the sitting pose rather than up and back down.
        if c.life == .out {
            outTime += dt; if settle < 1 { outTime = max(outTime, 1 / 2.2) }
            let t = smooth(min(1, outTime * 2.2))
            s.hips = V3(0, lerpf(0.90, 0.13, t), 0.12 * t); s.hipsQ = rx(0.10 * t)
            s.chestQ = rx(-0.16 * t + sin(clock * 1.7) * 0.02); s.headQ = rx(0.05) * ry(sin(clock * 0.9) * 0.2)
            for i in 0..<2 { let x: Float = i == 0 ? -0.17 : 0.2; s.foot[i] = lerp3(V3(x, 0.071, 0), V3(x, 0.09, i == 0 ? -0.62 : -0.44), t); s.footQ[i] = rx(0.25 * t) * ry(i == 0 ? 0.2 : -0.2); s.knee[i] = V3(x * 1.5, 0.75, -0.6) }
            rig.legs(&s); rig.torso(s)
            rig.hand(1, at: lerp3(V3(0.27, 0.35, -0.30), V3(0.36 + sin(outTime * 9) * 0.09, 1.02, -0.22), t), fingers: V3(sin(outTime * 9) * 0.35, 1, 0), palm: V3(0, 0, -1), elbow: V3(1, -0.7, 0.3))
            rig.hand(0, at: V3(-0.27, lerpf(0.9, 0.16, t), 0.26), fingers: V3(-0.5, -0.3, 0.8), palm: V3(0, -1, -0.2), elbow: V3(-0.8, 0.2, 1))
            rig.commit(settle); blasterHolder.isHidden = true; body.simdTransform = matrix_identity_float4x4
            root.opacity = CGFloat(clampf(4.5 - outTime * 1.6, 0, 1))
            if root.opacity <= 0.01 { root.isHidden = true }
            return
        }
        if outTime > 0 { outTime = 0; root.opacity = 1 }

        crouch += ((c.crouching ? 1 : 0) - crouch) * k
        air += ((c.onGround || c.slide > 0 || c.roll > 0 ? 0 : 1) - air) * min(1, dt * 9)
        aimUp += ((c.aiming ? 1 : 0) - aimUp) * k
        leanF += (clampf(fwd * 0.028, -0.10, 0.20) - leanF) * min(1, dt * 7); leanS += (clampf(side * 0.018, -0.1, 0.1) - leanS) * min(1, dt * 7)
        lower += ((c.sprinting ? 1 : 0) - lower) * min(1, dt * 9)
        let run = clampf((speed - 1.6) / 3.6, 0, 1)
        // Hips turn towards the way you run while the chest keeps aiming
        let heading = speed > 0.4 ? atan2(-side, abs(fwd)) * (fwd < -0.3 ? -1 : 1) : 0
        face += (clampf(heading * 0.75, -0.75, 0.75) - face) * min(1, dt * 8)

        // Gait: each foot is planted for part of the cycle and travels back exactly as fast as the ground
        let stride = 0.95 + 0.33 * speed * (1 - 0.25 * crouch), stance = min(lerpf(0.60, 0.30, run), 0.74 / stride)
        phase = fract(phase + speed * dt / stride)
        let bob = Gait.bob(phase, stance: stance)
        for i in 0..<2 {
            let sx: Float = i == 0 ? -1 : 1, t = fract(phase + (i == 0 ? 0 : 0.5)), reach = stride * stance
            let g = Gait.foot(t, stance: stance, run: run), off = way * reach * g.along, lift = g.lift
            let tip = g.tip * clampf(-way.z * 1.2, -0.6, 1)
            let back = max(0, -tip) * 0.13
            let still = ry(face) .act(V3(sx * lerpf(0.13, 0.17, crouch), 0, i == 0 ? -0.13 - crouch * 0.12 : 0.13 + crouch * 0.16))
            let go = ry(face).act(V3(sx * lerpf(0.10, 0.065, run), 0, 0)) + off + V3(0, lift + back, 0)
            var foot = lerp3(still, go, moving); foot.y += 0.071 + (i == 1 ? crouch * (1 - moving) * 0.09 : 0)
            var q = simd_slerp(ry(face + (i == 0 ? 0.12 : -0.42)) * rx(i == 1 ? -crouch * 0.6 : 0), ry(face) * rx(tip), moving)
            // Airborne, sliding and gliding override the gait
            if air > 0.01 { let f = gliding ? V3(sx * 0.11, 0.12 + sin(clock * 1.7 + sx) * 0.05, 0.10 + sin(clock * 1.3 + sx * 2) * 0.07) : i == 0 ? V3(-0.10, 0.36, -0.18) : V3(0.11, 0.16, 0.26); foot = lerp3(foot, f, air); q = simd_slerp(q, rx(gliding ? -0.7 : -0.45), air) }
            if c.slide > 0 { foot = i == 0 ? V3(-0.10, 0.10, -0.80) : V3(0.16, 0.09, -0.36); q = rx(i == 0 ? 0.35 : 0) }
            if c.roll > 0 { foot = V3(sx * 0.11, 0.42, -0.22); q = rx(-0.4) }
            s.foot[i] = foot; s.footQ[i] = q; s.knee[i] = ry(face).act(V3(sx * lerpf(0.10, 0.30, crouch), 0, -1))
        }
        let sway = sin(phase * 2 * .pi)
        s.hips = V3(leanS * 0.1, 0.945 - 0.035 * moving - 0.045 * run - 0.34 * crouch + bob * (0.012 + 0.030 * run) * moving + sin(clock * 1.6) * 0.003, 0.02)
        s.hipsQ = ry(face + sway * 0.09 * moving) * rz(-sway * 0.035 * moving - leanS * 0.6) * rx(-leanF * 0.5 - crouch * 0.12)
        if c.slide > 0 { s.hips = V3(0, 0.27, 0.05); s.hipsQ = rx(0.55) }
        if gliding { s.hips = V3(0, 0.93, 0); s.hipsQ = rx(-0.15) }

        let low: Float = c.reloading > 0 ? 0.35 : c.eating != nil ? 0.75 : c.meleeTime > 0 ? 0.2 : 0
        let two = Rig.stocked(shape), pitch = gliding ? 0 : clampf(c.pitch, -1.2, 1.2)
        let blade = (two ? -0.50 : -0.22) * (1 - lower * 0.6)      // supporting shoulder leads
        s.chestQ = ry(blade - sway * 0.07 * run) * rx(pitch * 0.38 - leanF - crouch * 0.16 - 0.05 + hurt * 0.24) * rz(-leanS * 0.8 + hurt * hurtSide * 0.18)
        s.headQ = rx(clampf(pitch * 0.85, -0.7, 0.7) - 0.02 + hurt * 0.20) * rz(two ? -0.10 * (1 - lower) * (0.5 + aimUp * 0.5) : 0) * ry(-0.05 * (1 - lower))
        if c.slide > 0 { s.chestQ = ry(blade) * rx(0.28 + pitch * 0.3) }
        if c.roll > 0 { s.hips = V3(0, 0.62, 0.05); s.hipsQ = rx(-0.35); s.chestQ = rx(-0.95); s.headQ = rx(-1.2) }
        rig.legs(&s); rig.torso(s)

        blasterHolder.isHidden = gliding || settle < 1
        if gliding {
            for (i, sx) in [(0, Float(-1)), (1, 1)] { rig.hand(i, at: V3(sx * 0.27, 1.86 + sin(clock * 1.1 + sx) * 0.03, -0.12), fingers: V3(sx * 0.1, 1, 0.1), palm: V3(0, -0.15, -1), elbow: V3(sx, -0.3, 0.2)) }
        } else {
            // Shouldered, or at arm's length for a sidearm; across the body in a sprint
            let q0 = rx(pitch + kick * 0.09 - low * 0.8 + sin(swing * .pi) * 0.9 + hurt * 0.12)
            let carry = ry(0.75) * rx(-0.42) * rz(0.12), q = simd_slerp(q0, carry, lower)
            let off = lerp3(two ? V3(0.145, -0.055 + aimUp * 0.045, -0.335) : V3(0.055, -0.02 + aimUp * 0.05, -0.43), V3(0.13, -0.24, -0.25), max(lower, low * 0.5))
            let pivot = rig.chest(V3(0, 1.40, 0)) * V3(0.4, 1, 1)
            let at = pivot + simd_slerp(q0, simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), lower).act(off + V3(0, 0, kick * 0.045)) + V3(0, sway * sway * 0.012 * run, 0)
            blasterHolder.simdPosition = at; blasterHolder.simdOrientation = q
            Self.animate(blasterNode, c.blaster, dt)
            let slide = blasterNode?.childNode(withName: "slide", recursively: false)?.simdPosition.z ?? 0
            var off2: (V3, Float)? = nil
            if c.reloading > 0 { let w = 0.5 - 0.5 * cos(clock * 6.5); off2 = (rig.chest(V3(-0.02, 1.12, -0.20)), w) }
            if c.eating != nil { off2 = (rig.head(V3(-0.02, 1.60, -0.19)), 0.75 + 0.25 * sin(clock * 9)) }
            rig.hold(shape, at: at, q, slide: slide, away: off2)
        }
        rig.commit(settle)
        if c.roll > 0 {
            let t = 1 - c.roll / 0.42, f = flat(direction(yaw: c.yaw, pitch: 0)), r = rightOf(yaw: c.yaw), d = V3(simd_dot(c.rollDir, r), 0, -simd_dot(c.rollDir, f))
            let q = simd_quatf(angle: -t * 2 * .pi, axis: safeNormalize(simd_cross(d, V3(0, 1, 0)), V3(1, 0, 0))), o = V3(0, 0.62, 0)
            body.simdOrientation = q; body.simdPosition = V3(0, 0.50, 0) - q.act(o)
        } else { body.simdOrientation = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1); body.simdPosition = .zero }
    }

    /// Slides rack, flywheels spin, tanks fill.
    static func animate(_ n: SCNNode?, _ b: Blaster, _ dt: Float) {
        guard let n else { return }
        if let s = n.childNode(withName: "slide", recursively: false) {
            var z: Float = 0
            switch b.info.mech {
            case .springer: if b.needsPrime { let t = clampf(1 - b.cooldown / b.cycle, 0, 1); z = sin(clampf((t - 0.2) / 0.7, 0, 1) * .pi) * 0.075 }
            case .airTank: z = -abs(sin(b.charge * 9)) * 0.05 * (b.charge < 1 ? 1 : 0)
            case .bow: z = b.charge * 0.16
            case .flywheel: z = b.cooldown > 0 ? 0.02 : 0
            }
            s.simdPosition.z = z
            s.opacity = b.info.mech == .bow && b.mag == 0 ? 0.4 : 1
        }
        if let s = n.childNode(withName: "spin", recursively: false) {
            let zAxis = b.info.shape == .minigun || b.info.shape == .revolver
            let rate: Float = b.info.mech == .flywheel ? b.charge * (zAxis ? 22 : 40) : 0
            if b.info.shape == .revolver { s.simdOrientation = simd_quatf(angle: Float(b.mag) * .pi / 3 + (b.needsPrime ? clampf(b.cooldown / b.cycle, 0, 1) * .pi / 3 : 0), axis: V3(0, 0, 1)) }
            else { s.simdOrientation = s.simdOrientation * simd_quatf(angle: rate * dt, axis: zAxis ? V3(0, 0, 1) : V3(1, 0, 0)) }
        }
    }
}
extension Paint { var hashValueKey: String { "\(body).\(accent).\(trim).\(pattern).\(finish)" } }

