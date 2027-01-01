import SceneKit
import simd

struct Paint: Codable, Equatable {
    var body = 0xF2A541, accent = 0x24C8DB, trim = 0x2B2F3A
    var pattern = 0        // 0 two-tone, then the wrap patterns 20...24
    var finish = 0         // 0 gloss 1 matte 2 metallic 3 clear
    static let patterns = ["Two-tone", "Hazard", "Splatter", "Fade", "Checker", "Galaxy"]
    static let finishes = ["Gloss", "Matte", "Metallic", "Clear"]
    static let swatches = [0xF2A541, 0xE4572E, 0xE63946, 0xF28482, 0xD65DB1, 0x7B4FA6, 0x2D6CDF, 0x24C8DB, 0x2A9D8F, 0x80B918, 0xFFD166, 0xF7F3EA, 0x8E9AA6, 0x2B2F3A]
}

enum TierColor {
    static let hex = [0xBFC7D1, 0x5FD068, 0x3FA7FF, 0xB06CFF, 0xFFC531]
    static func rgb(_ t: Int) -> RGB { RGB(hex[t]) }
}

/// Procedural foam blasters. Barrel points down -z, grip at the origin. Original designs throughout.
enum BlasterModel {
    static let defaults: [Int: Paint] = {
        let sets: [(Int, Int)] = [(0xF2A541, 0x2D6CDF), (0xE4572E, 0xF7F3EA), (0x2D6CDF, 0xFFD166), (0xC4824A, 0xF7F3EA), (0xF7F3EA, 0xE63946), (0xD65DB1, 0x24C8DB), (0x24C8DB, 0xF2A541), (0xE63946, 0xFFD166), (0x80B918, 0x7B4FA6),
                                  (0xF28482, 0x7A4B33), (0x2A9D8F, 0xF2A541), (0xE63946, 0xF7F3EA), (0xFFD166, 0xE63946), (0x5C7CFA, 0xF7F3EA), (0x7B4FA6, 0x80B918), (0xF7F3EA, 0x2D6CDF), (0x2A9D8F, 0xFFD166), (0xE4572E, 0x24C8DB), (0x8C5E3C, 0x24C8DB), (0xFFC531, 0xE63946), (0x7B4FA6, 0xFFC531), (0x2D6CDF, 0xFF8A2B)]
        return Dictionary(uniqueKeysWithValues: sets.enumerated().map { ($0, Paint(body: $1.0, accent: $1.1)) })
    }()
    private struct Key: Hashable { var spec: Int, tier: Int, mods: Int, body: Int, accent: Int, trim: Int, pattern: Int, finish: Int }
    private struct Parts { var body: SCNGeometry, slide: SCNGeometry?, spin: SCNGeometry?, glow: SCNGeometry?, spinAt: V3 }
    private static var cache: [Key: Parts] = [:]
    private static let lock = NSLock()

    static func node(_ b: Blaster, paint: Paint? = nil) -> SCNNode {
        let p = paint ?? defaults[b.spec]!
        let key = Key(spec: b.spec, tier: b.tier, mods: b.mods.rawValue, body: p.body, accent: p.accent, trim: p.trim, pattern: p.pattern, finish: p.finish)
        lock.lock(); var parts = cache[key]; lock.unlock()
        if parts == nil {
            parts = make(b, p)
            lock.lock(); if cache.count > 260 { cache.removeAll() }; cache[key] = parts; lock.unlock()
        }
        let n = SCNNode(geometry: parts!.body), pt = parts!
        if let g = pt.slide { let c = SCNNode(geometry: g); c.name = "slide"; n.addChildNode(c) }
        if let g = pt.spin { let c = SCNNode(geometry: g); c.name = "spin"; c.simdPosition = pt.spinAt; n.addChildNode(c) }
        if let g = pt.glow { n.addChildNode(SCNNode(geometry: g)) }
        return n
    }

    private static func make(_ b: Blaster, _ p: Paint) -> Parts {
        let body = Mesh(), slide = Mesh(), spin = Mesh(), glow = Mesh()
        let c1 = RGB(p.body), c2 = RGB(p.accent), t = RGB(p.trim), dark = RGB(0x23262E), foam = RGB(0xFF7A2F), steel = RGB(0xB9C2CC), white = RGB(0xF7F3EA), lite = t.scaled(1.5)
        for m in [body, slide, spin] { m.made([(steel, .steel), (foam, .foam)]) }
        let quarter = Float.pi / 2
        var spinAt = V3.zero
        func wrap(_ m: Mesh, _ f: () -> Void) { if p.pattern > 0 { m.pattern = Float(19 + p.pattern); m.accent = Mesh.pack(c2) }; f(); m.pattern = 0; m.accent = 0 }
        /// Stippled rubber (16) or fine ribbing (17), for whatever is drawn inside.
        func feel(_ m: Mesh, _ k: Float, _ f: () -> Void) { m.pattern = k; f(); m.pattern = 0 }
        func bx(_ x: Float, _ y: Float, _ z: Float, _ w: Float, _ h: Float, _ d: Float, _ c: RGB, _ bv: Float = 0.012) { body.box(V3(x, y, z), V3(w, h, d), c, bevel: bv) }
        /// A rounded strip of trim or accent along the barrel's direction.
        func bar(_ x: Float, _ y: Float, _ z: Float, _ w: Float, _ h: Float, _ d: Float, _ c: RGB, _ r: Float = 0.006) { body.pill(V3(x, y, z), V3(w, h, d), c, r: r, end: 0.004) }
        /// The moulded body: rounded along its length, and split into sections at `cuts` with a dark seam between them.
        func shell(_ x: Float, _ y: Float, _ z: Float, _ w: Float, _ h: Float, _ d: Float, _ bv: Float = 0.018, cuts: [Float] = []) {
            let z0 = z - d / 2, z1 = z + d / 2, gap: Float = 0.0032
            let edges: [Float] = [z0] + cuts.filter { $0 > z0 + 0.02 && $0 < z1 - 0.02 }.sorted() + [z1]
            if edges.count > 2 { body.box(V3(x, y, z), V3(w - 0.006, h - 0.006, d - 0.012), dark, bevel: 0.003) }
            wrap(body) {
                for i in 0..<(edges.count - 1) {
                    let a = edges[i] + (i > 0 ? gap / 2 : 0), e = edges[i + 1] - (i < edges.count - 2 ? gap / 2 : 0)
                    body.pill(V3(x, y, (a + e) / 2), V3(w, h, e - a), c1, r: bv, end: 0.0045)
                }
            }
        }
        func grip(_ z: Float = 0.02, _ y: Float = -0.075) {
            // Sculpted along its own length: a swell for the palm, a flared heel, and a cap in the accent colour
            body.at(float4x4(translation: V3(0, y, z)) * float4x4(simd_quatf(angle: 0.28, axis: V3(1, 0, 0))) * float4x4(simd_quatf(angle: -quarter, axis: V3(1, 0, 0)))) {
                feel(body, 16) {
                    body.hull([Mesh.Rib(-0.074, 0.000, 0.047, 0.067, 0.017), Mesh.Rib(-0.050, -0.001, 0.045, 0.062, 0.018), Mesh.Rib(-0.010, -0.002, 0.047, 0.064, 0.019), Mesh.Rib(0.035, 0.000, 0.046, 0.062, 0.018), Mesh.Rib(0.075, 0.000, 0.044, 0.062, 0.014)], t, seg: 4, smooth: true)
                }
                for i in 0..<4 { let u = -0.046 + Float(i) * 0.026; body.hull([Mesh.Rib(u - 0.0045, 0.0, 0.047, 0.064, 0.019), Mesh.Rib(u, 0.0, 0.051, 0.068, 0.02), Mesh.Rib(u + 0.0045, 0.0, 0.047, 0.064, 0.019)], lite, seg: 3, smooth: true, caps: false) }
                body.hull([Mesh.Rib(-0.084, 0, 0.042, 0.062, 0.016), Mesh.Rib(-0.080, 0, 0.050, 0.070, 0.019), Mesh.Rib(-0.073, 0, 0.050, 0.070, 0.019)], c2, seg: 4)
            }
            body.torus(V3(0, y + 0.047, z - 0.066), R: 0.034, r: 0.0055, axis: 0, from: .pi, to: 2 * .pi, c2, seg: 12, pipe: 6, squash: 0.78)        // guard
            body.capsule(V3(0, y + 0.074, z - 0.054), V3(0, y + 0.048, z - 0.060), 0.0068, foam, r2: 0.0055, seg: 6); body.at(float4x4(translation: V3(0, y + 0.043, z - 0.065)) * float4x4(simd_quatf(angle: 0.7, axis: V3(1, 0, 0)))) { body.box(.zero, V3(0.011, 0.016, 0.009), foam, bevel: 0.003) }      // trigger
        }
        func screws(_ pts: [(Float, Float)], _ w: Float) { for (z, y) in pts { for s in [-1, 1] as [Float] { body.screw(V3(s * w, y, z), side: s, boss: c1.scaled(0.78), head: steel) } } }
        func muzzle(_ z: Float, _ y: Float, r: Float = 0.026) { body.tube(V3(0, y, z), r: r, len: 0.05, foam, seg: 20, hollow: r * 0.62); body.tube(V3(0, y, z + 0.012), r: r + 0.0035, len: 0.008, foam.scaled(0.86), seg: 20, bevel: 0.002) }
        func stock(_ z: Float, _ y: Float = 0) {
            bar(0, y + 0.014, z + 0.075, 0.032, 0.036, 0.17, t, 0.011)
            body.capsule(V3(0, y - 0.006, z + 0.025), V3(0, y - 0.066, z + 0.150), 0.009, t, seg: 8)
            wrap(body) { body.hull([Mesh.Rib(z + 0.138, y - 0.020, 0.034, 0.096, 0.012), Mesh.Rib(z + 0.156, y - 0.025, 0.046, 0.130, 0.016), Mesh.Rib(z + 0.197, y - 0.025, 0.046, 0.134, 0.016)], c1) }
            bx(0, y - 0.025, z + 0.168, 0.05, 0.05, 0.02, dark, 0.004)        // a window through the shoulder piece
            feel(body, 16) { body.hull([Mesh.Rib(z + 0.197, y - 0.025, 0.050, 0.138, 0.018), Mesh.Rib(z + 0.209, y - 0.025, 0.050, 0.138, 0.018), Mesh.Rib(z + 0.214, y - 0.025, 0.042, 0.126, 0.014)], dark) }
            body.torus(V3(0, y - 0.097, z + 0.172), R: 0.010, r: 0.003, axis: 0, steel, seg: 10, pipe: 5)        // sling loop
        }
        func mag(_ z: Float, _ h: Float, _ w: Float = 0.036) {
            let seat = float4x4(translation: V3(0, -0.03 - h / 2, z)) * float4x4(simd_quatf(angle: -0.12, axis: V3(1, 0, 0)))
            body.at(seat * float4x4(simd_quatf(angle: -quarter, axis: V3(1, 0, 0)))) {
                feel(body, 17) { body.hull([Mesh.Rib(-h / 2, 0, w, 0.062, 0.009), Mesh.Rib(h / 2, 0, w, 0.062, 0.009)], c2) }
                body.hull([Mesh.Rib(-h / 2 - 0.009, 0, w + 0.004, 0.064, 0.01), Mesh.Rib(-h / 2 - 0.005, 0, w + 0.008, 0.07, 0.012), Mesh.Rib(-h / 2 + 0.002, 0, w + 0.008, 0.07, 0.012)], t)
            }
            body.at(seat) {
                for s in [-1, 1] as [Float] { body.box(V3(s * w / 2, -0.008, 0), V3(0.003, h - 0.05, 0.02), dark, bevel: 0.001) }       // a slot down each side, to count what is left
                for i in 0..<Int(h / 0.026) { body.tube(V3(0, h / 2 - 0.02 - Float(i) * 0.026, 0), r: 0.0095, len: 0.066, foam, seg: 10) }
            }
        }
        /// A toy accessory rail: a strip with teeth.
        func rail(_ y: Float, _ z0: Float, _ z1: Float, w: Float = 0.022) {
            bar(0, y, (z0 + z1) / 2, w, 0.008, abs(z1 - z0), t, 0.003)
            body.row(V3(0, y + 0.006, min(z0, z1) + 0.008), V3(0, y + 0.006, max(z0, z1) - 0.008), count: max(2, Int(abs(z1 - z0) / 0.024)), V3(w, 0.006, 0.010), lite, bevel: 0.0015)
        }
        /// Slots cut through the shell to let the motor breathe: dark bars that show on both sides.
        func vents(_ y: Float, _ z0: Float, _ z1: Float, _ w: Float, count: Int, h: Float = 0.026) { body.row(V3(0, y, z0), V3(0, y, z1), count: count, V3(w * 2 + 0.002, h, 0.0055), dark, bevel: 0.001) }
        /// The cage round a pair of flywheels: a ring on each side with the wheels showing through.
        func cage(_ at: V3, _ w: Float, r: Float = 0.036) {
            for s in [-1, 1] as [Float] {
                body.stud(V3(s * w, at.y, at.z), side: s, [V2(r + 0.008, 0), V2(r + 0.006, 0.006), V2(r, 0.006), V2(r - 0.002, 0.001)], c2, seg: 18)
                body.stud(V3(s * w, at.y, at.z), side: s, [V2(0.009, 0), V2(0.009, 0.008), V2(0, 0.008)], steel, seg: 8)
                for k in 0..<3 { let a = Float(k) * 2.094 + 0.5; body.at(float4x4(translation: V3(s * (w + 0.0035), at.y, at.z)) * float4x4(simd_quatf(angle: a, axis: V3(1, 0, 0)))) { body.box(V3(0, r / 2 + 0.003, 0), V3(0.005, r - 0.004, 0.006), c2, bevel: 0) } }
            }
        }
        /// Two flywheels on one axle across the blaster, with foam tyres.
        func wheels(_ gap: Float, r: Float) {
            spin.at(float4x4(simd_quatf(angle: quarter, axis: V3(0, 0, 1)))) {
                for s in [-1, 1] as [Float] { spin.cylinder(V3(0, s * gap, 0), r: r, h: 0.014, steel, seg: 18, bevel: 0.003); spin.cylinder(V3(0, s * gap, 0), r: r + 0.002, h: 0.007, foam, seg: 18); spin.box(V3(0, s * (gap + 0.008), 0), V3(r * 1.6, 0.004, 0.012), foam, bevel: 0) }
            }
        }
        /// A round badge moulded into each side.
        func badge(_ y: Float, _ z: Float, _ w: Float, r: Float = 0.013) {
            for s in [-1, 1] as [Float] { body.stud(V3(s * w, y, z), side: s, [V2(r, 0), V2(r, 0.0025), V2(r * 0.8, 0.004), V2(0, 0.004)], white, seg: 14); body.stud(V3(s * w, y, z), side: s, [V2(r * 0.5, 0.004), V2(r * 0.42, 0.0055), V2(0, 0.0055)], c2, seg: 8) }
        }
        let feed = b.mods.contains(.feed)
        var top: Float = 0.05, tip: Float = -0.3, back: Float = 0.06, half: Float = 0.026, railed = false

        switch b.info.shape {
        case .pistol:
            let fly = b.info.mech == .flywheel
            shell(0, 0.005, -0.07, 0.052, 0.075, 0.24, cuts: [-0.115]); bar(0, 0.0, -0.09, 0.056, 0.02, 0.2, c2, 0.007); bar(0, -0.036, -0.135, 0.03, 0.014, 0.1, t, 0.005); grip()
            wrap(slide) { slide.pill(V3(0, 0.055, -0.05), V3(0.044, 0.032, 0.16), c2, r: 0.012, end: 0.005) }
            slide.row(V3(0, 0.056, 0.003), V3(0, 0.056, 0.027), count: 5, V3(0.048, 0.028, 0.0028), t, bevel: 0.001)
            slide.torus(V3(0, 0.055, 0.046), R: 0.013, r: 0.0042, axis: 0, foam, seg: 12, pipe: 6)        // the ring you pull to prime it
            slide.box(V3(0, 0.073, -0.05), V3(0.012, 0.004, 0.1), t, bevel: 0.0015)
            if fly { cage(V3(0, 0.012, -0.13), 0.026, r: 0.026); vents(0.02, -0.03, -0.06, 0.026, count: 3, h: 0.02) } else { vents(0.026, -0.16, -0.135, 0.026, count: 3, h: 0.014) }
            muzzle(-0.21, 0.012)
            if b.info.family == .ball {
                body.sphere(V3(0, 0.085, -0.12), V3(0.075, 0.07, 0.09), c1.scaled(1.1), seg: 18, rings: 11); body.cylinder(V3(0, 0.122, -0.12), r: 0.016, h: 0.008, t, seg: 12, bevel: 0.002)
                for i in 0..<3 { body.sphere(V3(Float(i - 1) * 0.022, 0.11, -0.12), V3(repeating: 0.03), RGB(0xFFE14D), seg: 10, rings: 6) }
            }
            screws([(0.02, 0.022), (-0.16, 0.024)], 0.026); top = 0.072; tip = -0.23; half = 0.027
        case .revolver:
            shell(0, 0.01, 0.0, 0.05, 0.085, 0.12); bar(0, 0.05, -0.13, 0.022, 0.018, 0.2, c2); bar(0, -0.035, -0.1, 0.028, 0.02, 0.16, t); grip()
            bx(0, 0.008, -0.045, 0.03, 0.07, 0.012, dark, 0.003); body.tube(V3(0, 0.008, -0.1), r: 0.007, len: 0.13, steel, seg: 8)      // the shield behind the cylinder, and its axle
            spinAt = V3(0, 0.008, -0.1)
            spin.tube(.zero, r: 0.05, len: 0.085, c2, seg: 24, bevel: 0.006)
            for i in 0..<6 {
                let a = Float(i) * .pi / 3, f = a + .pi / 6
                spin.tube(V3(cos(a) * 0.031, sin(a) * 0.031, -0.025), r: 0.0125, len: 0.05, foam, seg: 10)
                spin.capsule(V3(cos(f) * 0.05, sin(f) * 0.05, -0.03), V3(cos(f) * 0.05, sin(f) * 0.05, 0.02), 0.007, c2.scaled(0.7), seg: 6)       // flutes between the chambers
            }
            spin.tube(V3(0, 0, 0.044), r: 0.044, len: 0.004, t, seg: 20, bevel: 0.001)
            body.tube(V3(0, 0.035, -0.2), r: 0.022, len: 0.12, c1, seg: 20); body.bands(V3(0, 0.035, 0), r: 0.0245, from: -0.155, to: -0.235, count: 3, width: 0.008, c2, seg: 20); muzzle(-0.27, 0.035, r: 0.024)
            slide.box(V3(0, 0.062, 0.055), V3(0.016, 0.034, 0.02), t, bevel: 0.005); slide.box(V3(0, 0.082, 0.066), V3(0.02, 0.008, 0.024), lite, bevel: 0.003)       // hammer and its spur
            screws([(0.03, 0.035), (0.03, -0.02)], 0.025); top = 0.06; tip = -0.29; half = 0.026
        case .rifle:
            shell(0, 0.0, -0.09, 0.056, 0.085, 0.34, cuts: [-0.015, -0.165]); bar(0, 0.034, -0.12, 0.06, 0.02, 0.36, c2, 0.007); grip(); stock(0.08)
            let fly = b.info.mech == .flywheel
            rail(0.047, 0.0, -0.2); railed = true; badge(-0.006, 0.045, 0.028, r: 0.011)
            if fly {
                spinAt = V3(0, 0.0, -0.21); wheels(0.032, r: 0.036); cage(V3(0, 0.0, -0.21), 0.028); vents(0.002, -0.125, -0.155, 0.028, count: 3, h: 0.022)
                mag(-0.1, feed ? 0.2 : 0.15); body.tube(V3(0, 0.006, -0.32), r: 0.027, len: 0.14, c1, seg: 20); feel(body, 17) { body.tube(V3(0, 0.006, -0.325), r: 0.0295, len: 0.08, c2, seg: 20, bevel: 0.004) }
            } else {
                body.tube(V3(0, 0.012, -0.33), r: 0.024, len: 0.22, c1, seg: 20); body.tube(V3(0, -0.032, -0.31), r: 0.017, len: feed ? 0.3 : 0.22, steel, seg: 14)
                bx(0, -0.01, -0.425, 0.03, 0.07, 0.014, t, 0.005)       // the band that ties the two tubes together
                vents(0.004, -0.19, -0.235, 0.028, count: 3, h: 0.022)
                if b.info.key == "lever" {
                    slide.torus(V3(0, -0.098, -0.02), R: 0.058, r: 0.0065, axis: 0, steel, seg: 18, pipe: 6, squash: 0.36)       // the loop your fingers go through
                    slide.box(V3(0, -0.06, -0.075), V3(0.014, 0.03, 0.012), steel, bevel: 0.004)
                    for i in 0..<2 { body.tube(V3(0, 0.03, -0.265 - Float(i) * 0.06), r: 0.0275, len: 0.012, c2, seg: 20, bevel: 0.003) }
                } else {
                    wrap(slide) { feel(slide, p.pattern > 0 ? Float(19 + p.pattern) : 16) { slide.tube(V3(0, -0.028, -0.31), r: 0.034, len: 0.12, c2, seg: 18, bevel: 0.01) } }
                    slide.bands(V3(0, -0.028, 0), r: 0.037, from: -0.355, to: -0.267, count: 5, width: 0.008, t, seg: 18)
                }
                if b.info.splits { for s in [-1, 0, 1] as [Float] { body.tube(V3(s * 0.03, 0.03 + (s == 0 ? 0.022 : 0), -0.42), r: 0.014, len: 0.1, RGB(0xFFD54A), seg: 14, hollow: 0.009) }; body.tube(V3(0, 0.03, -0.385), r: 0.046, len: 0.012, c2, seg: 20, bevel: 0.003) }
            }
            muzzle(fly ? -0.4 : -0.45, 0.008); screws([(0.02, 0.0), (-0.06, 0.02), (-0.2, -0.02)], 0.028); top = 0.048; tip = fly ? -0.42 : -0.47; back = 0.28; half = 0.03
        case .long:
            shell(0, 0, -0.08, 0.052, 0.08, 0.36, cuts: [0.0, -0.17]); bar(0, 0.0, -0.28, 0.046, 0.05, 0.2, c2, 0.014); grip(); stock(0.09)
            bar(0, 0.042, 0.19, 0.03, 0.02, 0.1, c2, 0.008)       // cheek rest
            body.tube(V3(0, 0.014, -0.52), r: 0.02, len: 0.5, c1, seg: 20); body.bands(V3(0, 0.014, 0), r: 0.026, from: -0.42, to: -0.7, count: 4, width: 0.03, c2, seg: 20); muzzle(-0.77, 0.014, r: 0.027); mag(-0.08, feed ? 0.14 : 0.09)
            for k in 0..<4 { let a = Float(k) * quarter + .pi / 4; body.capsule(V3(cos(a) * 0.02, 0.014 + sin(a) * 0.02, -0.44), V3(cos(a) * 0.02, 0.014 + sin(a) * 0.02, -0.5), 0.004, c1.scaled(0.72), seg: 5) }       // flutes
            slide.tube(V3(0, 0.03, 0.06), r: 0.013, len: 0.1, steel, seg: 14); slide.box(V3(0.045, 0.028, 0.05), V3(0.06, 0.012, 0.012), steel, bevel: 0.003); slide.sphere(V3(0.078, 0.028, 0.05), V3(repeating: 0.028), foam, seg: 12, rings: 7)
            for s in [-1, 1] as [Float] { body.capsule(V3(s * 0.012, -0.02, -0.42), V3(s * 0.03, -0.035, -0.58), 0.006, t, seg: 8); body.sphere(V3(s * 0.03, -0.036, -0.582), V3(0.016, 0.012, 0.02), foam, seg: 8, rings: 5) }
            bx(0, -0.014, -0.42, 0.034, 0.02, 0.03, t, 0.006); vents(0.012, -0.2, -0.33, 0.023, count: 5, h: 0.018)
            screws([(0.03, 0.0), (-0.14, 0.02)], 0.026); top = 0.045; tip = -0.79; back = 0.3; half = 0.028
        case .drum:
            shell(0, 0.005, -0.1, 0.066, 0.1, 0.36, cuts: [-0.02, -0.215]); bar(0, 0.045, -0.1, 0.07, 0.022, 0.38, c2, 0.008); grip(); stock(0.08)
            let R: Float = feed ? 0.1 : 0.085
            body.at(float4x4(simd_quatf(angle: quarter, axis: V3(0, 0, 1)))) { body.cylinder(V3(-0.11, 0, -0.13), r: R, h: 0.075, c2, seg: 28, bevel: 0.012); body.cylinder(V3(-0.11, 0, -0.13), r: 0.03, h: 0.085, foam, seg: 16, bevel: 0.004); feel(body, 17) { body.cylinder(V3(-0.11, 0, -0.13), r: R + 0.003, h: 0.03, c2.scaled(0.82), seg: 28, bevel: 0.004) } }
            for s in [-1, 1] as [Float] {
                for i in 0..<8 { let a = Float(i) * .pi / 4; body.stud(V3(s * 0.0375, -0.11 + cos(a) * R * 0.66, -0.13 + sin(a) * R * 0.66), side: s, [V2(0.0095, 0), V2(0.0095, 0.004), V2(0.005, 0.0065), V2(0, 0.0065)], foam, seg: 7) }       // the darts, seen end on
            }
            body.box(V3(-0.047, -0.11, -0.13), V3(0.012, 0.016, 0.016), steel, bevel: 0.003); body.box(V3(-0.058, -0.11, -0.13), V3(0.005, 0.07, 0.022), steel, bevel: 0.002)       // the key that winds it
            spinAt = V3(0, 0.005, -0.23); wheels(0.038, r: 0.042); cage(V3(0, 0.005, -0.23), 0.033, r: 0.04)
            body.tube(V3(0, 0.01, -0.36), r: 0.034, len: 0.18, c1, seg: 22); body.bands(V3(0, 0.01, 0), r: 0.038, from: -0.3, to: -0.405, count: 4, width: 0.012, t, seg: 22)
            rail(0.06, 0.0, -0.2, w: 0.026); railed = true
            muzzle(-0.47, 0.01, r: 0.034); feel(body, 16) { body.pill(V3(0, -0.05, -0.33), V3(0.03, 0.09, 0.034), t, r: 0.012, end: 0.004) }; screws([(0.02, 0), (-0.05, 0.03)], 0.033); top = 0.062; tip = -0.49; back = 0.28; half = 0.036
        case .wide:
            shell(0, 0, -0.06, 0.08, 0.08, 0.24, cuts: [-0.045]); grip(); stock(0.06); bar(0, 0.02, -0.06, 0.086, 0.018, 0.22, c2, 0.007)
            let n = b.info.pellets > 1 ? 3 : 2, r: Float = n == 3 ? 0.02 : 0.034
            for i in 0..<n { let x = (Float(i) - Float(n - 1) / 2) * r * 2.15; body.tube(V3(x, 0.012, -0.27), r: r, len: 0.22, c1, seg: 18); body.tube(V3(x, 0.012, -0.385), r: r + 0.004, len: 0.04, foam, seg: 18, hollow: r * 0.72) }
            bar(0, 0.012, -0.345, r * 2.15 * Float(n - 1) + r * 2 + 0.012, r * 2 + 0.01, 0.014, t, r + 0.004); bar(0, 0.012, -0.2, r * 2.15 * Float(n - 1) + r * 2 + 0.012, r * 2 + 0.01, 0.014, t, r + 0.004)       // clamps that hold the barrels side by side
            wrap(slide) { feel(slide, p.pattern > 0 ? Float(19 + p.pattern) : 16) { slide.pill(V3(0, -0.032, -0.27), V3(0.085, 0.042, 0.13), c2, r: 0.016, end: 0.006) } }
            slide.row(V3(0, -0.032, -0.315), V3(0, -0.032, -0.225), count: 5, V3(0.089, 0.034, 0.005), t, bevel: 0.002)
            bx(0, 0.052, 0.03, 0.02, 0.03, 0.022, t, 0.006); bx(0, 0.07, 0.04, 0.026, 0.008, 0.026, lite, 0.003)       // one hammer for all of them
            screws([(0.03, 0), (-0.13, 0.01)], 0.04); top = 0.042; tip = -0.41; back = 0.27; half = 0.04
        case .cannon:
            shell(0, 0.0, -0.06, 0.08, 0.1, 0.28, cuts: [-0.03]); grip(); stock(0.08)
            body.tube(V3(0, 0.02, -0.32), r: 0.05, len: 0.28, c1, seg: 26); body.bands(V3(0, 0.02, 0), r: 0.054, from: -0.22, to: -0.42, count: 3, width: 0.016, c2, seg: 26)
            body.at(float4x4(translation: V3(0, 0.02, -0.48)) * float4x4(simd_quatf(angle: -quarter, axis: V3(1, 0, 0)))) { body.lathe(.zero, [V2(0.05, -0.02), V2(0.062, 0.02), V2(0.078, 0.05), V2(0.086, 0.06), V2(0.078, 0.06), V2(0.058, 0.02), V2(0.045, -0.015)], foam, seg: 26, smooth: true) }
            body.capsule(V3(0, -0.06, -0.16), V3(0, -0.06, -0.36), 0.038, c2, seg: 18); body.bands(V3(0, -0.06, 0), r: 0.0395, from: -0.17, to: -0.35, count: 2, width: 0.012, t, seg: 18)
            body.capsule(V3(0.03, -0.035, -0.14), V3(0.03, 0.0, -0.1), 0.007, dark, seg: 6)       // the hose from the tank
            // Pressure gauge, facing up at you
            body.cylinder(V3(0.055, 0.03, -0.02), r: 0.026, h: 0.014, t, seg: 16, bevel: 0.003); body.cylinder(V3(0.055, 0.033, -0.02), r: 0.021, h: 0.012, white, seg: 16)
            body.box(V3(0.055, 0.0395, -0.027), V3(0.003, 0.002, 0.018), RGB(0xE63946), bevel: 0); for k in 0..<5 { let a = Float(k) * 0.6 - 1.2; body.box(V3(0.055 + sin(a) * 0.017, 0.0393, -0.02 - cos(a) * 0.017), V3(0.003, 0.0015, 0.003), dark, bevel: 0) }
            body.stud(V3(0.04, 0.0, -0.02), side: 1, [V2(0.012, 0), V2(0.012, 0.016), V2(0, 0.016)], t, seg: 10)
            wrap(slide) { feel(slide, p.pattern > 0 ? Float(19 + p.pattern) : 16) { slide.tube(V3(0, -0.06, -0.3), r: 0.046, len: 0.09, t, seg: 18, bevel: 0.01) } }; slide.bands(V3(0, -0.06, 0), r: 0.048, from: -0.33, to: -0.27, count: 4, width: 0.007, lite, seg: 18)
            screws([(0.04, 0.02), (-0.15, 0.03)], 0.04); top = 0.07; tip = -0.54; back = 0.29; half = 0.042
        case .hopper:
            shell(0, 0, -0.08, 0.062, 0.09, 0.3, cuts: [0.0, -0.13]); grip(); stock(0.07); bar(0, -0.01, -0.1, 0.066, 0.02, 0.3, c2, 0.007)
            body.sphere(V3(0, 0.12, -0.07), V3(0.13, feed ? 0.15 : 0.11, 0.17), c2, seg: 24, rings: 14); body.cylinder(V3(0, 0.06, -0.07), r: 0.03, h: 0.05, t, seg: 16, bevel: 0.004)
            body.torus(V3(0, 0.118, -0.07), R: 0.066, r: 0.004, axis: 1, t, seg: 24, pipe: 5, squash: 1.3)       // the seam where the lid screws on
            for i in 0..<9 { let a = Float(i) * 0.7; body.sphere(V3(cos(a) * 0.036, 0.168 + (feed ? 0.016 : 0) - 0.01 * Float(i % 2), -0.07 + sin(a) * 0.05), V3(repeating: 0.034), i % 3 == 0 ? RGB(0xE63946) : RGB(0xFFE14D), seg: 10, rings: 6) }
            spinAt = V3(0, 0, -0.19); wheels(0.036, r: 0.036); cage(V3(0, 0, -0.19), 0.031, r: 0.034)
            body.tube(V3(0, 0.008, -0.3), r: 0.03, len: 0.16, c1, seg: 22); body.bands(V3(0, 0.008, 0), r: 0.033, from: -0.27, to: -0.34, count: 3, width: 0.01, c2, seg: 22); muzzle(-0.39, 0.008, r: 0.032)
            vents(0.012, -0.03, -0.075, 0.031, count: 3); screws([(0.02, 0), (-0.05, -0.02)], 0.031); top = 0.05; tip = -0.42; back = 0.28; half = 0.033
        case .minigun:
            shell(0, 0, 0.02, 0.12, 0.13, 0.28, 0.03, cuts: [-0.03, 0.1]); bar(0, 0.0, 0.02, 0.126, 0.024, 0.2, c2, 0.008)
            body.capsule(V3(0, 0.094, -0.075), V3(0, 0.094, 0.085), 0.015, t, seg: 10); feel(body, 16) { body.tube(V3(0, 0.094, 0.005), r: 0.018, len: 0.09, t, seg: 12, bevel: 0.004) }; bx(0, 0.07, -0.08, 0.03, 0.05, 0.02, t, 0.007); bx(0, 0.07, 0.09, 0.03, 0.05, 0.02, t, 0.007); grip(0.1, -0.1)
            body.tube(V3(0, 0, -0.125), r: 0.074, len: 0.03, t, seg: 24, bevel: 0.005)       // the collar the barrels turn in
            vents(0.03, 0.05, 0.085, 0.06, count: 3, h: 0.04)
            spinAt = V3(0, 0, -0.3)
            for i in 0..<6 { let a = Float(i) * .pi / 3; spin.tube(V3(cos(a) * 0.042, sin(a) * 0.042, 0), r: 0.018, len: 0.36, i % 2 == 0 ? c2 : c1, seg: 12, hollow: 0.011) }
            for z in [-0.14, 0.02, 0.14] as [Float] { spin.tube(V3(0, 0, z), r: 0.07, len: 0.018, t, seg: 24, bevel: 0.004) }; spin.tube(V3(0, 0, -0.172), r: 0.066, len: 0.014, foam, seg: 24, bevel: 0.003); spin.tube(V3(0, 0, -0.06), r: 0.02, len: 0.25, steel, seg: 10)
            body.at(float4x4(translation: V3(-0.11, -0.05, 0.02))) { body.cylinder(.zero, r: 0.085, h: 0.17, c2, seg: 26, bevel: 0.014); feel(body, 17) { body.cylinder(.zero, r: 0.088, h: 0.09, c2.scaled(0.84), seg: 26, bevel: 0.004) }; body.cylinder(V3(0, 0.088, 0), r: 0.05, h: 0.012, t, seg: 18, bevel: 0.003); body.torus(V3(0, 0.098, 0), R: 0.02, r: 0.005, axis: 2, steel, seg: 10, pipe: 5) }
            for i in 0..<6 { body.sphere(V3(-0.1 + Float(i) * 0.014, 0.045 + sin(Float(i) * 0.6) * 0.02, -0.03), V3(repeating: 0.03), RGB(0xFFE14D), seg: 10, rings: 6) }
            screws([(0.13, -0.04), (0.13, 0.04), (-0.09, -0.04)], 0.061); top = 0.11; tip = -0.5; back = 0.16; half = 0.062
        case .gatling:
            let blue = RGB(0x2D6CDF)
            shell(0, 0, 0.03, 0.11, 0.13, 0.26, 0.028, cuts: [0.075]); bar(0, 0.0, 0.03, 0.116, 0.022, 0.24, c2, 0.008); body.tube(V3(0, 0, -0.115), r: 0.07, len: 0.05, t, seg: 24, bevel: 0.006); grip(0.1, -0.1)
            for i in 0..<4 { for s in [-1, 1] as [Float] { bx(s * 0.054, 0.036, -0.06 + Float(i) * 0.018, 0.008, 0.034, 0.008, dark, 0.002) } }      // motor vents
            for z in [-0.07, 0.09] as [Float] { bx(0, 0.085, z, 0.026, 0.06, 0.022, c1, 0.008) }; body.capsule(V3(0, 0.115, -0.085), V3(0, 0.115, 0.105), 0.014, c2, seg: 12); feel(body, 16) { body.tube(V3(0, 0.115, 0.01), r: 0.017, len: 0.1, t, seg: 12, bevel: 0.004) }      // carry handle
            for s in [-1, 1] as [Float] { bx(s * 0.04, 0.0, 0.185, 0.018, 0.022, 0.07, c2, 0.007) }; feel(body, 16) { bx(0, 0.0, 0.218, 0.098, 0.026, 0.018, c2, 0.009) }      // rear handle
            bx(0, -0.075, -0.13, 0.03, 0.022, 0.18, t, 0.007); feel(body, 16) { body.pill(V3(0, -0.12, -0.2), V3(0.032, 0.09, 0.036), t, r: 0.013, end: 0.004) }      // the front grip hangs from a fixed arm, clear of the barrels
            spinAt = V3(0, 0, -0.36)
            for i in 0..<6 {
                let a = Float(i) * .pi / 3, x = cos(a), y = sin(a)
                spin.tube(V3(x * 0.04, y * 0.04, 0), r: 0.017, len: 0.46, c2, seg: 12)
                spin.tube(V3(x * 0.048, y * 0.048, -0.262), r: 0.016, len: 0.045, foam, seg: 12, hollow: 0.01)
                spin.at(float4x4(translation: V3(0, 0, -0.19)) * float4x4(simd_quatf(angle: a + .pi / 6, axis: V3(0, 0, 1)))) { spin.box(V3(0.0735, 0, 0), V3(0.008, 0.02, 0.075), c2, bevel: 0.003) }
            }
            for z in [-0.06, 0.03, 0.12] as [Float] { spin.tube(V3(0, 0, z), r: 0.064, len: 0.02, t, seg: 24, bevel: 0.004) }
            spin.tube(V3(0, 0, -0.19), r: 0.075, len: 0.12, t, seg: 26, bevel: 0.008); spin.tube(V3(0, 0, -0.247), r: 0.066, len: 0.012, c2, seg: 24)
            // A bundle of spare darts on the left, tips forward
            func dart(_ m: Mesh, _ a: V3, _ d: V3) { m.capsule(a, a + d * 0.058, 0.0095, blue, seg: 8); m.capsule(a + d * 0.056, a + d * 0.07, 0.0105, foam, seg: 8) }
            body.tube(V3(-0.1, 0.0, 0.03), r: 0.05, len: 0.07, t, seg: 20)
            for i in 0..<14 { let a = Float(i) * .pi / 7; dart(body, V3(-0.1 + cos(a) * 0.056, sin(a) * 0.056, 0.065), V3(0, 0, -1)) }
            for i in 0..<7 { let a = Float(i) * .pi / 3.5; dart(body, V3(-0.1 + cos(a) * 0.03, sin(a) * 0.03, 0.045), V3(0, 0, -1)) }
            // The belt: down, round and back up. It is the slide, so it shakes as it feeds.
            let leg: Float = feed ? 0.15 : 0.1, bend: Float = 0.045, links = Int((leg * 2 + bend * .pi) / 0.0235)
            for i in 0...links {
                let u = Float(i) / Float(links) * (leg * 2 + bend * .pi)
                var y = -0.055 - u, z = 0.03 + bend, turn: Float = 0
                if u > leg + bend * .pi { y = -0.055 - leg + (u - leg - bend * .pi); z = 0.03 - bend; turn = .pi }
                else if u > leg { turn = (u - leg) / bend; y = -0.055 - leg - sin(turn) * bend; z = 0.03 + cos(turn) * bend }
                dart(slide, V3(-0.065, y, z), V3(-1, 0, 0))
                slide.at(float4x4(translation: V3(-0.09, y, z)) * float4x4(simd_quatf(angle: -turn, axis: V3(1, 0, 0)))) { slide.box(.zero, V3(0.026, 0.02, 0.024), c2, bevel: 0.004) }
            }
            screws([(0.12, -0.035), (0.12, 0.04), (-0.07, -0.035)], 0.055); top = 0.125; tip = -0.64; back = 0.23; half = 0.058
        case .discPistol, .discRifle:
            let rifle = b.info.shape == .discRifle, L: Float = rifle ? 0.34 : 0.22, zc: Float = -0.12 - (rifle ? 0.06 : 0), D: Float = rifle ? 0.3 : 0.2
            shell(0, 0, -0.05 - (rifle ? 0.04 : 0), rifle ? 0.062 : 0.056, 0.07, L, cuts: rifle ? [-0.02] : []); grip()
            body.pill(V3(0, 0.024, zc), V3(0.125, 0.03, D), c2, r: 0.013, end: 0.006); body.box(V3(0, 0.024, tipZ(rifle)), V3(0.13, 0.036, 0.03), foam, bevel: 0.01); body.box(V3(0, 0.024, tipZ(rifle) - 0.0155), V3(0.108, 0.014, 0.002), dark, bevel: 0)
            for s in [-1, 1] as [Float] { body.box(V3(s * 0.063, 0.024, zc), V3(0.003, 0.008, D - 0.06), dark, bevel: 0.001) }       // the slot a disc rides along
            for i in 0..<(feed ? 7 : 5) { body.cylinder(V3(0, 0.052 + Float(i) * 0.012, -0.08), r: 0.042, h: 0.009, i % 2 == 0 ? RGB(0xFF7A2F) : RGB(0xFFE14D), seg: 22, bevel: 0.003) }
            for s in [-1, 1] as [Float] { body.capsule(V3(s * 0.046, 0.03, -0.08), V3(s * 0.046, 0.12, -0.08), 0.005, t, seg: 6); body.capsule(V3(0, 0.03, -0.08 + s * 0.046), V3(0, 0.12, -0.08 + s * 0.046), 0.005, t, seg: 6) }
            body.torus(V3(0, 0.042, -0.08), R: 0.047, r: 0.005, axis: 1, t, seg: 22, pipe: 5)
            wrap(slide) { slide.box(V3(0, 0.05, 0.02), V3(0.05, 0.02, 0.05), t, bevel: 0.007) }; slide.row(V3(0, 0.061, 0.005), V3(0, 0.061, 0.035), count: 4, V3(0.046, 0.004, 0.004), lite, bevel: 0.001)
            if rifle {
                stock(0.09)
                if b.info.mech == .flywheel { spinAt = V3(0, 0.024, -0.24); for s in [-1, 1] as [Float] { spin.cylinder(V3(s * 0.05, 0.02, 0), r: 0.02, h: 0.012, steel, seg: 14, bevel: 0.002); body.cylinder(V3(s * 0.05, 0.042, -0.24), r: 0.024, h: 0.006, t, seg: 14, bevel: 0.002) } }
                else { bx(0, -0.045, -0.2, 0.036, 0.03, 0.11, t, 0.01) }
            }
            let pins: [(Float, Float)] = rifle ? [(0.02, 0.0), (-0.16, -0.005)] : [(0.02, 0.0)]; screws(pins, rifle ? 0.031 : 0.028); top = 0.13; tip = rifle ? -0.35 : -0.24; back = rifle ? 0.29 : 0.06; half = 0.031
        case .launcher:
            body.tube(V3(0, 0.05, -0.1), r: 0.075, len: 0.8, c1, seg: 28, hollow: 0.062); for z in [-0.42, -0.1, 0.25] as [Float] { body.tube(V3(0, 0.05, z), r: 0.082, len: 0.04, c2, seg: 28, bevel: 0.008) }
            body.tube(V3(0, 0.05, -0.49), r: 0.08, len: 0.02, foam, seg: 28, bevel: 0.005, hollow: 0.064)
            body.at(float4x4(translation: V3(0, 0.05, -0.5)) * float4x4(simd_quatf(angle: -quarter, axis: V3(1, 0, 0)))) { body.lathe(.zero, [V2(0.056, -0.05), V2(0.056, 0.05), V2(0.046, 0.085), V2(0.03, 0.11), V2(0.012, 0.126), V2(0, 0.13)], foam, seg: 22, smooth: true) }
            grip(-0.02, -0.08); grip(-0.22, -0.08); slide.capsule(V3(0.09, 0.02, 0.05), V3(0.09, 0.02, 0.2), 0.025, t, seg: 12); slide.bands(V3(0.09, 0.02, 0), r: 0.027, from: 0.08, to: 0.17, count: 4, width: 0.008, lite, seg: 12)
            bx(-0.09, 0.09, -0.1, 0.02, 0.07, 0.06, t, 0.007); body.torus(V3(-0.09, 0.14, -0.1), R: 0.018, r: 0.004, axis: 2, foam, seg: 14, pipe: 5)       // a ring to sight through
            feel(body, 16) { bar(0, -0.03, 0.2, 0.07, 0.03, 0.14, dark, 0.012) }       // where it rests on your shoulder
            body.capsule(V3(0.05, -0.01, 0.0), V3(0.085, 0.02, 0.05), 0.008, dark, seg: 6)
            top = 0.14; tip = -0.63; back = 0.3; half = 0.05
        case .bow:
            grip(0, -0.06); wrap(body) { body.at(float4x4(translation: V3(0, 0.03, -0.03)) * float4x4(simd_quatf(angle: -quarter, axis: V3(1, 0, 0)))) { body.hull([Mesh.Rib(-0.062, 0, 0.032, 0.05, 0.012), Mesh.Rib(-0.04, 0, 0.04, 0.06, 0.014), Mesh.Rib(0, -0.004, 0.036, 0.05, 0.014), Mesh.Rib(0.04, 0, 0.04, 0.06, 0.014), Mesh.Rib(0.062, 0, 0.032, 0.05, 0.012)], c1, smooth: true) } }
            bx(0, 0.046, -0.062, 0.03, 0.006, 0.02, t, 0.002)       // the rest the dart lies on
            for s in [-1, 1] as [Float] {
                body.capsule(V3(0, 0.03 + s * 0.05, -0.04), V3(0, 0.03 + s * 0.24, -0.09), 0.02, c1, r2: 0.014, seg: 12); body.capsule(V3(0, 0.03 + s * 0.24, -0.09), V3(0, 0.03 + s * 0.37, 0.0), 0.014, c2, r2: 0.009, seg: 12)
                body.torus(V3(0, 0.03 + s * 0.24, -0.09), R: 0.017, r: 0.004, axis: 0, t, seg: 10, pipe: 5)
                for x in [-1, 1] as [Float] { body.stud(V3(x * 0.004, 0.03 + s * 0.372, 0.002), side: x, [V2(0.017, 0), V2(0.017, 0.004), V2(0.006, 0.006), V2(0, 0.006)], foam, seg: 12) }       // a wheel at each tip for the string
                slide.capsule(V3(0, 0.03 + s * 0.37, 0.0), V3(0, 0.03, 0.04), 0.0035, white, seg: 5)
            }
            slide.tube(V3(0, 0.03, -0.14), r: 0.012, len: 0.36, RGB(0x4CC9F0), seg: 12)
            slide.at(float4x4(translation: V3(0, 0.03, -0.32)) * float4x4(simd_quatf(angle: -quarter, axis: V3(1, 0, 0)))) { slide.lathe(.zero, [V2(0.014, -0.03), V2(0.026, -0.02), V2(0.028, 0.012), V2(0.02, 0.026), V2(0.008, 0.032), V2(0, 0.033)], foam, seg: 14, smooth: true) }
            for k in 0..<3 { let a = Float(k) * 2.094 + quarter; slide.box(V3(cos(a) * 0.02, 0.03 + sin(a) * 0.02, 0.012), V3(abs(cos(a)) * 0.022 + 0.003, abs(sin(a)) * 0.022 + 0.003, 0.05), foam, bevel: 0.001) }       // fletching
            top = 0.1; tip = -0.35; back = 0.03; half = 0.02
        }
        // Mods are visible on the blaster
        if b.mods.contains(.barrel) && b.info.shape != .bow && !b.info.shape.rotary { body.tube(V3(0, 0.01, tip - 0.05), r: 0.03, len: 0.12, t, seg: 20, hollow: 0.02); body.tube(V3(0, 0.01, tip - 0.08), r: 0.034, len: 0.02, c2, seg: 20); body.bands(V3(0, 0.01, 0), r: 0.0315, from: tip - 0.02, to: tip - 0.06, count: 3, width: 0.006, lite, seg: 20) }
        let lift: Float = railed ? 0.008 : 0
        if b.mods.contains(.scope) {
            body.tube(V3(0, top + 0.04, -0.03), r: 0.024, len: 0.14, dark, seg: 20); body.tube(V3(0, top + 0.04, -0.1), r: 0.032, len: 0.04, t, seg: 20); body.tube(V3(0, top + 0.04, 0.035), r: 0.028, len: 0.02, t, seg: 20); body.tube(V3(0, top + 0.04, -0.121), r: 0.027, len: 0.004, RGB(0x6FE3FF), seg: 20, bevel: 0)
            body.cylinder(V3(0, top + 0.068, -0.03), r: 0.009, h: 0.012, foam, seg: 10, bevel: 0.002); for z in [-0.055, -0.005] as [Float] { bx(0, top + 0.012, z, 0.02, 0.024, 0.018, t, 0.004) }
        } else if b.info.shape != .launcher && b.info.shape != .bow {
            // Sights stand on whatever is under them: the deck of a disc blaster, the housing of a rotary one, the top of the rest
            let disc = b.info.shape == .discPistol || b.info.shape == .discRifle, fz: Float = disc ? tip + 0.04 : b.info.shape.rotary ? -0.075 : tip * 0.55, rz: Float = disc ? 0.048 : 0.03
            let fy = (disc ? 0.039 : top) + lift, ry = (disc ? 0.035 : top) + lift
            bx(0, fy + 0.008, fz, 0.008, 0.02, 0.014, foam, 0.002); for s in [-1, 1] as [Float] { bx(s * 0.01, fy + 0.004, fz, 0.004, 0.014, 0.018, t, 0.0015) }       // a post between two ears
            for s in [-1, 1] as [Float] { bx(s * 0.009, ry + 0.006, rz, 0.008, 0.016, 0.012, t, 0.003) }; bx(0, ry, rz, 0.026, 0.006, 0.014, t, 0.002)       // and a notch to line it up in
        }
        if b.mods.contains(.grip) && b.info.shape != .bow { feel(body, 16) { body.pill(V3(0, -0.07, tip * 0.62), V3(0.03, 0.08, 0.034), c2, r: 0.012, end: 0.004) }; bx(0, -0.112, tip * 0.62, 0.034, 0.008, 0.038, t, 0.003) }
        if b.mods.contains(.power) { for s in [-1, 1] as [Float] { glow.box(V3(s * (half + 0.004), 0.02, -0.12), V3(0.004, 0.014, 0.07), RGB(0x7CF5FF), bevel: 0.001) } }
        // Tier band: never hidden by a wrap
        let tc = TierColor.rgb(b.tier)
        for s in [-1, 1] as [Float] { glow.box(V3(s * (half + 0.002), -0.012, -0.02), V3(0.006, 0.014, 0.1), tc, bevel: 0.002) }

        let mat = [Materials.gloss, Materials.plasticMatte, Materials.plasticMetal, Materials.plasticClear][p.finish]
        _ = back
        return Parts(body: body.geometry(mat), slide: slide.isEmpty ? nil : slide.geometry(p.finish == 3 ? Materials.gloss : mat), spin: spin.isEmpty ? nil : spin.geometry(Materials.gloss), glow: glow.isEmpty ? nil : glow.geometry(Materials.glow), spinAt: spinAt)
    }
    private static func tipZ(_ rifle: Bool) -> Float { rifle ? -0.335 : -0.225 }

    /// Where foam leaves the barrel, in the model's own space. Matches the tips drawn in `make`.
    static func muzzle(_ b: Blaster) -> V3 {
        var m = bore(b)
        if b.mods.contains(.barrel) && b.info.shape != .bow && !b.info.shape.rotary { m.z -= 0.10 }
        return m
    }
    private static func bore(_ b: Blaster) -> V3 {
        switch b.info.shape {
        case .pistol: return V3(0, 0.012, -0.235)
        case .revolver: return V3(0, 0.035, -0.295)
        case .rifle: return V3(0, 0.010, b.info.mech == .flywheel ? -0.425 : -0.475)
        case .long: return V3(0, 0.014, -0.795)
        case .drum: return V3(0, 0.010, -0.495)
        case .wide: return V3(0, 0.012, -0.405)
        case .cannon: return V3(0, 0.020, -0.540)
        case .hopper: return V3(0, 0.008, -0.415)
        case .minigun: return V3(0, 0.042, -0.480)
        case .gatling: return V3(0, 0.048, -0.645)
        case .discPistol: return V3(0, 0.024, -0.240)
        case .discRifle: return V3(0, 0.024, -0.350)
        case .launcher: return V3(0, 0.050, -0.630)
        case .bow: return V3(0, 0.030, -0.200)
        }
    }
    /// How far forward the muzzle is, for effects.
    static func length(_ s: Shape) -> Float { switch s { case .pistol, .revolver, .discPistol: return 0.25; case .long: return 0.79; case .gatling: return 0.64; case .launcher: return 0.6; default: return 0.45 } }
}
