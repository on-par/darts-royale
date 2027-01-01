import Metal
import SceneKit
import simd

/// One GPU device, its compute programs, and the light and surface textures made once at launch.
final class Forge {
    static let shared = Forge()
    let device: MTLDevice, queue: MTLCommandQueue, library: MTLLibrary
    let sky: MTLTexture, cube: MTLTexture, detail: MTLTexture, hues: MTLTexture, traits: MTLTexture
    /// Surfaces in Forge.metal: the last is wear, laid over the others
    static let layers = 23
    static let sun = -simd_act(sunTurn, V3(0, 0, -1))
    static let sunTurn = simd_quatf(angle: 0.75, axis: V3(0, 1, 0)) * simd_quatf(angle: -0.83, axis: V3(1, 0, 0))
    private var programs: [String: MTLComputePipelineState] = [:]
    private let lock = NSLock()

    func program(_ name: String) -> MTLComputePipelineState {
        lock.lock(); defer { lock.unlock() }
        if let p = programs[name] { return p }
        let p = try! device.makeComputePipelineState(function: library.makeFunction(name: name)!); programs[name] = p; return p
    }

    private init() {
        device = MTLCreateSystemDefaultDevice()!; queue = device.makeCommandQueue()!; library = device.makeDefaultLibrary()!
        let device = device
        func texture(_ type: MTLTextureType, _ f: MTLPixelFormat, _ w: Int, _ h: Int, depth: Int = 1, layers: Int = 1, mips: Bool = true) -> MTLTexture {
            let d = MTLTextureDescriptor(); d.textureType = type; d.pixelFormat = f; d.width = w; d.height = h; d.depth = depth; d.arrayLength = layers
            d.mipmapLevelCount = mips ? Int(log2(Double(max(w, h)))) + 1 : 1; d.usage = [.shaderRead, .shaderWrite, .pixelFormatView]; d.storageMode = .private
            return device.makeTexture(descriptor: d)!
        }
        let small = Profile.shared.data.settings.quality == .low, side = small ? 512 : 1024
        detail = texture(.type2DArray, .rgba8Unorm, side, side, layers: Self.layers)
        hues = texture(.type2DArray, .rgba8Unorm, side / 2, side / 2, layers: Self.layers)
        traits = texture(.type2DArray, .rgba8Unorm, side / 2, side / 2, layers: Self.layers)
        sky = texture(.type2D, .rgba16Float, small ? 1024 : 2048, small ? 512 : 1024)
        cube = texture(.typeCube, .rgba16Float, 256, 256)
        let noise = texture(.type3D, .r8Unorm, 64, 64, depth: 64, mips: false)

        func run(_ body: (MTLCommandBuffer) -> Void) { let b = queue.makeCommandBuffer()!; body(b); b.commit() }
        func compute(_ b: MTLCommandBuffer, _ name: String, _ tex: [MTLTexture], _ size: MTLSize, _ set: (MTLComputeCommandEncoder) -> Void = { _ in }) {
            let e = b.makeComputeCommandEncoder()!, p = program(name); e.setComputePipelineState(p)
            for (i, t) in tex.enumerated() { e.setTexture(t, index: i) }; set(e)
            let w = p.threadExecutionWidth; e.dispatchThreads(size, threadsPerThreadgroup: MTLSize(width: w, height: size.height == 1 ? 1 : max(1, p.maxTotalThreadsPerThreadgroup / w), depth: 1)); e.endEncoding()
        }
        func mips(_ b: MTLCommandBuffer, _ t: MTLTexture) { let e = b.makeBlitCommandEncoder()!; e.generateMipmaps(for: t); e.endEncoding() }
        for i in 0..<Self.layers { run { b in
            var layer = Int32(i)
            compute(b, "forgeMaterials", [detail], MTLSize(width: side, height: side, depth: 1)) { $0.setBytes(&layer, length: 4, index: 0) }
            for (name, map) in [("forgeHues", hues), ("forgeTraits", traits)] { compute(b, name, [map], MTLSize(width: side / 2, height: side / 2, depth: 1)) { $0.setBytes(&layer, length: 4, index: 0) } }
        } }
        run { mips($0, detail); mips($0, hues); mips($0, traits) }
        run { compute($0, "forgeNoise", [noise], MTLSize(width: 64, height: 64, depth: 64)) }
        // Bands, so no single piece of work holds the GPU for long
        let bands = 8, rows = sky.height / bands
        for i in 0..<bands { run { b in
            var u = (SIMD4<Float>(Self.sun, 0), SIMD4<Float>(Float(i * rows), Float(rows), Float(sky.height), 0))
            compute(b, "forgeSky", [sky, noise], MTLSize(width: sky.width, height: rows, depth: 1)) { $0.setBytes(&u, length: 32, index: 0) }
        } }
        let faces = cube.makeTextureView(pixelFormat: .rgba16Float, textureType: .type2DArray, levels: 0..<1, slices: 0..<6)!
        let last = queue.makeCommandBuffer()!; mips(last, sky); compute(last, "forgeCube", [faces, sky], MTLSize(width: 256, height: 256, depth: 6)); mips(last, cube); last.commit(); last.waitUntilCompleted()
    }

    /// Gives a material the shared surface maps. `layer` is the surface used where the mesh does not name a pattern.
    static func dress(_ m: SCNMaterial, layer: Float, strength: Float = 1) {
        m.setValue(SCNMaterialProperty(contents: shared.detail), forKey: "detail"); m.setValue(SCNMaterialProperty(contents: shared.hues), forKey: "hues"); m.setValue(SCNMaterialProperty(contents: shared.traits), forKey: "traits"); m.setValue(NSNumber(value: depths), forKey: "depths"); m.setValue(NSNumber(value: depths > 0 ? steps : 0), forKey: "steps"); m.setValue(NSNumber(value: layer), forKey: "grain"); m.setValue(NSNumber(value: strength), forKey: "relief"); m.setValue(NSNumber(value: wear), forKey: "wear")
    }
    /// How strongly smears, scuffs and grime show; 0 leaves every surface factory clean. For captures: -wear 0
    static let wear = DebugLaunch.value("wear").flatMap(Float.init) ?? 1
    /// Whether surfaces have depth, shade their own hollows and show bare metal and glaze; 0 leaves only bent normals and roughness. For captures: -relief 0
    static let depths = DebugLaunch.value("relief").flatMap(Float.init) ?? 1
    /// How many steps the eye takes down into a surface before it meets it. None on Battery.
    static let steps: Float = [0, 8, 14][Profile.shared.data.settings.quality.rawValue]
    static let arguments = "#pragma arguments\ntexture2d_array<float> detail;\ntexture2d_array<float> hues;\ntexture2d_array<float> traits;\nfloat grain;\nfloat relief;\nfloat wear;\nfloat depths;\nfloat steps;\n"
    /// Finds how far to slide `q`, in metres along a surface, so near relief hides what is behind it. Expects `q`, `lay`, `size`, `deep`, `gx`, `gy` and `V`: the way to the eye along the surface's two directions and out of it.
    static let sink = """
        float2 slope = -V.xy / max(V.z, 0.28); float d = 0.0, was = 0.0, h = 0.0, prev = 0.0;
        for (int i = 0; i < 24; i++) { h = deep * (1.0 - traits.sample(ds, (q + slope * d) / size, lay, gradient2d(gx, gy)).r); if (d >= h || float(i) >= steps) break; was = d; prev = h; d += deep / steps; }
        float over = d - h, under = prev - was; q += slope * (d > 0.0 ? mix(d, was, saturate(over / max(over + under, 1e-6))) : 0.0);
    """
    /// How deep each surface goes, in metres: the size of `rangeOf` in Forge.metal.
    static let depthTable = "const float deeps[23] = { 0.0035, 0.0143, 0.0133, 0.0122, 0.0285, 0.007, 0.0055, 0.0246, 0.0036, 0.030, 0.025, 0.015, 0.010, 0.0135, 0.00005, 0.00007, 0.0006, 0.0127, 0.0233, 0.0096, 0.036, 0.0007, 0.0012 };"
}
