import SceneKit
import UIKit
import simd

func rx(_ a: Float) -> simd_quatf { simd_quatf(angle: a, axis: V3(1, 0, 0)) }
func ry(_ a: Float) -> simd_quatf { simd_quatf(angle: a, axis: V3(0, 1, 0)) }
func rz(_ a: Float) -> simd_quatf { simd_quatf(angle: a, axis: V3(0, 0, 1)) }
func smooth(_ t: Float) -> Float { let x = clampf(t, 0, 1); return x * x * (3 - 2 * x) }
func fract(_ x: Float) -> Float { x - floor(x) }

/// The cast, built by tools/build_people.py and bundled as people.bin + people.json.
final class People {
    struct Part: Decodable { var mat: String, count: Int, at: Int }
    struct Lod: Decodable { var n: Int, verts: Int, bones: Int, parts: [Part] }
    struct Hand: Decodable { var fingers: [Float], thumb: [Float], palm: [Float], grip: [Float] }
    struct Person: Decodable { var id: String, joints: [[Float]], hands: [String: Hand], pieces: [String: [Lod]], male: Float }
    private struct File: Decodable { var bones: [String], parents: [Int], people: [Person] }

    static let shared = People()
    let people: [Person], parents: [Int]
    private let blob: Data, dir: URL
    private var cache: [String: SCNGeometry] = [:], skins: [String: (SCNGeometrySource, SCNGeometrySource)] = [:]
    private let lock = NSLock()

    private init() {
        guard let d = Bundle.main.url(forResource: "people", withExtension: nil), let j = try? Data(contentsOf: d.appendingPathComponent("people.json")), let b = try? Data(contentsOf: d.appendingPathComponent("people.bin"), options: .mappedIfSafe),
              let f = try? JSONDecoder().decode(File.self, from: j) else { fatalError("The people folder is missing from the app. Run tools/build_people.py, then build again.") }
        dir = d; blob = b; people = f.people; parents = f.parents
    }

    private func tex(_ n: String) -> UIImage? { UIImage(contentsOfFile: dir.appendingPathComponent(n).path) }
    private func make(_ rough: CGFloat, _ map: String? = nil, _ normal: String? = nil, _ bump: CGFloat = 1) -> SCNMaterial {
        let m = SCNMaterial(); m.lightingModel = .physicallyBased; m.metalness.contents = 0.0; m.roughness.contents = rough
        m.diffuse.contents = map.flatMap(tex) ?? UIColor.white
        for p in [m.diffuse, m.normal] { p.mipFilter = .linear; p.maxAnisotropy = 4; p.wrapS = .repeat; p.wrapT = .repeat }
        if let normal { m.normal.contents = tex(normal); m.normal.intensity = bump }
        m.shaderModifiers = [.surface: Self.wear]; Forge.dress(m, layer: map == nil && normal == nil ? 14 : 8, strength: normal == nil ? 0 : 0.35)
        return m
    }
    /// Roughness that varies across the surface, and thread-scale relief on cloth, from the same maps as the world.
    private static let wear = Forge.arguments + """
    #pragma body
    { constexpr sampler ds(filter::linear, mip_filter::linear, address::repeat); float4 dt = detail.sample(ds, _surface.diffuseTexcoord * 9.0, int(grain + 0.5));
      float2 nn = (dt.xy * 2.0 - 1.0) * relief; _surface.normal = normalize(_surface.normal + _surface.tangent * nn.x + _surface.bitangent * nn.y); _surface.roughness = saturate(_surface.roughness * (0.72 + 0.34 * dt.b));
      if (relief > 0.0) { float k = 1.0 - saturate(dot(normalize(_surface.view), normalize(_surface.normal))); _surface.emission.rgb += (_surface.diffuse.rgb * 0.5 + 0.05) * k * k * k * 0.45 * depths; } }      // the fine fibres of cloth catch the light edge-on
    """
    /// Light bleeds through skin: a soft red lift where a hard-surface shader would go black, and a faint sheen at grazing angles.
    private func skin(_ map: String) -> SCNMaterial {
        let m = make(0.50, map, "skin_n.jpg", 0.7)
        m.shaderModifiers = [.surface: "float e = 1.0 - saturate(dot(normalize(_surface.view), normalize(_surface.normal))); _surface.emission.rgb += _surface.diffuse.rgb * float3(0.085, 0.030, 0.018) * (0.6 + e); _surface.roughness = mix(_surface.roughness, 0.36, e * e);"]
        return m
    }
    private(set) lazy var materials: [String: SCNMaterial] = {
        var d = ["skin": skin("skin.jpg"), "skin_m": skin("skin_m.jpg"), "cloth": make(0.88, "cloth.jpg", "cloth_n.jpg"), "weave": make(0.78, nil, "weave_n.jpg", 0.55), "hard": make(0.42), "eye": make(0.10, "eye.jpg")]
        let h = make(0.55, "hair.png"); h.isDoubleSided = true; h.shaderModifiers = [.fragment: "if (_output.color.a < 0.35) { discard_fragment(); }"]; d["hair"] = h
        // Shells of skin-tight geometry; each strand shows only up to its own height, which the texture's alpha holds
        let f = make(0.80, "fuzz.png"); f.shaderModifiers = [.fragment: "if (_output.color.a < 0.35) { discard_fragment(); } _output.color.rgb /= _output.color.a; _output.color.a = 1.0;"]; d["fuzz"] = f
        let l = make(0.04); l.diffuse.contents = UIColor(red: 0.10, green: 0.12, blue: 0.14, alpha: 1); l.transparency = 0.42; l.writesToDepthBuffer = false; d["lens"] = l
        return d
    }()
    private static func group(_ m: String, _ lod: Int) -> String? {
        switch m {
        case "skin", "hair", "fuzz": return m
        case "eye": return lod < 2 ? m : nil
        case "lens": return lod < 2 ? m : nil
        case "shirt", "pants": return "cloth"
        case "gear", "shoe", "cap", "knit": return lod == 0 ? "weave" : "hard"
        case "hard", "helmet", "brow": return "hard"
        default: return "glow"
        }
    }

    /// One mesh for a whole look at one distance, put together from its pieces. Tints live in the vertex colours, so everybody shares the same few materials.
    func geometry(_ who: Int, _ o: Outfit, _ lod: Int, armsOnly: Bool = false) -> SCNGeometry {
        var look = o; look.person = who; let key = "\(look)-\(lod)-\(armsOnly)"
        lock.lock(); defer { lock.unlock() }
        if let g = cache[key] { return g }
        let parts = o.pieces.compactMap { people[who].pieces[$0]?[lod] }, n = parts.reduce(0) { $0 + $1.n }, stubble = o.beard > 0
        let lin = Self.lin, hair = lin(o.hairColor)
        // Tints are relative to the average colour of the texture they multiply
        let tint: [String: V3] = ["skin": lin(o.skin) / (stubble ? People.skinMeanM : People.skinMean), "shirt": lin(o.shirt) * 2.1, "knit": lin(o.shirt) * 1.05, "pants": lin(o.pants) * 2.1, "helmet": lin(o.helmet), "cap": lin(o.helmet), "shoe": lin(o.shoes), "hair": hair * 2.6, "brow": hair * 2.3, "fuzz": hair * 1.7, "p1": V3(1, 0, 0), "p2": V3(2, 0, 0), "p3": V3(3, 0, 0), "p4": V3(4, 0, 0), "beacon": V3(0, 0, 0)]
        var verts = Data(capacity: n * 60), col = [SIMD4<Float>](), uv = [V2](), groups: [(String, [UInt32])] = []
        col.reserveCapacity(n); uv.reserveCapacity(n)
        for l in parts {
            let base = col.count; var arm = [Bool](repeating: false, count: l.n)
            verts.append(blob.subdata(in: l.verts..<(l.verts + l.n * 60)))
            blob.withUnsafeBytes { raw in
                for i in 0..<l.n {
                    let b = l.verts + i * 60; func f(_ k: Int) -> Float { raw.loadUnaligned(fromByteOffset: b + k * 4, as: Float.self) }
                    uv.append(V2(f(6), f(7))); col.append(SIMD4(f(8), f(9), f(10), 1))
                    if armsOnly { var w: Float = 0; for k in 0..<4 { let j = Int(raw.loadUnaligned(fromByteOffset: l.bones + (i * 4 + k) * 2, as: UInt16.self)); if (7...9).contains(j) || (11...13).contains(j) { w += f(11 + k) } }; arm[i] = w > 0.55 }
                }
            }
            for part in l.parts {
                guard let g = Self.group(part.mat, lod) else { continue }
                var idx = [UInt32](repeating: 0, count: part.count * 3)
                idx.withUnsafeMutableBytes { d in blob.copyBytes(to: d, from: part.at..<(part.at + part.count * 12)) }
                if armsOnly { if g == "hard" || g == "glow" || g == "lens" { continue }; var k: [UInt32] = []; for t in Swift.stride(from: 0, to: idx.count, by: 3) where arm[Int(idx[t])] && arm[Int(idx[t + 1])] && arm[Int(idx[t + 2])] { k += idx[t..<(t + 3)] }; idx = k; if idx.isEmpty { continue } }
                if let t = tint[part.mat] {
                    var seen = [Bool](repeating: false, count: l.n)
                    for i in idx where !seen[Int(i)] {
                        seen[Int(i)] = true; let i = Int(i) + base, c = V3(col[i].x, col[i].y, col[i].z)
                        if g == "glow" { uv[i] = V2(t.x, 0); col[i] = SIMD4(1, 1, 1, 1) }
                        else if g == "fuzz" { col[i] = SIMD4(t * c.y, c.x) }      // red holds how much of the strand is left at this height
                        else { col[i] = part.mat == "shoe" ? SIMD4(simd_min(c * t, V3(repeating: 0.82)), 1) : SIMD4(c * t, 1) }
                    }
                }
                let moved = base == 0 ? idx : idx.map { $0 + UInt32(base) }
                if let k = groups.firstIndex(where: { $0.0 == g }) { groups[k].1 += moved } else { groups.append((g, moved)) }
            }
        }
        func source(_ s: SCNGeometrySource.Semantic, _ off: Int) -> SCNGeometrySource { SCNGeometrySource(data: verts, semantic: s, vectorCount: n, usesFloatComponents: true, componentsPerVector: 3, bytesPerComponent: 4, dataOffset: off, dataStride: 60) }
        let cs = col.withUnsafeBytes { SCNGeometrySource(data: Data($0), semantic: .color, vectorCount: n, usesFloatComponents: true, componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0, dataStride: 16) }
        let us = uv.withUnsafeBytes { SCNGeometrySource(data: Data($0), semantic: .texcoord, vectorCount: n, usesFloatComponents: true, componentsPerVector: 2, bytesPerComponent: 4, dataOffset: 0, dataStride: 8) }
        let g = SCNGeometry(sources: [source(.vertex, 0), source(.normal, 12), us, cs], elements: groups.map { SCNGeometryElement(indices: $0.1, primitiveType: .triangles) })
        g.materials = groups.map { k, _ in let m = materials[k == "skin" && stubble ? "skin_m" : k] ?? SCNMaterial(); if k == "glow" { m.name = "glow" }; return m }
        // Trying on clothes makes a new mesh every time, so do not keep them all. Anyone on screen holds on to their own.
        if cache.count > 110 { cache.removeAll(); skins.removeAll() }
        cache[key] = g
        return g
    }
    func weights(_ who: Int, _ o: Outfit, _ lod: Int) -> (SCNGeometrySource, SCNGeometrySource) {
        lock.lock(); defer { lock.unlock() }
        let names = o.pieces, key = "\(who)-\(lod)-\(names)"; if let s = skins[key] { return s }
        let parts = names.compactMap { people[who].pieces[$0]?[lod] }, n = parts.reduce(0) { $0 + $1.n }
        // Weights need a buffer of their own: SceneKit misreads interleaved ones as soon as there is more than one bone
        var packed = Data(capacity: n * 16), ids = Data(capacity: n * 8)
        for l in parts { ids.append(blob.subdata(in: l.bones..<(l.bones + l.n * 8))); for i in 0..<l.n { let at = l.verts + i * 60 + 44; packed.append(blob.subdata(in: at..<(at + 16))) } }
        let w = SCNGeometrySource(data: packed, semantic: .boneWeights, vectorCount: n, usesFloatComponents: true, componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0, dataStride: 16)
        let b = SCNGeometrySource(data: ids, semantic: .boneIndices, vectorCount: n, usesFloatComponents: false, componentsPerVector: 4, bytesPerComponent: 2, dataOffset: 0, dataStride: 8)
        skins[key] = (w, b); return (w, b)
    }
    static func lin(_ h: Int) -> V3 { let c = RGB(h); func f(_ x: Float) -> Float { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }; return V3(f(c.r), f(c.g), f(c.b)) }
    private static let skinMean = lin(0xCB977E), skinMeanM = lin(0xBD8B70)

    /// Vest lights and beacon. Lights above the current vest level go dark.
    static func glow(_ r: Relation) -> SCNMaterial {
        let m = SCNMaterial(); m.lightingModel = .constant; m.diffuse.contents = RGB(r.hex).ui
        m.shaderModifiers = [.surface: "#pragma arguments\nfloat level;\n#pragma body\nfloat k = _surface.diffuseTexcoord.x; _surface.diffuse.rgb *= k <= level + 0.5 ? 1.6 : 0.05;"]
        m.diffuse.wrapS = .clamp; m.setValue(Float(4), forKey: "level")
        return m
    }
}

/// Skeleton, skinned meshes and the limb solver.
final class Rig {
    static let leftArm = 7, rightArm = 11
    let root = SCNNode(), bones: [SCNNode]
    private let person: People.Person, J: [V3], glow: SCNMaterial
    private var meshes: [SCNNode] = [], Q: [simd_quatf], P: [V3], shown = -1, lit = -1
    private let hand: [(f: V3, t: V3, grip: V3)]

    struct Pose {
        var hips = V3(0, 0.95, 0), hipsQ = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), chestQ = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), headQ = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        var foot = [V3.zero, V3.zero], footQ = [simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)], knee = [V3(0, 0, -1), V3(0, 0, -1)]
    }

    init(outfit: Outfit, relation: Relation, armsOnly: Bool = false) {
        let lib = People.shared, who = min(max(0, outfit.person ?? 0), lib.people.count - 1), p = lib.people[who]
        person = p; J = p.joints.map { V3($0[0], $0[1], $0[2]) }; glow = People.glow(relation)
        func v(_ a: [Float]) -> V3 { V3(a[0], a[1], a[2]) }
        hand = ["Left", "Right"].map { let h = p.hands[$0]!; return (v(h.fingers), v(h.thumb), v(h.grip)) }
        Q = Array(repeating: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), count: J.count); P = J
        bones = J.map { let n = SCNNode(); n.simdPosition = $0; return n }
        let skeleton = SCNNode(); bones.forEach(skeleton.addChildNode); root.addChildNode(skeleton)
        let inverse = J.map { NSValue(scnMatrix4: SCNMatrix4MakeTranslation(-$0.x, -$0.y, -$0.z)) }
        for lod in 0..<(armsOnly ? 1 : 3) {
            let g = lib.geometry(who, outfit, lod, armsOnly: armsOnly).copy() as! SCNGeometry
            g.materials = g.materials.map { $0.name == "glow" ? glow : $0 }
            let n = SCNNode(geometry: g), w = lib.weights(who, outfit, lod), s = SCNSkinner(baseGeometry: g, bones: bones, boneInverseBindTransforms: inverse, boneWeights: w.0, boneIndices: w.1)
            s.skeleton = skeleton; n.skinner = s; n.isHidden = lod != 0; root.addChildNode(n); meshes.append(n)
        }
    }
    func level(_ l: Int) { if l != lit { lit = l; glow.setValue(Float(l), forKey: "level") } }
    func detail(_ d: Float) {
        let l = min(meshes.count - 1, d < 6.5 ? 0 : d < 20 ? 1 : 2)
        if l != shown { shown = l; for (i, m) in meshes.enumerated() { m.isHidden = i != l } }
    }
    /// Shows the solved pose, or goes only `k` of the way to it from the one on screen.
    func commit(_ k: Float = 1) { for i in bones.indices { bones[i].simdPosition = k < 1 ? lerp3(bones[i].simdPosition, P[i], k) : P[i]; bones[i].simdOrientation = k < 1 ? simd_slerp(bones[i].simdOrientation, Q[i], k) : Q[i] } }

    /// A point given on the standing body, carried along by the chest or head.
    func chest(_ p: V3) -> V3 { P[3] + Q[3].act(p - J[3]) }
    func head(_ p: V3) -> V3 { P[5] + Q[5].act(p - J[5]) }

    private static func frame(_ d: V3, _ n: V3) -> simd_float3x3 { let x = simd_normalize(d), z = safeNormalize(n - x * simd_dot(n, x), V3(0, 0, 1)); return simd_float3x3(x, simd_cross(z, x), z) }
    private static func turn(_ d0: V3, _ n0: V3, _ d1: V3, _ n1: V3) -> simd_quatf { simd_quatf(frame(d1, n1) * frame(d0, n0).transpose) }
    /// Where the elbow or knee goes, and how far the end gets.
    private static func bend(_ a: V3, _ t: V3, _ pole: V3, _ l1: Float, _ l2: Float) -> (V3, V3) {
        var d = t - a; let r = clampf(simd_length(d), abs(l1 - l2) + 0.01, (l1 + l2) * 0.998); d = safeNormalize(d, V3(0, -1, 0))
        let c = clampf((l1 * l1 + r * r - l2 * l2) / (2 * l1 * r), -1, 1), k = safeNormalize(pole - d * simd_dot(pole, d), V3(0, 0, -1))
        return (a + d * (c * l1) + k * (sqrt(1 - c * c) * l1), a + d * r)
    }

    func legs(_ s: inout Pose) {
        P[0] = s.hips; Q[0] = s.hipsQ
        for i in 0..<2 {
            let u = 14 + i * 4, l = u + 1, f = u + 2, t = u + 3
            P[u] = P[0] + Q[0].act(J[u] - J[0])
            let d1 = J[l] - J[u], d2 = J[f] - J[l], (k, e) = Self.bend(P[u], s.foot[i], s.knee[i], simd_length(d1), simd_length(d2))
            let hinge = simd_cross(e - P[u], s.knee[i]), rest = V3(1, 0, 0)
            Q[u] = Self.turn(d1, rest, k - P[u], hinge); P[l] = k; Q[l] = Self.turn(d2, rest, e - k, hinge); P[f] = e
            Q[f] = s.footQ[i]; P[t] = e + Q[f].act(J[t] - J[f])
            // Toes stay flat while the heel lifts
            let up = Q[f].act(V3(0, 0, -1)).y; Q[t] = Q[f] * rx(clampf(-asin(clampf(up, -1, 1)) * 0.8, 0, 0.6) * (s.foot[i].y < 0.22 ? 1 : 0.3))
        }
    }
    func torso(_ s: Pose) {
        for (i, k) in [(1, Float(0.25)), (2, 0.6), (3, 1)] { Q[i] = simd_slerp(s.hipsQ, s.chestQ, k); P[i] = P[i - 1] + Q[i - 1].act(J[i] - J[i - 1]) }
        Q[4] = simd_slerp(s.chestQ, s.headQ, 0.5); P[4] = P[3] + Q[3].act(J[4] - J[3]); Q[5] = s.headQ; P[5] = P[4] + Q[4].act(J[5] - J[4])
    }
    /// First person: no body, just shoulders below the camera.
    func shoulders(at p: V3, _ q: simd_quatf) { Q[3] = q; P[3] = p - q.act(V3(0, 1.398, -0.02) - J[3]) ; for i in [0, 1, 2, 4, 5] { Q[i] = q; P[i] = P[3] + q.act(J[i] - J[3]) } }

    func hand(_ i: Int, at p: V3, fingers: V3, palm: V3, elbow: V3) {
        let sh = 6 + i * 4, a = sh + 1, f = sh + 2, h = sh + 3, side: Float = i == 0 ? -1 : 1, H = hand[i]
        // Palm and fingers fix the wrist; the thumb side follows from which hand it is
        let F = simd_normalize(fingers), pl = safeNormalize(palm - F * simd_dot(palm, F), V3(0, 1, 0)), T = i == 0 ? simd_cross(pl, F) : simd_cross(F, pl)
        let q = Self.turn(H.f, H.t, F, T), wrist = p - q.act(H.grip - J[h])
        // The collarbone gives a little towards the reach
        let s0 = P[3] + Q[3].act(J[sh] - J[3]), a0 = P[3] + Q[3].act(J[a] - J[3]), want = safeNormalize(wrist - a0) - Q[3].act(V3(side, 0, 0)) * 0.3
        let nudge = want * V3(0.035, 0.03, 0.05) * smooth((simd_length(wrist - a0) - 0.3) / 0.2)
        Q[sh] = simd_normalize(simd_quatf(from: simd_normalize(a0 - s0), to: simd_normalize(a0 + nudge - s0)) * Q[3]); P[sh] = s0
        P[a] = s0 + Q[sh].act(J[a] - J[sh])
        let d1 = J[f] - J[a], d2 = J[h] - J[f], (k, e) = Self.bend(P[a], wrist, elbow, simd_length(d1), simd_length(d2)), n0 = simd_cross(d1, d2), n1 = simd_cross(k - P[a], e - k)
        Q[a] = Self.turn(d1, n0, k - P[a], n1); P[f] = k
        let fore = Self.turn(d2, n0, e - k, n1), ax = simd_normalize(e - k)
        // Most of the wrist's twist belongs to the forearm, or the skin pinches
        let rel = q * fore.inverse, tw = 2 * atan2(simd_dot(rel.imag, ax), rel.real), wound = atan2(sin(tw), cos(tw))
        Q[f] = simd_quatf(angle: clampf(wound * 0.78, -1.9, 1.9), axis: ax) * fore
        P[h] = e; Q[h] = q
    }

    static func stocked(_ s: Shape) -> Bool { switch s { case .pistol, .revolver, .discPistol, .bow: return false; default: return true } }
    /// Both hands on a blaster whose grip is at `at`. `away` takes the supporting hand off it: to a pouch, or to a snack.
    func hold(_ s: Shape, at: V3, _ q: simd_quatf, slide: Float, scale: Float = 1, away: (V3, Float)? = nil) {
        func on(_ p: V3) -> V3 { at + q.act(p * scale) }
        let gz: Float = s.rotary ? 0.10 : s == .launcher ? -0.02 : 0.02, gy: Float = s.rotary ? -0.095 : -0.065
        hand(1, at: on(V3(0, gy, gz + 0.012)), fingers: q.act(V3(-0.10, -0.30, -1)), palm: q.act(V3(-1, 0, 0.05)), elbow: V3(0.55, -1, 0.35))
        var p: V3, f = q.act(V3(0.62, 0.10, -0.78)), pl = q.act(V3(0.12, 1, 0.05)), el = V3(-0.45, -1, 0.1)
        switch s {
        case .pistol, .revolver, .discPistol: p = on(V3(-0.012, -0.078, -0.004)); f = q.act(V3(0.45, -0.30, -0.85)); pl = q.act(V3(1, 0, 0.42))
        case .bow: p = on(V3(0, 0.03, 0.05 + slide)); f = q.act(V3(0.75, 0, -0.6)); pl = q.act(V3(0.5, 0, 0.8)); el = V3(-1, -0.2, 0.4)
        case .rifle: p = on(V3(0, -0.052, -0.285 + slide))
        case .long: p = on(V3(0, -0.036, -0.27))
        case .drum: p = on(V3(0, -0.075, -0.335)); f = q.act(V3(0.30, -0.25, -1)); pl = q.act(V3(1, 0, 0.3))
        case .wide: p = on(V3(0, -0.060, -0.26 + slide))
        case .cannon: p = on(V3(0, -0.108, -0.29 + slide))
        case .hopper: p = on(V3(0, -0.040, -0.27))
        case .minigun: p = on(V3(0, -0.075, -0.11))
        case .gatling: p = on(V3(0, -0.135, -0.2)); f = q.act(V3(0.30, -0.25, -1)); pl = q.act(V3(1, 0, 0.3))
        case .discRifle: p = on(V3(0, -0.040, -0.22))
        case .launcher: p = on(V3(0, -0.09, -0.21)); f = q.act(V3(0.30, -0.25, -1)); pl = q.act(V3(1, 0, 0.3))
        }
        if let (a, w) = away { p = lerp3(p, a, w); f = simd_normalize(lerp3(f, V3(0.8, 0.2, -0.3), w)); pl = simd_normalize(lerp3(pl, V3(0.2, 0.4, 1), w)) }
        hand(0, at: p, fingers: f, palm: pl, elbow: el)
    }
}

/// Your own arms in first person: the same person, cut at the shoulder.
final class ViewArms {
    let node = SCNNode()
    private let rig: Rig
    private var clock: Float = 0
    init(_ o: Outfit) { rig = Rig(outfit: o, relation: .own, armsOnly: true); node.addChildNode(rig.root) }
    func update(_ b: Blaster, holder: SCNNode, model: SCNNode?, reloading: Bool, eating: Bool, dt: Float) {
        clock += dt
        rig.shoulders(at: V3(0.03, -0.25, -0.10), ry(-0.35))
        let slide = model?.childNode(withName: "slide", recursively: false)?.simdPosition.z ?? 0
        let away: (V3, Float)? = reloading ? (V3(-0.05, -0.42, -0.25), 0.5 - 0.5 * cos(clock * 6.5)) : eating ? (V3(-0.04, -0.12, -0.16), 0.8) : nil
        rig.hold(b.info.shape, at: holder.simdPosition, holder.simdOrientation, slide: slide * 1.12, scale: 1.12, away: away)
        rig.commit()
    }
}
