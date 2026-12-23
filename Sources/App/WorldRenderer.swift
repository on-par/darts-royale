import SceneKit
import UIKit
import simd

enum Quality: Int, Codable, CaseIterable { case low, medium, high
    var name: String { ["Battery", "Balanced", "High"][rawValue] }
}

/// Static world: merged chunks, painted ground, sky, sea, sun.
final class WorldRenderer {
    let map: WorldMap
    let root = SCNNode()
    let sky: UIImage
    let miniMap: UIImage
    private let sun = SCNNode()
    private var wheel: SCNNode?, lamp: SCNNode?

    init(_ map: WorldMap) {
        self.map = map
        sky = Self.skyImage
        miniMap = Self.paintGround(map, px: 512, buildings: true)
        buildChunks(); buildGround(); buildSea(); buildLights(); buildMovers()
    }

    func attach(to scene: SCNScene, quality: Quality) {
        scene.rootNode.addChildNode(root)
        scene.background.contents = sky
        scene.lightingEnvironment.contents = sky
        scene.lightingEnvironment.intensity = 0.95
        scene.fogColor = UIColor(red: 0.74, green: 0.86, blue: 0.95, alpha: 1)
        scene.fogStartDistance = 90; scene.fogEndDistance = 420; scene.fogDensityExponent = 1.4
        apply(quality)
    }
    func apply(_ q: Quality) {
        guard let l = sun.light else { return }
        l.shadowMapSize = [CGSize(width: 1024, height: 1024), CGSize(width: 1536, height: 1536), CGSize(width: 2048, height: 2048)][q.rawValue]
        l.shadowCascadeCount = [1, 2, 3][q.rawValue]
        l.maximumShadowDistance = [28, 48, 80][q.rawValue]
        l.shadowSampleCount = [2, 4, 8][q.rawValue]
    }

    private func buildChunks() {
        let size: Float = 40, n = Int(ceil(map.extent * 2 / size))
        var buckets: [Int: [Prim]] = [:]
        for p in map.prims {
            let i = max(0, min(n - 1, Int((p.pos.x + map.extent) / size))), j = max(0, min(n - 1, Int((p.pos.z + map.extent) / size)))
            buckets[(j * n + i) * 8 + (p.kind == .grass ? 7 : p.finish.rawValue), default: []].append(p)
        }
        let items = Array(buckets)
        var out = [SCNNode?](repeating: nil, count: items.count)
        out.withUnsafeMutableBufferPointer { buf in
            let b = UncheckedBox(buf)
            DispatchQueue.concurrentPerform(iterations: items.count) { k in
                let slot = items[k].key % 8, f = slot == 7 ? Finish.foliage : Finish(rawValue: slot)!, m = Mesh()
                for p in items[k].value { m.append(p) }
                let node = SCNNode(geometry: m.geometry(Materials.of(f)))
                node.castsShadow = f != .glass && f != .glow && slot != 7
                b.value[k] = node
            }
        }
        out.compactMap { $0 }.forEach(root.addChildNode)
    }

    private func buildGround() {
        let t = map.world.terrain, m = Mesh(), n = t.n
        for j in 0..<n { for i in 0..<n {
            let x = t.origin + Float(i) * t.step, z = t.origin + Float(j) * t.step
            m.pos.append(V3(x, t.h[j * n + i], z)); m.nrm.append(t.normal(x, z)); m.col.append(SIMD4(1, 1, 1, 1))
            m.uv.append(V2(Float(i) / Float(n - 1), Float(j) / Float(n - 1)))
        } }
        for j in 0..<(n - 1) { for i in 0..<(n - 1) { let a = UInt32(j * n + i), b = a + 1, c = a + UInt32(n), d = c + 1; m.idx += [a, c, b, b, c, d] } }
        let mat = SCNMaterial()
        mat.lightingModel = .physicallyBased
        mat.diffuse.contents = Self.paintGround(map, px: map.extent > 100 ? 3072 : 2048, buildings: false)
        mat.diffuse.mipFilter = .linear; mat.diffuse.maxAnisotropy = 8
        mat.roughness.contents = 0.94; mat.metalness.contents = 0.0
        mat.shaderModifiers = [.geometry: "#pragma varyings\nfloat3 wpos;\n#pragma body\nout.wpos = _geometry.position.xyz;", .surface: """
        #pragma declaration
        float gr_hash(float2 p) { p = fract(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
        float gr_noise(float2 p) { float2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
            return mix(mix(gr_hash(i), gr_hash(i + float2(1, 0)), f.x), mix(gr_hash(i + float2(0, 1)), gr_hash(i + float2(1, 1)), f.x), f.y); }
        #pragma body
        {
            float2 p = in.wpos.xz;
            float near = 1.0 - smoothstep(0.02, 0.12, fwidth(p.x) + fwidth(p.y));
            float g = clamp((_surface.diffuse.g - max(_surface.diffuse.r, _surface.diffuse.b)) * 5.0, 0.0, 1.0);
            float fine = gr_noise(p * float2(26.0, 11.0)) * 0.6 + gr_noise(p * 47.0) * 0.4;
            float broad = gr_noise(p * 0.45) * 0.6 + gr_noise(p * 1.9) * 0.4;
            // Asphalt: pale stones in dark binder, tar seams and worn patches
            float grey = 1.0 - smoothstep(0.02, 0.07, max(abs(_surface.diffuse.r - _surface.diffuse.g), abs(_surface.diffuse.g - _surface.diffuse.b))); grey *= 1.0 - smoothstep(0.16, 0.26, _surface.diffuse.g);
            float2 ps = float2(p.x * 0.81 + p.y * 0.59, p.y * 0.81 - p.x * 0.59);
            float stone = smoothstep(0.62, 0.86, gr_noise(ps * 61.0 + gr_noise(p * 23.0) * 3.0)) * 0.45 - smoothstep(0.55, 0.9, gr_noise(ps.yx * 43.0 + gr_noise(p * 17.0) * 3.0)) * 0.26;
            float seam = 1.0 - smoothstep(0.0, 0.035, abs(gr_noise(p * 0.55 + gr_noise(p * 2.3) * 0.35) - 0.5));
            _surface.diffuse.rgb *= 1.0 + grey * (near * stone - seam * 0.32 * smoothstep(0.35, 0.6, gr_noise(p * 0.13)));
            _surface.roughness = mix(_surface.roughness, 0.80, grey);
            _surface.diffuse.rgb *= mix(1.0, mix(0.86 + 0.28 * fine, 0.62 + 0.74 * fine, g), near) * (0.88 + 0.24 * broad);
        }
        """]
        let node = SCNNode(geometry: m.geometry(mat)); node.castsShadow = false
        root.addChildNode(node)
    }

    private func buildSea() {
        guard map.extent > 100 else { return }
        let g = SCNPlane(width: 1600, height: 1600), mat = SCNMaterial()
        mat.lightingModel = .physicallyBased; mat.diffuse.contents = UIColor(red: 0.05, green: 0.42, blue: 0.55, alpha: 1)
        mat.roughness.contents = 0.12; mat.metalness.contents = 0.0; mat.transparency = 0.93
        mat.shaderModifiers = [.geometry: "#pragma varyings\nfloat3 wpos;\n#pragma body\nout.wpos = (scn_node.modelTransform * _geometry.position).xyz;", .surface: """
        float2 p = in.wpos.xz; float t = scn_frame.time;
        float fade = 1.0 / (1.0 + length(_surface.position) * 0.03);
        float2 d = float2(cos(p.x * 0.9 + t * 1.1 + sin(p.y * 0.5)) + 0.6 * cos(p.x * 2.3 - t * 1.7 + p.y), cos(p.y * 1.1 + t * 0.9 + sin(p.x * 0.6)) + 0.6 * cos(p.y * 2.7 + t * 1.9 - p.x));
        float3 wn = normalize(float3(d.x * 0.10 * fade, 1.0, d.y * 0.10 * fade));
        _surface.normal = normalize((scn_frame.viewTransform * float4(wn, 0.0)).xyz);
        float shore = smoothstep(148.0, 128.0, p.y) * step(-160.0, p.x) * step(p.x, 160.0);
        float foam = smoothstep(0.72, 1.0, sin(p.y * 0.8 + t * 0.8 + sin(p.x * 0.25) * 1.5) * 0.5 + 0.5) * shore;
        _surface.diffuse.rgb = mix(mix(_surface.diffuse.rgb, float3(0.16, 0.66, 0.68), shore), float3(0.95), foam * 0.7);
        """]
        g.materials = [mat]
        let n = SCNNode(geometry: g); n.simdEulerAngles.x = -.pi / 2; n.simdPosition = V3(0, -0.95, 128 + 800); n.castsShadow = false
        root.addChildNode(n)
        // Open water all the way round, so from the air the island ends in haze and never in a straight edge
        let far = SCNPlane(width: 3600, height: 3600), fm = SCNMaterial()
        fm.lightingModel = .constant; fm.diffuse.contents = UIColor(red: 0.42, green: 0.68, blue: 0.78, alpha: 1); far.materials = [fm]
        let fn = SCNNode(geometry: far); fn.simdEulerAngles.x = -.pi / 2; fn.simdPosition = V3(0, -2.2, 0); fn.castsShadow = false
        root.addChildNode(fn)
        // Distant rim so the map edge never reads as an edge
        let m = Mesh()
        for i in 0..<44 {
            let a = Float(i) / 44 * 2 * .pi, r: Float = 250 + 45 * sin(Float(i) * 2.3), z = sin(a) * r
            if z > 130 { continue }
            m.blob(V3(cos(a) * r, -6, z), V3(110, 44 + 26 * sin(Float(i) * 1.7), 110), RGB(0x668C58).scaled(0.92 + 0.1 * sin(Float(i))), seed: Float(i))
        }
        for i in 0..<10 { m.box(V3(-190 + Float(i) * 42, -1, 330 + 30 * sin(Float(i) * 3)), V3(3, 1, 10), RGB(0xF7F3EA), bevel: 0.4) }
        let rim = SCNNode(geometry: m.geometry(Materials.matte)); rim.castsShadow = false; root.addChildNode(rim)
        let floor = Mesh(); floor.box(V3(0, -3, -300), V3(1100, 5, 280), RGB(0x76994C), bevel: 0); floor.box(V3(-360, -3, 0), V3(400, 5, 260), RGB(0x76994C), bevel: 0); floor.box(V3(360, -3, 0), V3(400, 5, 260), RGB(0x76994C), bevel: 0)
        let fl = SCNNode(geometry: floor.geometry(Materials.matte)); fl.castsShadow = false; root.addChildNode(fl)
    }

    private func buildLights() {
        let l = SCNLight()
        l.type = .directional; l.intensity = 2100; l.color = UIColor(red: 1, green: 0.90, blue: 0.72, alpha: 1)
        l.castsShadow = true; l.shadowMode = DebugLaunch.has("deferred") ? .deferred : .forward; l.automaticallyAdjustsShadowProjection = true
        l.shadowRadius = 2.5; l.zFar = 400; l.zNear = 1; l.orthographicScale = 60; l.shadowColor = UIColor(red: 0.05, green: 0.1, blue: 0.22, alpha: 0.62); l.shadowBias = 1.2
        sun.light = l
        sun.simdOrientation = simd_quatf(angle: 0.75, axis: V3(0, 1, 0)) * simd_quatf(angle: -0.83, axis: V3(1, 0, 0))
        root.addChildNode(sun)
    }

    private func buildMovers() {
        if let f = map.ferris {
            let m = Mesh(), R: Float = 9.5
            for s in [-1, 1] as [Float] {
                for i in 0..<20 {
                    let a = Float(i) / 20 * 2 * .pi, b = Float(i + 1) / 20 * 2 * .pi
                    m.capsule(V3(cos(a) * R, sin(a) * R, s * 1.1), V3(cos(b) * R, sin(b) * R, s * 1.1), 0.13, RGB(0xF7F3EA), seg: 6)
                    if i % 2 == 0 { m.capsule(V3(0, 0, s * 1.1), V3(cos(a) * R, sin(a) * R, s * 1.1), 0.07, RGB(0x2D7DD2), seg: 5) }
                }
            }
            m.tube(.zero, r: 0.6, len: 3, RGB(0xE63946))
            let glow = Mesh()
            for i in 0..<40 { let a = Float(i) / 40 * 2 * .pi; for s in [-1, 1] as [Float] { glow.sphere(V3(cos(a) * R, sin(a) * R, s * 1.27), V3(repeating: 0.22), [RGB(0xFFE28A), RGB(0xFF8FA3), RGB(0x8AE9FF)][i % 3], seg: 6, rings: 4) } }
            let w = SCNNode(geometry: m.geometry(Materials.gloss)); w.addChildNode(SCNNode(geometry: glow.geometry(Materials.glow)))
            w.simdPosition = f + V3(0, 11.2, 0)
            let cols = [0xE4572E, 0x17BEBB, 0xFFC914, 0x76B041, 0xD65DB1].map { RGB($0) }
            for i in 0..<10 {
                let a = Float(i) / 10 * 2 * .pi, c = Mesh()
                c.box(V3(0, -1.0, 0), V3(1.5, 0.8, 1.7), cols[i % 5], bevel: 0.18); c.cylinder(V3(0, 0.25, 0), r: 0.95, h: 0.14, cols[i % 5], seg: 14); c.capsule(V3(0, -0.6, 0), V3(0, 0.25, 0), 0.05, RGB(0xF7F3EA), seg: 6)
                let n = SCNNode(geometry: c.geometry(Materials.gloss)); n.simdPosition = V3(cos(a) * R, sin(a) * R, 0); n.name = "cab"; w.addChildNode(n)
            }
            let legs = Mesh()
            for s in [-1, 1] as [Float] { for x in [-1, 1] as [Float] { legs.capsule(f + V3(x * 5, 0, s * 1.9), f + V3(0, 11.2, s * 1.9), 0.22, RGB(0xF7F3EA), seg: 8) } }
            root.addChildNode(SCNNode(geometry: legs.geometry(Materials.gloss)))
            root.addChildNode(w); wheel = w
        }
        if false, let l = map.lamp {
            let n = SCNNode(); n.simdPosition = l
            for s in [0, Float.pi] {
                let c = SCNCone(topRadius: 0.3, bottomRadius: 4, height: 46); c.radialSegmentCount = 20
                c.materials = [Materials.flatGlow(UIColor(red: 1, green: 0.95, blue: 0.7, alpha: 1), alpha: 0.07, add: true, doubleSided: true)]
                let b = SCNNode(geometry: c); b.castsShadow = false
                b.simdOrientation = simd_quatf(angle: s, axis: V3(0, 1, 0)) * simd_quatf(angle: .pi / 2, axis: V3(1, 0, 0)); b.simdPosition = V3(0, 0, s == 0 ? -23 : 23)
                n.addChildNode(b)
            }
            root.addChildNode(n); lamp = n
        }
    }

    func update(_ t: Float) {
        if let w = wheel {
            let a = t * 0.13
            w.simdOrientation = simd_quatf(angle: a, axis: V3(0, 0, 1))
            for c in w.childNodes where c.name == "cab" { c.simdOrientation = simd_quatf(angle: -a + 0.06 * sin(t * 1.4 + c.simdPosition.x), axis: V3(0, 0, 1)) }
        }
        lamp?.simdOrientation = simd_quatf(angle: t * 0.5, axis: V3(0, 1, 0))
    }

    // MARK: Painted textures

    static func paintGround(_ map: WorldMap, px: Int, buildings: Bool) -> UIImage {
        let ext = CGFloat(map.extent), s = CGFloat(px) / (ext * 2)
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1; fmt.opaque = true; fmt.preferredRange = .standard
        return UIGraphicsImageRenderer(size: CGSize(width: px, height: px), format: fmt).image { r in
            let c = r.cgContext
            var rng = RNG(11)
            RGB(0x76994C).ui.setFill(); c.fill(CGRect(x: 0, y: 0, width: px, height: px))
            c.scaleBy(x: s, y: s); c.translateBy(x: ext, y: ext)
            // Meadow variation
            for _ in 0..<900 {
                let x = CGFloat(rng.f(-1, 1)) * ext, z = CGFloat(rng.f(-1, 1)) * ext, w = CGFloat(rng.f(5, 24))
                [RGB(0x5F8A3E), RGB(0x8FA956), RGB(0xA9AE62), RGB(0x6B8F45)][rng.int(4)].ui.withAlphaComponent(0.2).setFill()
                c.fillEllipse(in: CGRect(x: x - w / 2, y: z - w / 2, width: w, height: w * CGFloat(rng.f(0.5, 1))))
            }
            if map.extent > 100 {
                for i in 0..<14 { RGB(0xEAD6A4).ui.withAlphaComponent(0.22).setFill(); c.fill(CGRect(x: -ext, y: 109 + CGFloat(i) * 0.6, width: ext * 2, height: 60)) }
                RGB(0xD9BE88).ui.withAlphaComponent(0.7).setFill(); c.fill(CGRect(x: -ext, y: 129, width: ext * 2, height: 40))
                RGB(0xB79F72).ui.setFill(); c.fillEllipse(in: CGRect(x: -34 - 19, y: -128 - 19, width: 38, height: 38))
            }
            c.setLineCap(.round); c.setLineJoin(.round)
            func stroke(_ p: [V2], _ w: Float, _ col: UIColor, dash: [CGFloat] = []) {
                c.setStrokeColor(col.cgColor); c.setLineWidth(CGFloat(w)); c.setLineDash(phase: 0, lengths: dash)
                c.beginPath(); c.move(to: CGPoint(x: CGFloat(p[0].x), y: CGFloat(p[0].y))); for q in p.dropFirst() { c.addLine(to: CGPoint(x: CGFloat(q.x), y: CGFloat(q.y))) }; c.strokePath()
            }
            // Order: areas, then sidewalks, asphalt, markings, details
            for g in map.paint { switch g {
                case .rect(let a, let b, let col): col.ui.setFill(); let rc = CGRect(x: CGFloat(a.x), y: CGFloat(a.y), width: CGFloat(b.x - a.x), height: CGFloat(b.y - a.y)); c.addPath(UIBezierPath(roundedRect: rc, cornerRadius: 1).cgPath); c.fillPath()
                case .path(let p, let w, let col): stroke(p, w + 0.6, col.scaled(0.86).ui); stroke(p, w, col.ui)
                default: break } }
            for g in map.paint { if case .road(let p, let w) = g { stroke(p, w + 3, RGB(0xD4CDBF).ui); stroke(p, w + 0.4, RGB(0xA9A397).ui) } }
            for g in map.paint { if case .disc(let q, let r, let col) = g, col.r < 0.4 { RGB(0xD4CDBF).ui.setFill(); c.fillEllipse(in: CGRect(x: CGFloat(q.x - r - 1.5), y: CGFloat(q.y - r - 1.5), width: CGFloat(r * 2 + 3), height: CGFloat(r * 2 + 3))) } }
            for g in map.paint { if case .road(let p, let w) = g { stroke(p, w, RGB(0x5B5F66).ui) } }
            for g in map.paint { if case .disc(let q, let r, let col) = g { col.ui.setFill(); c.fillEllipse(in: CGRect(x: CGFloat(q.x - r), y: CGFloat(q.y - r), width: CGFloat(r * 2), height: CGFloat(r * 2))) } }
            for g in map.paint { if case .road(let p, _) = g { c.setLineCap(.butt); stroke(p, 0.18, RGB(0xFFE08A).ui, dash: [2.2, 2.6]); c.setLineCap(.round) } }
            if map.extent > 100 { // plaza paving over the crossroads
                RGB(0xD8C6A4).ui.setFill(); c.fill(CGRect(x: -13, y: -13, width: 26, height: 26)); RGB(0xC7AE86).ui.setFill(); c.fillEllipse(in: CGRect(x: -12, y: -12, width: 24, height: 24))
                for i in 1..<9 { stroke((0...40).map { let a = Float($0) / 40 * 2 * .pi; return V2(cos(a), sin(a)) * (Float(i) * 1.4) }, 0.08, RGB(0xA98F68).ui) }
                for i in 0..<20 { let a = Float(i) / 20 * 2 * .pi; stroke([V2(cos(a), sin(a)) * 3.6, V2(cos(a), sin(a)) * 12], 0.07, RGB(0xA98F68).ui) }
            }
            for g in map.paint { if case .line(let p, let w, let col) = g { stroke(p, w, col.ui) } }
            if buildings {
                RGB(0x3FA9C9).ui.setFill(); if map.extent > 100 { c.fill(CGRect(x: -ext, y: 134, width: ext * 2, height: 30)); c.fillEllipse(in: CGRect(x: -34 - 14, y: -128 - 14, width: 28, height: 28)) }
                for p in map.prims where p.pos.y > 1.2 && (p.kind == .gableX || p.kind == .gableZ || (p.kind == .box && p.size.x * p.size.z > 14)) {
                    p.color.ui.setFill(); c.fill(CGRect(x: CGFloat(p.pos.x - p.size.x / 2), y: CGFloat(p.pos.z - p.size.z / 2), width: CGFloat(p.size.x), height: CGFloat(p.size.z)))
                }
                RGB(0xC49A6C).ui.setFill(); if map.extent > 100 { c.fill(CGRect(x: -6.5, y: 114, width: 13, height: 44)) }
            } else {
                // Soft contact shadow under everything that stands on the ground: cheap baked occlusion
                for p in map.prims where p.kind != .grass && p.pos.y - p.size.y / 2 < map.ground(p.pos.x, p.pos.z) + 0.4 && p.size.y > 0.3 && p.pos.y > -0.4 && p.kind != .blob {
                    for k in 0..<3 { let e = CGFloat(k) * 0.28 + 0.12; UIColor(red: 0.1, green: 0.12, blue: 0.08, alpha: 0.13).setFill()
                        let rc = CGRect(x: CGFloat(p.pos.x - p.size.x / 2) - e, y: CGFloat(p.pos.z - p.size.z / 2) - e, width: CGFloat(p.size.x) + e * 2, height: CGFloat(p.size.z) + e * 2)
                        c.addPath(UIBezierPath(roundedRect: rc, cornerRadius: e).cgPath); c.fillPath() }
                }
            }
        }
    }

    /// Clear summer sky with fair-weather cumulus, painted once and reused for reflections.
    static let skyImage: UIImage = {
        let w = 1280, h = 640
        var px = [UInt8](repeating: 255, count: w * h * 4)
        func hash(_ x: Int, _ y: Int, _ z: Int) -> Float { var n = UInt32(truncatingIfNeeded: x &* 374761393 &+ y &* 668265263 &+ z &* 2147483647); n = (n ^ (n >> 13)) &* 1274126177; return Float((n ^ (n >> 16)) & 0xFFFF) / 65535 }
        func noise(_ p: V3) -> Float {
            let i = floor(p), f = p - i, u = f * f * (V3(repeating: 3) - 2 * f), x = Int(i.x), y = Int(i.y), z = Int(i.z)
            func l(_ dy: Int, _ dz: Int) -> Float { lerpf(hash(x, y + dy, z + dz), hash(x + 1, y + dy, z + dz), u.x) }
            return lerpf(lerpf(l(0, 0), l(1, 0), u.y), lerpf(l(0, 1), l(1, 1), u.y), u.z)
        }
        func fbm(_ p: V3) -> Float { var a: Float = 0.5, s: Float = 0, q = p; for _ in 0..<5 { s += a * noise(q); q = q * 2.03 + V3(3.1, 1.7, 5.2); a *= 0.5 }; return s }
        let sunDir = simd_normalize(V3(0.46, 0.74, 0.49))
        px.withUnsafeMutableBufferPointer { b in
            let buf = UncheckedBox(b)
            DispatchQueue.concurrentPerform(iterations: h) { j in
                let el = (0.5 - Float(j) / Float(h)) * .pi
                for i in 0..<w {
                    let az = Float(i) / Float(w) * 2 * .pi, d = V3(cos(el) * sin(az), sin(el), -cos(el) * cos(az))
                    let up = max(0, d.y)
                    var c = lerp3(V3(0.80, 0.90, 0.96), V3(0.20, 0.50, 0.86), pow(up, 0.55))
                    if d.y < 0 { c = lerp3(V3(0.80, 0.90, 0.96), V3(0.46, 0.55, 0.42), smooth(0.12, 0.4, -d.y)) }
                    let s = max(0, simd_dot(d, sunDir))
                    c += V3(1, 0.86, 0.6) * (pow(s, 12) * 0.22 + pow(s, 420) * 2.4)
                    if d.y > 0.01 {
                        let p = d / (d.y + 0.16) * 1.15, n = fbm(V3(p.x * 1.5, 0.3, p.z * 1.5))
                        let k = smooth(0.50, 0.66, n) * smooth(0.015, 0.16, d.y)
                        let lit = clampf(1 - (fbm(V3(p.x * 1.5 + 0.13, 0.3, p.z * 1.5 + 0.16)) - n) * -2.2 - 0.03, 0.88, 1.06)
                        c = lerp3(c, V3(1.0, 0.985, 0.96) * lit, k * 0.93)
                    }
                    let o = (j * w + i) * 4
                    buf.value[o] = UInt8(clampf(c.x, 0, 1) * 255); buf.value[o + 1] = UInt8(clampf(c.y, 0, 1) * 255); buf.value[o + 2] = UInt8(clampf(c.z, 0, 1) * 255)
                }
            }
        }
        let ctx = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        return UIImage(cgImage: ctx.makeImage()!)
    }()
}

struct UncheckedBox<T>: @unchecked Sendable { let value: T; init(_ v: T) { value = v } }
