import SceneKit
import MetalKit
import UIKit
import simd

/// Draws a SceneKit scene through our own HDR pipeline. SceneKit does geometry, materials and shadow maps; everything after that is in Post.metal.
final class PipelineView: UIView {
    override class var layerClass: AnyClass { CAMetalLayer.self }
    private var metal: CAMetalLayer { layer as! CAMetalLayer }
    weak var source: PipelineSource?
    var quality = Quality.high { didSet { if quality != oldValue { setNeedsLayout() } } }
    /// Called once on the main thread when frames are flowing smoothly, so whatever covers the view can go.
    var onReady: (() -> Void)?
    private var firstDraw: CFTimeInterval = 0, lastDraw: CFTimeInterval = 0, smoothRun = 0, ready = false
    /// The first frames build shaders and upload meshes, which can take a second. Wait for a run of quick ones, but never for ever.
    private func checkReady() {
        guard !ready else { return }
        let now = CACurrentMediaTime()
        if firstDraw == 0 { firstDraw = now } else { smoothRun = now - lastDraw < 0.06 ? smoothRun + 1 : 0 }
        lastDraw = now
        guard now - firstDraw > 0.5 && smoothRun >= 8 || now - firstDraw > 5 else { return }
        ready = true
        DispatchQueue.main.async { [weak self] in self?.onReady?(); self?.onReady = nil }
    }
    var fps = 60 { didSet { link?.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: Float(fps), preferred: Float(fps)) } }
    private let renderer: SCNRenderer, eye = SCNNode(), eyeCamera = SCNCamera(), camera: SCNNode
    /// A second camera where the sun is. What it sees first is what the sun lights, which is how the mist knows where the rays are.
    private let sunEye = SCNNode(), sunCamera = SCNCamera()
    private var toSun = matrix_identity_float4x4
    /// A third camera under the water, where a mirror would put this one. What it sees is what the water shows.
    private let mirrorEye = SCNNode(), mirrorCamera = SCNCamera()
    /// 0 switches the mirror image off, leaving the sea its screen-space reflections. For captures: -mirror 0
    var mirrors = DebugLaunch.value("mirror").flatMap(Float.init) ?? 1
    /// Strength of the light rays; 0 switches them off. For captures: -rays 0.5
    var rays = DebugLaunch.value("rays").flatMap(Float.init) ?? 1
    /// How strongly distance drains colour and contrast and turns things blue; 0 leaves only the plain haze. For captures: -depth 0
    /// How wide the lens is open in the menus; 0 keeps everything sharp. For captures: -focus 0
    var aperture = DebugLaunch.value("focus").flatMap(Float.init) ?? 1
    var depth = DebugLaunch.value("depth").flatMap(Float.init) ?? 1
    /// For captures: -eye "x,y,z,x,y,z" holds the camera at the first point, looking at the second.
    private static let pinned: [Float]? = DebugLaunch.value("eye").map { $0.split(separator: ",").compactMap { Float($0) } }.flatMap { $0.count == 6 ? $0 : nil }
    private var link: CADisplayLink?, thread: Thread?, started: CFTimeInterval = 0
    private let forge = Forge.shared, gate = DispatchSemaphore(value: 2), lock = NSLock()
    private var pending: (CGSize, Quality) = (.zero, .high), asleep = false, stopped = false

    init(scene: SCNScene, camera: SCNNode) {
        renderer = SCNRenderer(device: Forge.shared.device, options: nil); self.camera = camera
        super.init(frame: .zero)
        renderer.scene = scene; renderer.usesReverseZ = true; renderer.isPlaying = true
        eye.camera = eyeCamera; camera.addChildNode(eye); renderer.pointOfView = eye
        sunCamera.usesOrthographicProjection = true; sunEye.camera = sunCamera; sunEye.simdOrientation = Forge.sunTurn; scene.rootNode.addChildNode(sunEye); mirrorEye.camera = mirrorCamera; scene.rootNode.addChildNode(mirrorEye)
        metal.device = forge.device; metal.pixelFormat = .bgra8Unorm; metal.framebufferOnly = true; metal.isOpaque = true; metal.maximumDrawableCount = 3; metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        isUserInteractionEnabled = false
        let n = NotificationCenter.default
        n.addObserver(self, selector: #selector(sleep), name: UIApplication.didEnterBackgroundNotification, object: nil)
        n.addObserver(self, selector: #selector(wake), name: UIApplication.willEnterForegroundNotification, object: nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    deinit { NotificationCenter.default.removeObserver(self) }

    // MARK: Clock

    @objc private func sleep() { lock.lock(); asleep = true; lock.unlock() }       // waits for a frame in progress: iOS forbids GPU work in the background
    @objc private func wake() { lock.lock(); asleep = false; fresh = true; lock.unlock() }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { lock.lock(); stopped = true; lock.unlock(); link?.invalidate(); link = nil; return }
        guard link == nil else { return }
        lock.lock(); stopped = false; lock.unlock()
        let l = CADisplayLink(target: Ticker(self), selector: #selector(Ticker.tick(_:))); link = l; fps = fps + 0
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: Float(fps), preferred: Float(fps))
        let th = Thread { l.add(to: .current, forMode: .default); while RunLoop.current.run(mode: .default, before: .distantFuture) {} }
        th.name = "render"; th.qualityOfService = .userInteractive; th.stackSize = 4 << 20; th.start(); thread = th
    }
    private final class Ticker { weak var v: PipelineView?; init(_ v: PipelineView) { self.v = v }
        @objc func tick(_ l: CADisplayLink) { if let v { autoreleasepool { v.draw(l.targetTimestamp) } } else { l.invalidate() } } }
    override func layoutSubviews() {
        super.layoutSubviews()
        let native = traitCollection.displayScale > 0 ? traitCollection.displayScale : 2, s = quality == .low ? min(native, 1.5) : quality == .medium ? min(native, 2) : min(native, 2.5)
        lock.lock(); pending = (CGSize(width: (bounds.width * s).rounded(), height: (bounds.height * s).rounded()), quality); lock.unlock()
    }

    // MARK: Targets

    private var out = SIMD2<Int>(0, 0), cap = SIMD2<Int>(0, 0), tier = Quality.high
    private var tex: [String: MTLTexture] = [:], bloom: [MTLTexture] = [], bloomUp: [MTLTexture] = []
    private var flip = false, fresh = true, index = 0, prevVP = matrix_identity_float4x4, last: [ObjectIdentifier: float4x4] = [:]
    private lazy var adapt = forge.device.makeBuffer(length: 16, options: .storageModeShared)!
    /// Share of the output resolution that SceneKit draws at. The temporal pass rebuilds the rest; this moves to hold the frame rate.
    private var scale: Float = 0.8, slow: Float = 0
    private static let present: MTLRenderPipelineState = {
        let f = Forge.shared, d = MTLRenderPipelineDescriptor(); d.vertexFunction = f.library.makeFunction(name: "screenV"); d.fragmentFunction = f.library.makeFunction(name: "screenF"); d.colorAttachments[0].pixelFormat = .bgra8Unorm
        return try! f.device.makeRenderPipelineState(descriptor: d)
    }()
    private var ceiling: Float { tier == .low ? 0.67 : tier == .medium ? 0.77 : 0.87 }
    private var floorScale: Float { tier == .low ? 0.45 : 0.5 }

    private func allocate(_ size: CGSize, _ q: Quality) {
        tier = q; out = SIMD2(Int(size.width), Int(size.height)); scale = ceiling; fresh = true; index = 0
        cap = SIMD2(Int((Float(out.x) * ceiling).rounded(.up)), Int((Float(out.y) * ceiling).rounded(.up))); metal.drawableSize = size
        func make(_ f: MTLPixelFormat, _ w: Int, _ h: Int, _ u: MTLTextureUsage = [.shaderRead, .shaderWrite]) -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: max(1, w), height: max(1, h), mipmapped: false); d.usage = u; d.storageMode = .private; return forge.device.makeTexture(descriptor: d)!
        }
        tex = ["color": make(.rgba16Float, cap.x, cap.y, [.renderTarget, .shaderRead]), "depth": make(.depth32Float, cap.x, cap.y, [.renderTarget, .shaderRead]), "shade": make(.rgba16Float, (cap.x + 1) / 2, (cap.y + 1) / 2),
               "lit": make(.rgba16Float, cap.x, cap.y), "velocity": make(.rg16Float, cap.x, cap.y), "tiles": make(.rg16Float, (cap.x + 15) / 16, (cap.y + 15) / 16),
               "a": make(.rgba16Float, out.x, out.y), "b": make(.rgba16Float, out.x, out.y), "blur": make(.rgba16Float, out.x, out.y), "lens": make(.rgba16Float, out.x, out.y),
               "air": make(.rgba16Float, (cap.x + 1) / 2, (cap.y + 1) / 2)]
        // The sun's view is only drawn on High. Its colour image is never read; it has the scene's format so SceneKit can reuse the shaders it has already built.
        // The mirror image is drawn at half size, and only on High. Elsewhere it is a dot nobody reads
        let mw = q == .high ? (cap.x + 1) / 2 : 2, mh = q == .high ? (cap.y + 1) / 2 : 2; tex["mirror"] = make(.rgba16Float, mw, mh, [.renderTarget, .shaderRead]); tex["mirrorDepth"] = make(.depth32Float, mw, mh, [.renderTarget])
        if q == .high { tex["sunDepth"] = make(.depth32Float, 1024, 1024, [.renderTarget, .shaderRead]); tex["sunColor"] = make(.rgba16Float, 1024, 1024, [.renderTarget]) }
        bloom = []; bloomUp = []; var w = out.x / 2, h = out.y / 2
        for _ in 0..<6 { bloom.append(make(.rgba16Float, w, h)); bloomUp.append(make(.rgba16Float, w, h)); w /= 2; h /= 2 }
    }

    // MARK: Frame

    private struct Frame { var viewToWorld, prevViewProj, worldToView: float4x4; var proj, clip, size, cam, sun, sunW: SIMD4<Float>; var opt: SIMD4<UInt32>; var toSun: float4x4; var mist, fog, focus, pond: SIMD4<Float> }
    private struct Volume { var toLocal, toPrev: float4x4; var ext: SIMD4<Float> }
    private static func halton(_ i: Int, _ b: Int) -> Float { var f: Float = 1, r: Float = 0, k = i; while k > 0 { f /= Float(b); r += f * Float(k % b); k /= b }; return r }

    private func draw(_ now: CFTimeInterval) {
        lock.lock(); defer { lock.unlock() }
        guard !asleep, !stopped, let source, let base = camera.camera, pending.0.width > 1 else { return }
        if SIMD2(Int(pending.0.width), Int(pending.0.height)) != out || pending.1 != tier { allocate(pending.0, pending.1) }
        let t0 = CACurrentMediaTime()
        guard gate.wait(timeout: .now() + 0.25) == .success else { return }
        if started == 0 { started = now }
        let time = now - started
        let t1 = CACurrentMediaTime()
        source.frame(renderer, at: time)
        if let e = Self.pinned { SCNTransaction.begin(); SCNTransaction.animationDuration = 0; camera.simdPosition = V3(e[0], e[1], e[2]); camera.simdLook(at: V3(e[3], e[4], e[5])); SCNTransaction.commit() }
        let t2 = CACurrentMediaTime()
        guard let drawable = metal.nextDrawable(), let cb = forge.queue.makeCommandBuffer() else { gate.signal(); return }

        let t3 = CACurrentMediaTime()
        // Shift the camera by a fraction of a pixel each frame; the temporal pass adds the samples together
        let rs = SIMD2(max(16, Int(Float(out.x) * scale)) & ~1, max(16, Int(Float(out.y) * scale)) & ~1), rf = SIMD2<Float>(Float(rs.x), Float(rs.y))
        let phase = index % 16 + 1, jit = SIMD2((Self.halton(phase, 2) - 0.5) * 2 / rf.x, (Self.halton(phase, 3) - 0.5) * 2 / rf.y)
        let n = Float(base.zNear), f = Float(base.zFar), p11 = 1 / tan(Float(base.fieldOfView) * .pi / 360), p00 = p11 * Float(out.y) / Float(out.x)
        var P = projection(p00: p00, p11: p11, near: n, far: f)
        let steady = P; P[2][0] = -jit.x; P[2][1] = -jit.y
        SCNTransaction.begin(); SCNTransaction.animationDuration = 0
        eyeCamera.zNear = base.zNear; eyeCamera.zFar = base.zFar; eyeCamera.projectionDirection = .vertical; eyeCamera.fieldOfView = base.fieldOfView; eyeCamera.projectionTransform = SCNMatrix4(P)
        SCNTransaction.commit()

        let world = camera.simdWorldTransform, view = world.inverse, pos = V3(world.columns.3.x, world.columns.3.y, world.columns.3.z), vp = steady * view
        var vols: [Volume] = [], seen: [ObjectIdentifier: float4x4] = [:]
        for m in source.movers.sorted(by: { simd_length_squared($0.node.simdWorldPosition - pos) < simd_length_squared($1.node.simdWorldPosition - pos) }) where vols.count < 24 {
            let t = m.node.simdWorldTransform, k = ObjectIdentifier(m.node); seen[k] = t
            if let was = last[k], simd_length(was.columns.3 - t.columns.3) < 4 { let inv = t.inverse; vols.append(Volume(toLocal: float4x4(translation: -m.centre) * inv, toPrev: was * inv, ext: SIMD4(m.half, 0))) }
        }
        last = seen
        let sv = view * SIMD4(Forge.sun, 0)
        var u = Frame(viewToWorld: world, prevViewProj: fresh ? vp : prevVP, worldToView: view, proj: SIMD4(p00, p11, jit.x, jit.y), clip: SIMD4(n, f, Float(time), Float(index % 1024)),
                      size: SIMD4(rf.x, rf.y, Float(out.x), Float(out.y)), cam: SIMD4(pos, 0.88), sun: SIMD4(sv.x, sv.y, sv.z, source.shutter * 0.5), sunW: SIMD4(Forge.sun, fresh ? 1 : 0),
                      opt: SIMD4(UInt32(tier.rawValue), UInt32(vols.count), source.hasSea ? 1 : 0, 0), toSun: toSun, mist: source.mist, fog: SIMD4(0, 0, 0, depth), focus: SIMD4(tier == .low ? 0 : source.focus * (aperture > 0 ? 1 : 0), Float(out.y) * 0.011, Float(out.y) * 0.018 * aperture, tier == .high ? 32 : 16), pond: source.pond)
        prevVP = vp

        // Every other frame, depth as the sun sees it: a box 150 m wide around what is in front of the camera, moved in whole texels so its edges do not crawl
        let reach: Float = 75
        if let sunDepth = tex["sunDepth"], rays > 0 {
            if index % 2 == 0 {
                let turn = float3x3(Forge.sunTurn), ahead = simd_normalize(V3(-world.columns.2.x, 0, -world.columns.2.z) + V3(0, 0, 1e-5)), mid = pos + ahead * reach * 0.6
                let step = 2 * reach / Float(sunDepth.width), sx = (simd_dot(mid, turn.columns.0) / step).rounded() * step, sy = (simd_dot(mid, turn.columns.1) / step).rounded() * step
                let at = turn.columns.0 * sx + turn.columns.1 * sy + turn.columns.2 * (simd_dot(mid, turn.columns.2) + 200), near: Float = 1, far: Float = 400
                SCNTransaction.begin(); SCNTransaction.animationDuration = 0
                sunEye.simdPosition = at; sunCamera.zNear = Double(near); sunCamera.zFar = Double(far); sunCamera.orthographicScale = Double(reach)
                sunCamera.projectionTransform = SCNMatrix4(float4x4(SIMD4(1 / reach, 0, 0, 0), SIMD4(0, 1 / reach, 0, 0), SIMD4(0, 0, -1 / (far - near), 0), SIMD4(0, 0, -near / (far - near), 1)))
                SCNTransaction.commit()
                // With reverse Z on, SceneKit stores 1 at the near plane and 0 at the far one
                toSun = float4x4(SIMD4(0.5 / reach, 0, 0, 0), SIMD4(0, -0.5 / reach, 0, 0), SIMD4(0, 0, 1 / (far - near), 0), SIMD4(0.5, 0.5, far / (far - near), 1)) * sunEye.simdWorldTransform.inverse
                let sp = MTLRenderPassDescriptor()
                sp.colorAttachments[0].texture = tex["sunColor"]; sp.colorAttachments[0].loadAction = .dontCare; sp.colorAttachments[0].storeAction = .dontCare
                sp.depthAttachment.texture = sunDepth; sp.depthAttachment.loadAction = .clear; sp.depthAttachment.clearDepth = 0; sp.depthAttachment.storeAction = .store
                renderer.pointOfView = sunEye
                renderer.render(atTime: time, viewport: CGRect(x: 0, y: 0, width: sunDepth.width, height: sunDepth.height), commandBuffer: cb, passDescriptor: sp)
                renderer.pointOfView = eye
            }
            u.toSun = toSun; u.fog = SIMD4(rays, tier == .high ? 24 : 14, reach * 1.4, depth)
        }

        // The world as the water shows it: drawn from under the surface, with everything below the waterline cut away
        let glass = source.mirror(from: pos)
        if tier == .high, mirrors > 0, glass.y > 0, let image = tex["mirror"] {
            let twin = mirrored(world, height: glass.x), plane = twin.transpose * SIMD4<Float>(0, 1, 0, -glass.x - 0.02)      // just above the surface, or the water itself would be in the picture, seen from below
            SCNTransaction.begin(); SCNTransaction.animationDuration = 0
            mirrorEye.simdTransform = twin; mirrorCamera.zNear = base.zNear; mirrorCamera.zFar = base.zFar; mirrorCamera.projectionTransform = SCNMatrix4(projection(steady, cutAt: plane))
            SCNTransaction.commit()
            let mp = MTLRenderPassDescriptor()
            mp.colorAttachments[0].texture = image; mp.colorAttachments[0].loadAction = .clear; mp.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0); mp.colorAttachments[0].storeAction = .store
            mp.depthAttachment.texture = tex["mirrorDepth"]; mp.depthAttachment.loadAction = .clear; mp.depthAttachment.clearDepth = 0; mp.depthAttachment.storeAction = .dontCare
            renderer.pointOfView = mirrorEye
            renderer.render(atTime: time, viewport: CGRect(x: 0, y: 0, width: (rs.x + 1) / 2, height: (rs.y + 1) / 2), commandBuffer: cb, passDescriptor: mp)
            renderer.pointOfView = eye; u.opt.w = UInt32(glass.y); u.pond.y = glass.x
        }

        let t4 = CACurrentMediaTime()
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = tex["color"]; pass.colorAttachments[0].loadAction = .clear; pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0); pass.colorAttachments[0].storeAction = .store
        pass.depthAttachment.texture = tex["depth"]; pass.depthAttachment.loadAction = .clear; pass.depthAttachment.clearDepth = 0; pass.depthAttachment.storeAction = .store
        renderer.render(atTime: time, viewport: CGRect(x: 0, y: 0, width: rs.x, height: rs.y), commandBuffer: cb, passDescriptor: pass)
        let t5 = CACurrentMediaTime()

        func run(_ name: String, _ t: [MTLTexture], _ w: Int, _ h: Int, _ set: (MTLComputeCommandEncoder) -> Void = { _ in }) {
            let e = cb.makeComputeCommandEncoder()!, p = forge.program(name); e.label = name; e.setComputePipelineState(p); e.setBytes(&u, length: MemoryLayout<Frame>.stride, index: 0)
            for (i, x) in t.enumerated() { e.setTexture(x, index: i) }; set(e)
            let tw = p.threadExecutionWidth; e.dispatchThreads(MTLSize(width: w, height: h, depth: 1), threadsPerThreadgroup: MTLSize(width: tw, height: h == 1 ? 1 : p.maxTotalThreadsPerThreadgroup / tw, depth: 1)); e.endEncoding()
        }
        let color = tex["color"]!, depth = tex["depth"]!, half = tex["shade"]!, lit = tex["lit"]!, vel = tex["velocity"]!, hist = tex[flip ? "a" : "b"]!, cur = tex[flip ? "b" : "a"]!
        if tier != .low { run("shade", [depth, half], (rs.x + 1) / 2, (rs.y + 1) / 2) }
        if u.fog.x > 0 { run("mist", [depth, tex["sunDepth"]!, tex["air"]!], (rs.x + 1) / 2, (rs.y + 1) / 2) }
        run("compose", [color, depth, half, forge.sky, lit, vel, tex["air"]!, tex["mirror"]!], rs.x, rs.y) { e in
            e.setBuffer(self.adapt, offset: 0, index: 2)
            if vols.isEmpty { var z = SIMD4<Float>.zero; e.setBytes(&z, length: 16, index: 1) } else { e.setBuffer(self.forge.device.makeBuffer(bytes: vols, length: MemoryLayout<Volume>.stride * vols.count, options: .storageModeShared), offset: 0, index: 1) }
        }
        run("temporal", [lit, depth, vel, hist, cur], out.x, out.y)
        var final = cur
        if u.focus.x > 0 { run("lens", [cur, depth, tex["lens"]!], out.x, out.y); final = tex["lens"]! }
        if source.shutter > 0, tier != .low {
            run("tileMax", [vel, tex["tiles"]!], (rs.x + 15) / 16, (rs.y + 15) / 16)
            run("motionBlur", [final, vel, tex["tiles"]!, depth, tex["blur"]!], out.x, out.y); final = tex["blur"]!
        }
        for i in 0..<bloom.count { run("bloomDown", [i == 0 ? final : bloom[i - 1], bloom[i]], bloom[i].width, bloom[i].height) { e in var first: UInt32 = i == 0 ? 1 : 0; e.setBytes(&first, length: 4, index: 0) } }
        run("meter", [bloom[bloom.count - 1]], 1, 1) { e in e.setBuffer(self.adapt, offset: 0, index: 0); e.setBytes(&u, length: MemoryLayout<Frame>.stride, index: 1) }
        for i in stride(from: bloom.count - 2, through: 0, by: -1) { run("bloomUp", [i == bloom.count - 2 ? bloom[i + 1] : bloomUp[i + 1], bloom[i], bloomUp[i]], bloom[i].width, bloom[i].height) }

        let last = MTLRenderPassDescriptor(); last.colorAttachments[0].texture = drawable.texture; last.colorAttachments[0].loadAction = .dontCare; last.colorAttachments[0].storeAction = .store
        let e = cb.makeRenderCommandEncoder(descriptor: last)!; e.setRenderPipelineState(Self.present); e.setFragmentTexture(final, index: 0); e.setFragmentTexture(bloomUp[0], index: 1)
        e.setFragmentBytes(&u, length: MemoryLayout<Frame>.stride, index: 0); e.setFragmentBuffer(adapt, offset: 0, index: 1); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding()
        cb.present(drawable)
        let gate = gate
        cb.addCompletedHandler { [weak self] b in gate.signal(); let ms = Float((b.gpuEndTime - b.gpuStartTime) * 1000); self?.measured(ms) }
        cb.commit()
        fresh = false; flip.toggle(); index += 1
        checkReady()
        let t6 = CACurrentMediaTime(), now5 = SIMD8<Double>(t1 - t0, t2 - t1, t3 - t2, t4 - t3, t5 - t4, t6 - t5, 0, 0) * 1000; cpu += (now5 - cpu) * 0.03
        if fpsNow.count > 239 { fpsNow.removeFirst() }; fpsNow.append(now)
        adjust()
    }

    // MARK: Holding the frame rate

    private let meterLock = NSLock()
    private var gpu: Float = 0, settle = 0, fpsNow: [CFTimeInterval] = []
    private func measured(_ ms: Float) { meterLock.lock(); gpu = gpu == 0 ? ms : gpu + (ms - gpu) * 0.08; meterLock.unlock() }
    private func adjust() {
        settle += 1; guard settle > 45 else { return }
        meterLock.lock(); let g = gpu; meterLock.unlock()
        let budget = 1000 / Float(fps) * 0.80, heat = ProcessInfo.processInfo.thermalState, top = heat == .critical ? floorScale : heat == .serious ? min(ceiling, 0.62) : ceiling
        let was = scale
        if g > budget || scale > top { scale = max(floorScale, min(top, scale - 0.06)) } else if g < budget * 0.70 { scale = min(top, scale + 0.03) }
        if scale != was { settle = 0 }
        if DebugLaunch.has("stats"), index % 120 < 46, fpsNow.count > 1 { print(stats) }
    }
    /// Smoothed milliseconds: waiting for the GPU, game, waiting for a screen buffer, motion, SceneKit, post.
    private var cpu = SIMD8<Double>.zero
    var stats: String { String(format: "wait %.1f game %.1f screen %.1f motion %.1f scenekit %.1f post %.1f | ", cpu[0], cpu[1], cpu[2], cpu[3], cpu[4], cpu[5]) + String(format: "gpu %.1f ms  %.0f fps  scale %.2f  %dx%d", gpu, Double(fpsNow.count - 1) / max(0.001, fpsNow.last! - fpsNow.first!), scale, out.x, out.y) }
}
