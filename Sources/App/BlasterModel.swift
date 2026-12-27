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
        let c1 = RGB(p.body), c2 = RGB(p.accent), t = RGB(p.trim), dark = RGB(0x23262E), foam = RGB(0xFF7A2F), steel = RGB(0xB9C2CC)
        var spinAt = V3.zero
        func wrap(_ m: Mesh, _ f: () -> Void) { if p.pattern > 0 { m.pattern = Float(19 + p.pattern); m.accent = Mesh.pack(c2) }; f(); m.pattern = 0; m.accent = 0 }
        func bx(_ x: Float, _ y: Float, _ z: Float, _ w: Float, _ h: Float, _ d: Float, _ c: RGB, _ bv: Float = 0.012) { body.box(V3(x, y, z), V3(w, h, d), c, bevel: bv) }
        func shell(_ x: Float, _ y: Float, _ z: Float, _ w: Float, _ h: Float, _ d: Float, _ bv: Float = 0.018) { wrap(body) { body.box(V3(x, y, z), V3(w, h, d), c1, bevel: bv) } }
        func grip(_ z: Float = 0.02, _ y: Float = -0.075) {
            body.at(float4x4(translation: V3(0, y, z)) * float4x4(simd_quatf(angle: 0.28, axis: V3(1, 0, 0)))) {
                body.box(.zero, V3(0.046, 0.15, 0.062), t, bevel: 0.016)
                for i in 0..<4 { body.box(V3(0, -0.045 + Float(i) * 0.026, 0), V3(0.05, 0.009, 0.066), t.scaled(1.5), bevel: 0.003) }
            }
            bx(0, y + 0.03, z - 0.075, 0.016, 0.012, 0.07, c2, 0.004); bx(0, y + 0.052, z - 0.106, 0.016, 0.05, 0.012, c2, 0.004)   // guard
            bx(0, y + 0.058, z - 0.055, 0.014, 0.04, 0.014, foam, 0.005)                                                              // trigger
        }
        func screws(_ pts: [(Float, Float)], _ w: Float) { for (z, y) in pts { for s in [-1, 1] as [Float] { body.sphere(V3(s * w, y, z), V3(0.006, 0.014, 0.014), steel, seg: 8, rings: 4) } } }
        func muzzle(_ z: Float, _ y: Float, r: Float = 0.026) { body.tube(V3(0, y, z), r: r, len: 0.05, foam, hollow: r * 0.62) }
        func stock(_ z: Float, _ y: Float = 0) { bx(0, y + 0.01, z + 0.07, 0.034, 0.05, 0.16, t, 0.012); shell(0, y - 0.025, z + 0.17, 0.046, 0.13, 0.06, 0.016); bx(0, y - 0.025, z + 0.205, 0.05, 0.135, 0.014, dark, 0.006) }
        func mag(_ z: Float, _ h: Float, _ w: Float = 0.036) {
            body.at(float4x4(translation: V3(0, -0.03 - h / 2, z)) * float4x4(simd_quatf(angle: -0.12, axis: V3(1, 0, 0)))) {
                body.box(.zero, V3(w, h, 0.062), c2, bevel: 0.01)
                for i in 0..<Int(h / 0.026) { body.tube(V3(0, h / 2 - 0.02 - Float(i) * 0.026, 0), r: 0.0095, len: 0.066, foam, seg: 8) }
            }
        }
        let feed = b.mods.contains(.feed)
        var top: Float = 0.05, tip: Float = -0.3, back: Float = 0.06, half: Float = 0.026

        switch b.info.shape {
        case .pistol:
            shell(0, 0.005, -0.07, 0.052, 0.075, 0.24); bx(0, 0.0, -0.09, 0.056, 0.02, 0.2, c2, 0.005); grip()
            wrap(slide) { slide.box(V3(0, 0.055, -0.05), V3(0.044, 0.032, 0.16), c2, bevel: 0.01) }
            for i in 0..<4 { slide.box(V3(0, 0.056, 0.005 + Float(i) * 0.008), V3(0.048, 0.03, 0.003), t, bevel: 0.001) }
            muzzle(-0.21, 0.012); if b.info.family == .ball { body.sphere(V3(0, 0.085, -0.12), V3(0.075, 0.07, 0.09), c1.scaled(1.1)); for i in 0..<3 { body.sphere(V3(Float(i - 1) * 0.022, 0.11, -0.12), V3(repeating: 0.03), RGB(0xFFE14D), seg: 8, rings: 5) } }
            screws([(0.02, 0.015), (-0.16, 0.02)], 0.027); top = 0.072; tip = -0.23; half = 0.027
        case .revolver:
            shell(0, 0.01, 0.0, 0.05, 0.085, 0.12); bx(0, 0.05, -0.13, 0.022, 0.018, 0.2, c2); bx(0, -0.035, -0.1, 0.028, 0.02, 0.16, t); grip()
            spinAt = V3(0, 0.008, -0.1)
            spin.tube(.zero, r: 0.05, len: 0.085, c2, seg: 18)
            for i in 0..<6 { let a = Float(i) * .pi / 3; spin.tube(V3(cos(a) * 0.031, sin(a) * 0.031, -0.025), r: 0.0125, len: 0.05, foam, seg: 8) }
            body.tube(V3(0, 0.035, -0.2), r: 0.022, len: 0.12, c1); muzzle(-0.27, 0.035, r: 0.024)
            slide.box(V3(0, 0.062, 0.055), V3(0.016, 0.034, 0.02), t, bevel: 0.005); top = 0.06; tip = -0.29; half = 0.026
        case .rifle:
            shell(0, 0.0, -0.09, 0.056, 0.085, 0.34); bx(0, 0.034, -0.12, 0.06, 0.02, 0.36, c2, 0.006); grip(); stock(0.08)
            let fly = b.info.mech == .flywheel
            if fly {
                spinAt = V3(0, 0.0, -0.21); spin.at(float4x4(simd_quatf(angle: .pi / 2, axis: V3(0, 0, 1)))) { for s in [-1, 1] as [Float] { spin.cylinder(V3(0, s * 0.032, 0), r: 0.036, h: 0.014, steel, seg: 16); spin.box(V3(0, s * 0.041, 0), V3(0.058, 0.004, 0.012), foam, bevel: 0) } }
                mag(-0.1, feed ? 0.2 : 0.15); body.tube(V3(0, 0.006, -0.32), r: 0.027, len: 0.14, c1)
            } else {
                body.tube(V3(0, 0.012, -0.33), r: 0.024, len: 0.22, c1); body.tube(V3(0, -0.032, -0.31), r: 0.017, len: feed ? 0.3 : 0.22, steel)
                if b.info.key == "lever" { slide.box(V3(0, -0.1, -0.02), V3(0.014, 0.012, 0.11), steel, bevel: 0.004); slide.box(V3(0, -0.075, -0.075), V3(0.014, 0.05, 0.012), steel, bevel: 0.004); slide.box(V3(0, -0.075, 0.035), V3(0.014, 0.05, 0.012), steel, bevel: 0.004) }
                else { wrap(slide) { slide.tube(V3(0, -0.028, -0.31), r: 0.034, len: 0.12, c2, bevel: 0.01) }; for i in 0..<5 { slide.tube(V3(0, -0.028, -0.355 + Float(i) * 0.022), r: 0.037, len: 0.008, t, bevel: 0.002) } }
                if b.info.splits { for s in [-1, 0, 1] as [Float] { body.tube(V3(s * 0.03, 0.03 + (s == 0 ? 0.022 : 0), -0.42), r: 0.014, len: 0.1, RGB(0xFFD54A), hollow: 0.009) } }
            }
            muzzle(fly ? -0.4 : -0.45, 0.008); screws([(0.02, 0.0), (-0.06, 0.02), (-0.2, -0.02)], 0.029); top = 0.048; tip = fly ? -0.42 : -0.47; back = 0.28; half = 0.03
        case .long:
            shell(0, 0, -0.08, 0.052, 0.08, 0.36); bx(0, 0.0, -0.28, 0.046, 0.05, 0.2, c2); grip(); stock(0.09)
            body.tube(V3(0, 0.014, -0.52), r: 0.02, len: 0.5, c1); body.tube(V3(0, 0.014, -0.52), r: 0.026, len: 0.03, c2); muzzle(-0.77, 0.014, r: 0.027); mag(-0.08, feed ? 0.14 : 0.09)
            slide.tube(V3(0, 0.03, 0.06), r: 0.013, len: 0.1, steel); slide.box(V3(0.045, 0.028, 0.05), V3(0.06, 0.012, 0.012), steel, bevel: 0.003); slide.sphere(V3(0.078, 0.028, 0.05), V3(repeating: 0.028), foam, seg: 8, rings: 5)
            for s in [-1, 1] as [Float] { body.capsule(V3(s * 0.012, -0.02, -0.42), V3(s * 0.03, -0.035, -0.58), 0.006, t) }
            screws([(0.03, 0.0), (-0.14, 0.02)], 0.027); top = 0.045; tip = -0.79; back = 0.3; half = 0.028
        case .drum:
            shell(0, 0.005, -0.1, 0.066, 0.1, 0.36); bx(0, 0.045, -0.1, 0.07, 0.022, 0.38, c2, 0.006); grip(); stock(0.08)
            body.at(float4x4(simd_quatf(angle: .pi / 2, axis: V3(0, 0, 1)))) { body.cylinder(V3(-0.11, 0, -0.13), r: feed ? 0.1 : 0.085, h: 0.075, c2, seg: 22, bevel: 0.012); body.cylinder(V3(-0.11, 0, -0.13), r: 0.03, h: 0.085, foam, seg: 14, bevel: 0.004) }
            spinAt = V3(0, 0.005, -0.23); spin.at(float4x4(simd_quatf(angle: .pi / 2, axis: V3(0, 0, 1)))) { for s in [-1, 1] as [Float] { spin.cylinder(V3(0, s * 0.038, 0), r: 0.042, h: 0.014, steel, seg: 16); spin.box(V3(0, s * 0.047, 0), V3(0.07, 0.004, 0.014), foam, bevel: 0) } }
            body.tube(V3(0, 0.01, -0.36), r: 0.034, len: 0.18, c1); for i in 0..<4 { body.tube(V3(0, 0.01, -0.3 - Float(i) * 0.035), r: 0.038, len: 0.012, t) }
            muzzle(-0.47, 0.01, r: 0.034); bx(0, -0.05, -0.33, 0.03, 0.09, 0.034, t); screws([(0.02, 0), (-0.05, 0.03)], 0.034); top = 0.062; tip = -0.49; back = 0.28; half = 0.036
        case .wide:
            shell(0, 0, -0.06, 0.08, 0.08, 0.24); grip(); stock(0.06); bx(0, 0.02, -0.06, 0.086, 0.018, 0.22, c2, 0.005)
            let n = b.info.pellets > 1 ? 3 : 2, r: Float = n == 3 ? 0.02 : 0.034
            for i in 0..<n { let x = (Float(i) - Float(n - 1) / 2) * r * 2.15; body.tube(V3(x, 0.012, -0.27), r: r, len: 0.22, c1); body.tube(V3(x, 0.012, -0.385), r: r + 0.004, len: 0.04, foam, hollow: r * 0.72) }
            wrap(slide) { slide.box(V3(0, -0.032, -0.27), V3(0.085, 0.042, 0.13), c2, bevel: 0.012) }; screws([(0.03, 0), (-0.13, 0.01)], 0.041); top = 0.042; tip = -0.41; back = 0.27; half = 0.04
        case .cannon:
            shell(0, 0.0, -0.06, 0.08, 0.1, 0.28); grip(); stock(0.08)
            body.tube(V3(0, 0.02, -0.32), r: 0.05, len: 0.28, c1, seg: 20); body.at(float4x4(translation: V3(0, 0.02, -0.48)) * float4x4(simd_quatf(angle: -.pi / 2, axis: V3(1, 0, 0)))) { body.lathe(.zero, [V2(0.05, -0.02), V2(0.085, 0.06), V2(0.078, 0.06), V2(0.045, -0.015)], foam, seg: 20) }
            body.capsule(V3(0, -0.06, -0.16), V3(0, -0.06, -0.36), 0.038, c2, seg: 16); body.cylinder(V3(0.055, 0.03, -0.02), r: 0.024, h: 0.012, RGB(0xF7F3EA), seg: 14)
            wrap(slide) { slide.tube(V3(0, -0.06, -0.3), r: 0.046, len: 0.09, t, bevel: 0.01) }; top = 0.07; tip = -0.54; back = 0.29; half = 0.042
        case .hopper:
            shell(0, 0, -0.08, 0.062, 0.09, 0.3); grip(); stock(0.07); bx(0, -0.01, -0.1, 0.066, 0.02, 0.3, c2, 0.005)
            body.sphere(V3(0, 0.12, -0.07), V3(0.13, feed ? 0.15 : 0.11, 0.17), c2, seg: 18, rings: 10); body.cylinder(V3(0, 0.06, -0.07), r: 0.03, h: 0.05, t)
            for i in 0..<9 { let a = Float(i) * 0.7; body.sphere(V3(cos(a) * 0.036, 0.168 + (feed ? 0.016 : 0) - 0.01 * Float(i % 2), -0.07 + sin(a) * 0.05), V3(repeating: 0.034), i % 3 == 0 ? RGB(0xE63946) : RGB(0xFFE14D), seg: 8, rings: 5) }
            spinAt = V3(0, 0, -0.19); spin.at(float4x4(simd_quatf(angle: .pi / 2, axis: V3(0, 0, 1)))) { for s in [-1, 1] as [Float] { spin.cylinder(V3(0, s * 0.036, 0), r: 0.036, h: 0.014, steel, seg: 16); spin.box(V3(0, s * 0.045, 0), V3(0.06, 0.004, 0.012), foam, bevel: 0) } }
            body.tube(V3(0, 0.008, -0.3), r: 0.03, len: 0.16, c1); muzzle(-0.39, 0.008, r: 0.032); screws([(0.02, 0), (-0.05, -0.02)], 0.032); top = 0.05; tip = -0.42; back = 0.28; half = 0.033
        case .minigun:
            shell(0, 0, 0.02, 0.12, 0.13, 0.28, 0.026); bx(0, 0.09, 0.0, 0.03, 0.03, 0.2, t); bx(0, 0.07, -0.08, 0.03, 0.05, 0.02, t); bx(0, 0.07, 0.09, 0.03, 0.05, 0.02, t); grip(0.1, -0.1)
            spinAt = V3(0, 0, -0.3)
            for i in 0..<6 { let a = Float(i) * .pi / 3; spin.tube(V3(cos(a) * 0.042, sin(a) * 0.042, 0), r: 0.018, len: 0.36, i % 2 == 0 ? c2 : c1, seg: 10, hollow: 0.011) }
            for z in [-0.14, 0.02, 0.14] as [Float] { spin.tube(V3(0, 0, z), r: 0.07, len: 0.018, t, seg: 20) }; spin.tube(V3(0, 0, -0.172), r: 0.066, len: 0.014, foam, seg: 20)
            body.at(float4x4(translation: V3(-0.11, -0.05, 0.02))) { body.cylinder(.zero, r: 0.085, h: 0.17, c2, seg: 20, bevel: 0.014) }
            for i in 0..<6 { body.sphere(V3(-0.1 + Float(i) * 0.014, 0.045 + sin(Float(i) * 0.6) * 0.02, -0.03), V3(repeating: 0.03), RGB(0xFFE14D), seg: 8, rings: 5) }
            top = 0.11; tip = -0.5; back = 0.16; half = 0.062
        case .gatling:
            let blue = RGB(0x2D6CDF)
            shell(0, 0, 0.03, 0.11, 0.13, 0.26, 0.026); bx(0, 0.0, 0.03, 0.116, 0.022, 0.24, c2, 0.006); body.tube(V3(0, 0, -0.115), r: 0.07, len: 0.05, t, seg: 20); grip(0.1, -0.1)
            for i in 0..<4 { for s in [-1, 1] as [Float] { bx(s * 0.054, 0.036, -0.06 + Float(i) * 0.018, 0.008, 0.034, 0.008, dark, 0.002) } }      // motor vents
            for z in [-0.07, 0.09] as [Float] { bx(0, 0.085, z, 0.026, 0.06, 0.022, c1, 0.006) }; body.capsule(V3(0, 0.115, -0.085), V3(0, 0.115, 0.105), 0.014, c2)      // carry handle
            for s in [-1, 1] as [Float] { bx(s * 0.04, 0.0, 0.185, 0.018, 0.022, 0.07, c2, 0.006) }; bx(0, 0.0, 0.218, 0.098, 0.026, 0.018, c2, 0.008)      // rear handle
            bx(0, -0.075, -0.13, 0.03, 0.022, 0.18, t, 0.006); bx(0, -0.12, -0.2, 0.032, 0.09, 0.036, t, 0.012)      // the front grip hangs from a fixed arm, clear of the barrels
            spinAt = V3(0, 0, -0.36)
            for i in 0..<6 {
                let a = Float(i) * .pi / 3, x = cos(a), y = sin(a)
                spin.tube(V3(x * 0.04, y * 0.04, 0), r: 0.017, len: 0.46, c2, seg: 10)
                spin.tube(V3(x * 0.048, y * 0.048, -0.262), r: 0.016, len: 0.045, foam, seg: 10, hollow: 0.01)
                spin.at(float4x4(translation: V3(0, 0, -0.19)) * float4x4(simd_quatf(angle: a + .pi / 6, axis: V3(0, 0, 1)))) { spin.box(V3(0.0735, 0, 0), V3(0.008, 0.02, 0.075), c2, bevel: 0.003) }
            }
            for z in [-0.06, 0.03, 0.12] as [Float] { spin.tube(V3(0, 0, z), r: 0.064, len: 0.02, t, seg: 20) }
            spin.tube(V3(0, 0, -0.19), r: 0.075, len: 0.12, t, seg: 22); spin.tube(V3(0, 0, -0.247), r: 0.066, len: 0.012, c2, seg: 20)
            // A bundle of spare darts on the left, tips forward
            func dart(_ m: Mesh, _ a: V3, _ d: V3) { m.capsule(a, a + d * 0.058, 0.0095, blue, seg: 8); m.capsule(a + d * 0.056, a + d * 0.07, 0.0105, foam, seg: 8) }
            body.tube(V3(-0.1, 0.0, 0.03), r: 0.05, len: 0.07, t, seg: 18)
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
            screws([(0.12, -0.035), (0.12, 0.04), (-0.07, -0.035)], 0.056); top = 0.125; tip = -0.64; back = 0.23; half = 0.058
        case .discPistol, .discRifle:
            let rifle = b.info.shape == .discRifle, L: Float = rifle ? 0.34 : 0.22
            shell(0, 0, -0.05 - (rifle ? 0.04 : 0), rifle ? 0.062 : 0.056, 0.07, L); grip()
            body.box(V3(0, 0.024, -0.12 - (rifle ? 0.06 : 0)), V3(0.125, 0.03, rifle ? 0.3 : 0.2), c2, bevel: 0.012); body.box(V3(0, 0.024, tipZ(rifle)), V3(0.13, 0.036, 0.03), foam, bevel: 0.008); body.box(V3(0, 0.024, tipZ(rifle) - 0.0155), V3(0.108, 0.014, 0.002), dark, bevel: 0)
            for i in 0..<(feed ? 7 : 5) { body.cylinder(V3(0, 0.052 + Float(i) * 0.012, -0.08), r: 0.042, h: 0.009, i % 2 == 0 ? RGB(0xFF7A2F) : RGB(0xFFE14D), seg: 18, bevel: 0.003) }
            for s in [-1, 1] as [Float] { body.capsule(V3(s * 0.046, 0.03, -0.08), V3(s * 0.046, 0.12, -0.08), 0.005, t, seg: 6) }
            wrap(slide) { slide.box(V3(0, 0.05, 0.02), V3(0.05, 0.02, 0.05), t, bevel: 0.006) }
            if rifle { stock(0.09); if b.info.mech == .flywheel { spinAt = V3(0, 0.024, -0.24); for s in [-1, 1] as [Float] { spin.cylinder(V3(s * 0.05, 0.02, 0), r: 0.02, h: 0.012, steel, seg: 12) } } }
            top = 0.13; tip = rifle ? -0.35 : -0.24; back = rifle ? 0.29 : 0.06; half = 0.031
        case .launcher:
            body.tube(V3(0, 0.05, -0.1), r: 0.075, len: 0.8, c1, seg: 22, hollow: 0.062); for z in [-0.42, -0.1, 0.25] as [Float] { body.tube(V3(0, 0.05, z), r: 0.082, len: 0.04, c2, seg: 22) }
            body.at(float4x4(translation: V3(0, 0.05, -0.5)) * float4x4(simd_quatf(angle: -.pi / 2, axis: V3(1, 0, 0)))) { body.lathe(.zero, [V2(0.056, -0.05), V2(0.056, 0.05), V2(0.03, 0.11), V2(0, 0.13)], foam, seg: 18, smooth: true) }
            grip(-0.02, -0.08); grip(-0.22, -0.08); slide.capsule(V3(0.09, 0.02, 0.05), V3(0.09, 0.02, 0.2), 0.025, t); bx(-0.09, 0.09, -0.1, 0.02, 0.07, 0.06, t); top = 0.14; tip = -0.63; back = 0.3; half = 0.05
        case .bow:
            grip(0, -0.06); shell(0, 0.03, -0.03, 0.04, 0.12, 0.06)
            for s in [-1, 1] as [Float] {
                body.capsule(V3(0, 0.03 + s * 0.05, -0.04), V3(0, 0.03 + s * 0.24, -0.09), 0.02, c1, r2: 0.014); body.capsule(V3(0, 0.03 + s * 0.24, -0.09), V3(0, 0.03 + s * 0.37, 0.0), 0.014, c2, r2: 0.009)
                slide.capsule(V3(0, 0.03 + s * 0.37, 0.0), V3(0, 0.03, 0.04), 0.0035, RGB(0xF7F3EA), seg: 5)
            }
            slide.tube(V3(0, 0.03, -0.14), r: 0.012, len: 0.36, RGB(0x4CC9F0)); slide.tube(V3(0, 0.03, -0.32), r: 0.026, len: 0.06, foam); top = 0.1; tip = -0.35; back = 0.03; half = 0.02
        }
        // Mods are visible on the blaster
        if b.mods.contains(.barrel) && b.info.shape != .bow && !b.info.shape.rotary { body.tube(V3(0, 0.01, tip - 0.05), r: 0.03, len: 0.12, t, seg: 16, hollow: 0.02); body.tube(V3(0, 0.01, tip - 0.08), r: 0.034, len: 0.02, c2, seg: 16) }
        if b.mods.contains(.scope) { body.tube(V3(0, top + 0.04, -0.03), r: 0.024, len: 0.14, dark, seg: 16); body.tube(V3(0, top + 0.04, -0.1), r: 0.032, len: 0.04, t, seg: 16); body.tube(V3(0, top + 0.04, -0.121), r: 0.027, len: 0.004, RGB(0x6FE3FF), seg: 16, bevel: 0); bx(0, top + 0.012, -0.03, 0.02, 0.024, 0.06, t) }
        else if b.info.shape != .launcher && b.info.shape != .bow { bx(0, top + 0.008, b.info.shape == .gatling ? -0.075 : tip * 0.55, 0.008, 0.02, 0.014, foam, 0.002); bx(0, top + 0.004, 0.03, 0.026, 0.012, 0.012, t, 0.003) }
        if b.mods.contains(.grip) && b.info.shape != .bow { bx(0, -0.07, tip * 0.62, 0.03, 0.08, 0.034, c2, 0.012) }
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
