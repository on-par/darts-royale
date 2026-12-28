import Foundation

// Everything the page does for the game. The other half is in site/main.js.

@_extern(wasm, module: "game", name: "mesh_begin") func js_mesh_begin(_ id: Int32, _ n: Int32)
@_extern(wasm, module: "game", name: "mesh_source") func js_mesh_source(_ id: Int32, _ slot: Int32, _ p: Int32, _ stride: Int32)
@_extern(wasm, module: "game", name: "mesh_element") func js_mesh_element(_ id: Int32, _ i: Int32, _ p: Int32, _ n: Int32)
@_extern(wasm, module: "game", name: "mesh_free") func js_mesh_free(_ id: Int32)
@_extern(wasm, module: "game", name: "material") func js_material(_ id: Int32, _ p: Int32, _ tex: Int32, _ texLen: Int32)
@_extern(wasm, module: "game", name: "level") func js_level(_ id: Int32, _ v: Float)
@_extern(wasm, module: "game", name: "canvas") func js_canvas(_ id: Int32, _ px: Int32, _ p: Int32, _ n: Int32)
@_extern(wasm, module: "game", name: "load") func js_load(_ k: Int32, _ n: Int32) -> Int32
@_extern(wasm, module: "game", name: "loaded") func js_loaded(_ p: Int32)
@_extern(wasm, module: "game", name: "save") func js_save(_ k: Int32, _ kn: Int32, _ p: Int32, _ n: Int32)
@_extern(wasm, module: "game", name: "say") func js_say(_ p: Int32, _ n: Int32, _ pitch: Float)
@_extern(wasm, module: "game", name: "hush") func js_hush()
@_extern(wasm, module: "game", name: "haptic") func js_haptic(_ k: Int32)
@_extern(wasm, module: "game", name: "volume") func js_volume(_ v: Float, _ m: Float)
@_extern(wasm, module: "game", name: "music") func js_music(_ on: Int32)
@_extern(wasm, module: "game", name: "play") func js_play(_ p: Int32, _ n: Int32, _ g: Float, _ placed: Int32, _ x: Float, _ y: Float, _ z: Float)
@_extern(wasm, module: "game", name: "listen") func js_listen(_ p: Int32)
@_extern(wasm, module: "game", name: "message") func js_message(_ kind: Int32, _ p: Int32, _ n: Int32)

extension String {
    /// Lends the page this text as UTF-8.
    @discardableResult func web<T>(_ f: (Int32, Int32) -> T) -> T { var s = self; return s.withUTF8 { f(Int32(Int(bitPattern: $0.baseAddress)), Int32($0.count)) } }
}

enum WebGL {
    static func begin(_ id: Int32, _ n: Int32) { js_mesh_begin(id, n) }
    static func source(_ id: Int32, _ slot: Int32, _ p: Int32, _ stride: Int32) { js_mesh_source(id, slot, p, stride) }
    static func element(_ id: Int32, _ i: Int32, _ p: Int32, _ n: Int32) { js_mesh_element(id, i, p, n) }
    static func free(_ id: Int32) { js_mesh_free(id) }
    static func level(_ id: Int32, _ v: Float) { js_level(id, v) }

    /// Which program in shaders.js draws a material.
    private enum Look: Float { case surface, flat, foliage, ground, sea, soak, person, hair, fuzz, vest, sign, glow }
    private static func look(_ m: SCNMaterial) -> Look {
        if m === Materials.foliage { return .foliage }
        if m === Materials.glow { return .glow }
        let s = m.shaderModifiers ?? [:], surface = s[.surface] ?? "", last = s[.fragment] ?? ""
        if surface.contains("gr_hash") { return .ground }
        if surface.contains("shore") { return .sea }
        if last.contains("rain") { return .soak }
        if surface.contains("float level") { return .vest }
        if last.contains("rgb /=") { return .fuzz }
        if last.contains("0.35") { return .hair }
        if surface.contains("_surface.position.xy") { return .sign }
        if m.lightingModel == .constant { return .flat }
        return surface.contains("diffuseTexcoord") || surface.contains("float e = 1.0") ? .person : .surface
    }
    nonisolated(unsafe) private static var materials: Int32 = 0
    static func describe(_ m: SCNMaterial, text: String?) {
        m.id = materials; materials += 1
        let c = m.diffuse.contents as? UIColor ?? .white, k = look(m)
        let v: [Float] = [k.rawValue, c.r, c.g, c.b, Float(m.transparency) * c.a, m.roughness.number ?? 0.6, m.metalness.number ?? 0, m.clearCoat.number ?? 0, m.blendMode == .add ? 1 : 0, m.writesToDepthBuffer ? 1 : 0, m.isDoubleSided ? 1 : 0,
                          m.value("grain") ?? 14, m.value("relief") ?? 1, Float((m.diffuse.contents as? UIImage)?.canvas ?? -1), Float(m.normal.intensity), m === Materials.glass ? 1 : 0]
        let maps = (text ?? (m.diffuse.contents as? UIImage)?.file ?? "") + "|" + ((m.normal.contents as? UIImage)?.file ?? m.pictures["kinds"].map { "#\($0)" } ?? "")
        v.withUnsafeBufferPointer { p in maps.web { js_material(m.id, Int32(Int(bitPattern: p.baseAddress!)), $0, $1) } }
        if let l = m.value("level") { js_level(m.id, l) }
    }

    // One draw: mesh, element, material, flags (1 casts a shadow), first bone row or -1, order; then twelve floats of matrix and one of opacity.
    nonisolated(unsafe) static var ints = ContiguousArray<Int32>(), floats = ContiguousArray<Float>(), bones = ContiguousArray<Float>()

    static func draw(_ scene: SCNScene) {
        ints.removeAll(keepingCapacity: true); floats.removeAll(keepingCapacity: true); bones.removeAll(keepingCapacity: true)
        walk(scene.rootNode, matrix_identity_float4x4, 1)
    }
    private static func walk(_ n: SCNNode, _ up: float4x4, _ fade: Float) {
        let a = fade * Float(n.opacity)
        if n.isHidden || a < 0.004 { return }
        let m = up * n.simdTransform
        if let g = n.geometry {
            var row: Int32 = -1
            if let s = n.skinner {
                row = Int32(bones.count / 12)
                for (b, o) in zip(s.bones, s.back) { var t = b.simdWorldTransform; t.columns.3 = t * SIMD4(o.x, o.y, o.z, 1); put(&bones, t) }
            }
            for i in 0..<g.count {
                guard !g.materials.isEmpty else { break }
                let mat = g.materials[min(i, g.materials.count - 1)]
                if mat.id < 0 { describe(mat, text: (g as? SCNText)?.string) }
                ints.append(g.mesh.id); ints.append(Int32(i)); ints.append(mat.id); ints.append(n.castsShadow ? 1 : 0); ints.append(row); ints.append(Int32(n.renderingOrder))
                put(&floats, m); floats.append(a)
            }
        }
        for c in n.childNodes { walk(c, m, a) }
    }
    /// Three rows of four.
    @inline(__always) private static func put(_ to: inout ContiguousArray<Float>, _ m: float4x4) {
        let c = m.columns
        to.append(c.0.x); to.append(c.1.x); to.append(c.2.x); to.append(c.3.x)
        to.append(c.0.y); to.append(c.1.y); to.append(c.2.y); to.append(c.3.y)
        to.append(c.0.z); to.append(c.1.z); to.append(c.2.z); to.append(c.3.z)
    }
}
