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
    let miniMap: UIImage
    private let sun = SCNNode()
    private var wheel: SCNNode?, lamp: SCNNode?

    init(_ map: WorldMap) {
        self.map = map
        miniMap = Self.paintGround(map, px: 512, buildings: true)
        buildChunks(); buildGround(); buildSea(); buildLights(); buildMovers()
    }

    func attach(to scene: SCNScene, quality: Quality) {
        scene.rootNode.addChildNode(root)
        // The sky itself, the air and the sea's reflections are drawn by Post.metal; this is the light they cast
        scene.background.contents = nil
        scene.lightingEnvironment.contents = Forge.shared.cube
        scene.lightingEnvironment.intensity = 1.0
        apply(quality)
    }
    func apply(_ q: Quality) {
        guard let l = sun.light else { return }
        l.shadowMapSize = [CGSize(width: 1024, height: 1024), CGSize(width: 1536, height: 1536), CGSize(width: 2048, height: 2048)][q.rawValue]
        l.shadowCascadeCount = [1, 2, 3][q.rawValue]
        l.maximumShadowDistance = [28, 48, 80][q.rawValue]
        l.shadowSampleCount = [4, 8, 16][q.rawValue]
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
        Forge.dress(mat, layer: 13)
        mat.setValue(SCNMaterialProperty(contents: Self.paintGround(map, px: 1024, buildings: false, kinds: true)), forKey: "kinds")
        mat.roughness.contents = 0.94; mat.metalness.contents = 0.0
        mat.shaderModifiers = [.geometry: "#pragma varyings\nfloat3 wpos;\n#pragma body\nout.wpos = _geometry.position.xyz;", .surface: Forge.arguments + "texture2d<float> kinds;\n" + """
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
            _surface.diffuse.rgb *= mix(1.0, 0.92 + 0.16 * fine, near) * (0.88 + 0.24 * broad);
            // Grass, asphalt or packed earth, chosen by the painted colour; paving and beach by a second painting. Two scales hide the repeat
            constexpr sampler ks(filter::linear, address::clamp_to_edge); float3 kd = kinds.sample(ks, _surface.diffuseTexcoord).rgb;
            float paved = kd.r * (1.0 - grey) * (1.0 - g), sandy = kd.g * (1.0 - g) * (1.0 - grey) * (1.0 - paved);
            constexpr sampler ds(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(8));
            float2 pr = float2(p.x * 0.866 - p.y * 0.5, p.x * 0.5 + p.y * 0.866); float mx = smoothstep(0.35, 0.65, gr_noise(p * 0.31));
            // Whichever is on top here decides how deep the ground goes and what colours it brings, both fading out where one kind gives way to another
            float top = max(max(g, grey), max(paved, sandy)), earth = (1.0 - g) * (1.0 - grey) * (1.0 - paved) * (1.0 - sandy); int lay = g >= top ? 9 : grey >= top ? 12 : paved >= top ? 17 : 11; if (earth > top) { lay = 13; top = earth; } top = smoothstep(0.5, 0.8, top);
            float size = lay == 9 ? 2.6 : lay == 11 ? 2.2 : lay == 13 ? 2.5 : 2.4, close = (1.0 - smoothstep(14.0, 26.0, length(_surface.position))) * top; float2 gx = dfdx(p) / size, gy = dfdy(p) / size;
            \(Forge.depthTable)
            if (steps > 0.0 && close > 0.02) { float3 Vo = normalize((scn_node.inverseModelViewTransform * float4(_surface.view, 0.0)).xyz), V = Vo.xzy; float2 q = p; float deep = deeps[lay] * 2.0 * close;
                \(Forge.sink)
                p = q; pr = float2(p.x * 0.866 - p.y * 0.5, p.x * 0.5 + p.y * 0.866); }
            float4 tr = traits.sample(ds, p / size, lay, gradient2d(gx, gy)); _surface.ambientOcclusion *= mix(1.0, tr.g, top * depths); _surface.diffuse.rgb *= mix(1.0, tr.g, top * depths * 0.35);
            float4 dg = mix(detail.sample(ds, p / 2.6, 9), detail.sample(ds, pr / 3.7, 9), mx), da = detail.sample(ds, p / 2.4, 12), ds2 = mix(detail.sample(ds, p / 2.2, 11), detail.sample(ds, pr / 3.1, 11), mx), de = detail.sample(ds, p / 2.5, 13), dp = detail.sample(ds, p / 2.4, 17);
            float4 dt = mix(mix(mix(mix(de, ds2, sandy), dp, paved), da, grey), dg, g); float2 nn = (dt.xy * 2.0 - 1.0) * relief;
            _surface.normal = normalize(_surface.normal + (scn_node.modelViewTransform * float4(nn.x, 0.0, nn.y, 0.0)).xyz);
            _surface.diffuse.rgb *= dt.a * 2.0; _surface.roughness = dt.b;
            float4 hu = hues.sample(ds, p / size, lay, gradient2d(gx, gy)) * top; _surface.diffuse.rgb = _surface.diffuse.rgb * (1.0 - hu.a) + hu.rgb * hu.rgb;
        }
        """]
        let node = SCNNode(geometry: m.geometry(mat)); node.castsShadow = false
        root.addChildNode(node)
    }

    private func buildSea() {
        guard map.hasSea else { return }
        let g = SCNPlane(width: 1600, height: 1600), mat = SCNMaterial()
        mat.lightingModel = .physicallyBased; mat.diffuse.contents = UIColor(red: 0.05, green: 0.42, blue: 0.55, alpha: 1)
        mat.roughness.contents = 0.9; mat.metalness.contents = 0.0     // Post.metal adds the mirror; this is only the colour of the water
        mat.shaderModifiers = [.geometry: "#pragma varyings\nfloat3 wpos;\n#pragma body\nout.wpos = (scn_node.modelTransform * _geometry.position).xyz;", .surface: """
        float2 p = in.wpos.xz; float t = scn_frame.time;
        float shore = smoothstep(148.0, 128.0, p.y) * step(-160.0, p.x) * step(p.x, 160.0);
        float foam = smoothstep(0.72, 1.0, sin(p.y * 0.8 + t * 0.8 + sin(p.x * 0.25) * 1.5) * 0.5 + 0.5) * shore;
        _surface.diffuse.rgb = mix(mix(_surface.diffuse.rgb, float3(0.16, 0.66, 0.68), shore), float3(0.95), foam * 0.7);
        """]
        g.materials = [mat]
        let n = SCNNode(geometry: g); n.simdEulerAngles.x = -.pi / 2; n.simdPosition = V3(0, WorldMap.seaLevel, 128 + 800); n.castsShadow = false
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
        l.type = .directional; l.intensity = 3300; l.color = UIColor(red: 1, green: 0.93, blue: 0.82, alpha: 1)
        l.castsShadow = true; l.shadowMode = DebugLaunch.has("deferred") ? .deferred : .forward; l.automaticallyAdjustsShadowProjection = true
        l.shadowRadius = 2.5; l.zFar = 400; l.zNear = 1; l.orthographicScale = 60; l.shadowColor = UIColor(white: 0, alpha: 0.94); l.shadowBias = 1.2
        sun.light = l
        sun.simdOrientation = Forge.sunTurn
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

    var movers: [Mover] { wheel.map { w in [Mover(w, .zero, V3(12, 12, 1.7))] } ?? [] }
    var hasSea: Bool { map.hasSea }

    /// The town keeps its own time, so nothing jumps between the menu and a match, or leaps ahead after a slow frame.
    /// Two screens can overlap for a moment while one replaces the other; only the one that holds the town turns it.
    private var t: Float = 0
    func update(_ dt: Float, in scene: SCNScene) {
        guard root.parent === scene.rootNode else { return }
        t += min(dt, 0.05)
        if let w = wheel {
            let a = t * 0.13
            w.simdOrientation = simd_quatf(angle: a, axis: V3(0, 0, 1))
            for c in w.childNodes where c.name == "cab" { c.simdOrientation = simd_quatf(angle: -a + 0.06 * sin(t * 1.4 + c.simdPosition.x), axis: V3(0, 0, 1)) }
        }
        lamp?.simdOrientation = simd_quatf(angle: t * 0.5, axis: V3(0, 1, 0))
    }

    // MARK: Painted textures

    /// `kinds` paints the same plan in three flat colours for the ground's shader: red where it is paved, green where it is beach, black where the colour of the first painting decides.
    static func paintGround(_ map: WorldMap, px: Int, buildings: Bool, kinds: Bool = false) -> UIImage {
        let none = UIColor(red: 0, green: 0, blue: 0, alpha: 1), paved = UIColor(red: 1, green: 0, blue: 0, alpha: 1), beach = UIColor(red: 0, green: 1, blue: 0, alpha: 1)
        func kind(_ c: RGB) -> UIColor { (c.g > c.r && c.g > c.b) || c.r < 0.4 ? none : paved }
        let ext = CGFloat(map.extent), s = CGFloat(px) / (ext * 2)
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1; fmt.opaque = true; fmt.preferredRange = .standard
        return UIGraphicsImageRenderer(size: CGSize(width: px, height: px), format: fmt).image { r in
            let c = r.cgContext
            var rng = RNG(11)
            (kinds ? none : RGB(0x76994C).ui).setFill(); c.fill(CGRect(x: 0, y: 0, width: px, height: px))
            c.scaleBy(x: s, y: s); c.translateBy(x: ext, y: ext)
            // Meadow variation
            if !kinds { for _ in 0..<900 {
                let x = CGFloat(rng.f(-1, 1)) * ext, z = CGFloat(rng.f(-1, 1)) * ext, w = CGFloat(rng.f(5, 24))
                [RGB(0x5F8A3E), RGB(0x8FA956), RGB(0xA9AE62), RGB(0x6B8F45)][rng.int(4)].ui.withAlphaComponent(0.2).setFill()
                c.fillEllipse(in: CGRect(x: x - w / 2, y: z - w / 2, width: w, height: w * CGFloat(rng.f(0.5, 1))))
            } }
            if map.extent > 100 {
                for i in 0..<14 { (kinds ? beach : RGB(0xEAD6A4).ui).withAlphaComponent(0.22).setFill(); c.fill(CGRect(x: -ext, y: 109 + CGFloat(i) * 0.6, width: ext * 2, height: 60)) }
                (kinds ? beach : RGB(0xD9BE88).ui.withAlphaComponent(0.7)).setFill(); c.fill(CGRect(x: -ext, y: 129, width: ext * 2, height: 40))
                (kinds ? none : RGB(0xB79F72).ui).setFill(); c.fillEllipse(in: CGRect(x: -34 - 19, y: -128 - 19, width: 38, height: 38))
            }
            c.setLineCap(.round); c.setLineJoin(.round)
            func stroke(_ p: [V2], _ w: Float, _ col: UIColor, dash: [CGFloat] = []) {
                c.setStrokeColor(col.cgColor); c.setLineWidth(CGFloat(w)); c.setLineDash(phase: 0, lengths: dash)
                c.beginPath(); c.move(to: CGPoint(x: CGFloat(p[0].x), y: CGFloat(p[0].y))); for q in p.dropFirst() { c.addLine(to: CGPoint(x: CGFloat(q.x), y: CGFloat(q.y))) }; c.strokePath()
            }
            // Order: areas, then sidewalks, asphalt, markings, details
            for g in map.paint { switch g {
                case .rect(let a, let b, let col): (kinds ? kind(col) : col.ui).setFill(); let rc = CGRect(x: CGFloat(a.x), y: CGFloat(a.y), width: CGFloat(b.x - a.x), height: CGFloat(b.y - a.y)); c.addPath(UIBezierPath(roundedRect: rc, cornerRadius: 1).cgPath); c.fillPath()
                case .path(let p, let w, let col): stroke(p, w + 0.6, kinds ? none : col.scaled(0.86).ui); stroke(p, w, kinds ? none : col.ui)
                default: break } }
            for g in map.paint { if case .road(let p, let w) = g { stroke(p, w + 3, kinds ? paved : RGB(0xD4CDBF).ui); stroke(p, w + 0.4, kinds ? paved : RGB(0xA9A397).ui) } }
            for g in map.paint { if case .disc(let q, let r, let col) = g, col.r < 0.4 { (kinds ? paved : RGB(0xD4CDBF).ui).setFill(); c.fillEllipse(in: CGRect(x: CGFloat(q.x - r - 1.5), y: CGFloat(q.y - r - 1.5), width: CGFloat(r * 2 + 3), height: CGFloat(r * 2 + 3))) } }
            for g in map.paint { if case .road(let p, let w) = g { stroke(p, w, kinds ? none : RGB(0x5B5F66).ui) } }
            for g in map.paint { if case .disc(let q, let r, let col) = g { (kinds ? kind(col) : col.ui).setFill(); c.fillEllipse(in: CGRect(x: CGFloat(q.x - r), y: CGFloat(q.y - r), width: CGFloat(r * 2), height: CGFloat(r * 2))) } }
            if !kinds { for g in map.paint { if case .road(let p, _) = g { c.setLineCap(.butt); stroke(p, 0.18, RGB(0xFFE08A).ui, dash: [2.2, 2.6]); c.setLineCap(.round) } } }
            if map.extent > 100 { // plaza paving over the crossroads
                (kinds ? paved : RGB(0xD8C6A4).ui).setFill(); c.fill(CGRect(x: -13, y: -13, width: 26, height: 26)); (kinds ? paved : RGB(0xC7AE86).ui).setFill(); c.fillEllipse(in: CGRect(x: -12, y: -12, width: 24, height: 24))
                if kinds { return }
                for i in 1..<9 { stroke((0...40).map { let a = Float($0) / 40 * 2 * .pi; return V2(cos(a), sin(a)) * (Float(i) * 1.4) }, 0.08, RGB(0xA98F68).ui) }
                for i in 0..<20 { let a = Float(i) / 20 * 2 * .pi; stroke([V2(cos(a), sin(a)) * 3.6, V2(cos(a), sin(a)) * 12], 0.07, RGB(0xA98F68).ui) }
            }
            if kinds { return }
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
}

struct UncheckedBox<T>: @unchecked Sendable { let value: T; init(_ v: T) { value = v } }
