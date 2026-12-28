import Foundation

// A small stand-in for SceneKit. The game builds and poses the same node tree it does on iOS; Bridge.swift walks it each frame and hands WebGL a list of draws.

struct SCNVector3 { var x: Float, y: Float, z: Float }

// MARK: Materials

final class SCNMaterialProperty {
    var contents: Any?, intensity: CGFloat = 1, maxAnisotropy: CGFloat = 1
    var mipFilter = Filter.linear, wrapS = Wrap.clamp, wrapT = Wrap.clamp
    enum Filter { case linear }
    enum Wrap { case clamp, `repeat` }
    init(contents: Any? = nil) { self.contents = contents }
    var number: Float? { (contents as? CGFloat).map { Float($0) } }
}
final class SCNMaterial {
    enum Lighting { case physicallyBased, constant }
    enum Blend { case alpha, add }
    enum Transparency { case dualLayer, singleLayer }
    enum Entry { case geometry, surface, fragment }
    var lightingModel = Lighting.physicallyBased, blendMode = Blend.alpha, transparencyMode = Transparency.singleLayer
    let diffuse = SCNMaterialProperty(), metalness = SCNMaterialProperty(), roughness = SCNMaterialProperty(), normal = SCNMaterialProperty(), clearCoat = SCNMaterialProperty(), clearCoatRoughness = SCNMaterialProperty(), multiply = SCNMaterialProperty()
    var transparency: CGFloat = 1, isDoubleSided = false, writesToDepthBuffer = true
    var shaderModifiers: [Entry: String]?, name: String?
    private var values: [String: Float] = [:]
    /// Pictures we drew and handed to a shader by name
    private(set) var pictures: [String: Int32] = [:]
    func setValue(_ v: Any?, forKey k: String) {
        if let n = v as? NSNumber { values[k] = n.value } else if let f = v as? Float { values[k] = f } else if let i = (v as? SCNMaterialProperty)?.contents as? UIImage, i.canvas > 0 { pictures[k] = i.canvas }
        if k == "level", id >= 0 { WebGL.level(id, value("level") ?? 4) }
    }
    func value(_ k: String) -> Float? { values[k] }
    var id: Int32 = -1          // given out when it is first drawn
}

// MARK: Geometry

final class SCNGeometrySource {
    enum Semantic { case vertex, normal, color, texcoord, boneWeights, boneIndices }
    let data: Data, semantic: Semantic, count: Int, parts: Int, bytes: Int, offset: Int, stride: Int
    init(data: Data, semantic: Semantic, vectorCount: Int, usesFloatComponents: Bool, componentsPerVector: Int, bytesPerComponent: Int, dataOffset: Int, dataStride: Int) {
        self.data = data; self.semantic = semantic; count = vectorCount; parts = componentsPerVector; bytes = bytesPerComponent; offset = dataOffset; stride = dataStride
    }
}
final class SCNGeometryElement {
    enum Primitive { case triangles }
    let data: Data, indexCount: Int
    init(data: Data, primitiveType: Primitive, primitiveCount: Int, bytesPerIndex: Int) { self.data = data; indexCount = primitiveCount * 3 }
    init(indices: [UInt32], primitiveType: Primitive) { data = indices.withUnsafeBytes { Data($0) }; indexCount = indices.count }
}
/// Vertex buffers on the graphics card. They go when the last geometry using them does.
final class GPUMesh {
    nonisolated(unsafe) private static var last: Int32 = 0
    let id: Int32
    init(_ sources: [SCNGeometrySource], _ elements: [SCNGeometryElement]) {
        Self.last += 1; id = Self.last
        WebGL.begin(id, Int32(sources[0].count))
        for s in sources { let slot: Int32 = switch s.semantic { case .vertex: 0; case .normal: 1; case .color: 2; case .texcoord: 3; case .boneWeights: 4; case .boneIndices: 5 }
            s.data.withUnsafeBytes { WebGL.source(id, slot, Int32(Int(bitPattern: $0.baseAddress!)) + Int32(s.offset), Int32(s.stride)) } }
        for (i, e) in elements.enumerated() where e.indexCount > 0 { e.data.withUnsafeBytes { WebGL.element(id, Int32(i), Int32(Int(bitPattern: $0.baseAddress!)), Int32(e.indexCount)) } }
    }
    deinit { WebGL.free(id) }
}
class SCNGeometry {
    var materials: [SCNMaterial] = []
    var firstMaterial: SCNMaterial? { get { materials.first } set { if let m = newValue { materials = [m] } } }
    fileprivate var made: GPUMesh?, parts = 0
    init() {}
    init(sources: [SCNGeometrySource], elements: [SCNGeometryElement]) { made = GPUMesh(sources, elements); parts = elements.count }
    /// Same buffers, its own materials.
    func copy() -> Any { let g = SCNGeometry(); g.made = mesh; g.parts = count; g.materials = materials; return g }
    fileprivate func build() -> Mesh { Mesh() }
    var mesh: GPUMesh { if let m = made { return m }; let g = build().geometry(SCNMaterial()); made = g.made; parts = 1; return made! }
    var count: Int { _ = mesh; return parts }
}
private let white = RGB(0xFFFFFF)
final class SCNSphere: SCNGeometry {
    let radius: CGFloat; var segmentCount = 20
    init(radius: CGFloat) { self.radius = radius; super.init() }
    override fileprivate func build() -> Mesh { let m = Mesh(); m.sphere(.zero, V3(repeating: Float(radius) * 2), white, seg: segmentCount, rings: max(5, segmentCount / 2)); return m }
}
final class SCNCylinder: SCNGeometry {
    let radius: CGFloat, height: CGFloat; var radialSegmentCount = 20
    init(radius: CGFloat, height: CGFloat) { self.radius = radius; self.height = height; super.init() }
    override fileprivate func build() -> Mesh { let m = Mesh(); m.cylinder(.zero, r: Float(radius), h: Float(height), white, seg: radialSegmentCount); return m }
}
final class SCNCone: SCNGeometry {
    let top: Float, bottom: Float, height: Float; var radialSegmentCount = 20
    init(topRadius: CGFloat, bottomRadius: CGFloat, height: CGFloat) { top = Float(topRadius); bottom = Float(bottomRadius); self.height = Float(height); super.init() }
    override fileprivate func build() -> Mesh { let m = Mesh(); m.lathe(.zero, [V2(0, -height / 2), V2(bottom, -height / 2), V2(top, height / 2), V2(0, height / 2)], white, seg: radialSegmentCount); return m }
}
/// Only ever used as a thin wall, so one skin is enough.
final class SCNTube: SCNGeometry {
    let radius: Float, height: Float; var radialSegmentCount = 48
    init(innerRadius: CGFloat, outerRadius: CGFloat, height: CGFloat) { radius = Float(outerRadius); self.height = Float(height); super.init() }
    override fileprivate func build() -> Mesh { let m = Mesh(); m.lathe(.zero, [V2(radius, -height / 2), V2(radius, height / 2)], white, seg: radialSegmentCount); return m }
}
final class SCNTorus: SCNGeometry {
    let ring: Float, pipe: Float; var ringSegmentCount = 48, pipeSegmentCount = 8
    init(ringRadius: CGFloat, pipeRadius: CGFloat) { ring = Float(ringRadius); pipe = Float(pipeRadius); super.init() }
    override fileprivate func build() -> Mesh {
        let m = Mesh(), c = white.linear
        var rows: [[UInt32]] = []
        for i in 0...ringSegmentCount {
            let a = Float(i) / Float(ringSegmentCount) * 2 * .pi, o = V3(cos(a), 0, sin(a))
            rows.append((0...pipeSegmentCount).map { k in let b = Float(k) / Float(pipeSegmentCount) * 2 * .pi, n = o * cos(b) + V3(0, sin(b), 0); return m.v(o * ring + n * pipe, n, c) })
        }
        for i in 0..<ringSegmentCount { for k in 0..<pipeSegmentCount { m.quad(rows[i][k], rows[i + 1][k], rows[i + 1][k + 1], rows[i][k + 1]) } }
        return m
    }
}
final class SCNPlane: SCNGeometry {
    let size: V2
    init(width: CGFloat, height: CGFloat) { size = V2(Float(width), Float(height)); super.init() }
    override fileprivate func build() -> Mesh { let m = Mesh(), h = size / 2; m.face([V3(-h.x, -h.y, 0), V3(h.x, -h.y, 0), V3(h.x, h.y, 0), V3(-h.x, h.y, 0)], white.linear); return m }
}
/// A flat sign: the words are painted by the browser and cut out by the shader.
final class SCNText: SCNGeometry {
    let string: String; var font: UIFont?, flatness: CGFloat = 0.1
    init(string: String, extrusionDepth: CGFloat) { self.string = string; super.init() }
    private var size: V2 { let s = Float(font?.pointSize ?? 1); return V2(s * 0.72 * Float(string.count), s * 1.2) }
    var boundingBox: (min: V3, max: V3) { (.zero, V3(size.x, size.y, 0)) }
    override fileprivate func build() -> Mesh {
        let m = Mesh(), s = size, c = white.linear
        for z in 0..<2 { // front, and the same words seen from behind
            let n = V3(0, 0, z == 0 ? 1 : -1)
            let i = [V2(0, 0), V2(1, 0), V2(1, 1), V2(0, 1)].map { p -> UInt32 in m.pattern = p.x; m.accent = p.y; return m.v(V3(p.x * s.x, p.y * s.y, z == 0 ? 0.03 : 0), n, c) }
            m.quad(i[0], i[1], i[2], i[3])
        }
        return m
    }
}

// MARK: Nodes

final class SCNLight {
    enum Kind { case directional }; enum ShadowMode { case deferred, forward }
    var type = Kind.directional, intensity: CGFloat = 1000, color: UIColor = .white, castsShadow = false, shadowMode = ShadowMode.forward, automaticallyAdjustsShadowProjection = true
    var shadowRadius: CGFloat = 1, zFar: CGFloat = 100, zNear: CGFloat = 1, orthographicScale: CGFloat = 1, shadowColor: UIColor = .black, shadowBias: CGFloat = 1
    var shadowMapSize = CGSize.zero, shadowCascadeCount = 1, maximumShadowDistance: CGFloat = 80, shadowSampleCount = 4
}
final class SCNCamera {
    enum Projection { case vertical }
    var zNear: CGFloat = 0.1, zFar: CGFloat = 900, fieldOfView: CGFloat = 60, projectionDirection = Projection.vertical
}
struct SCNMatrix4 { var offset: V3 }
func SCNMatrix4MakeTranslation(_ x: Float, _ y: Float, _ z: Float) -> SCNMatrix4 { SCNMatrix4(offset: V3(x, y, z)) }
/// Bones here only ever move away from a rest pose that is not turned, so an offset undoes it.
final class SCNSkinner {
    let bones: [SCNNode], back: [V3]; var skeleton: SCNNode?
    init(baseGeometry g: SCNGeometry, bones: [SCNNode], boneInverseBindTransforms: [NSValue], boneWeights: SCNGeometrySource, boneIndices: SCNGeometrySource) {
        self.bones = bones; back = boneInverseBindTransforms.map(\.offset)
        let id = g.mesh.id
        for (slot, s) in [(Int32(4), boneWeights), (5, boneIndices)] { s.data.withUnsafeBytes { WebGL.source(id, slot, Int32(Int(bitPattern: $0.baseAddress!)), Int32(s.stride)) } }
    }
}

final class SCNNode {
    var name: String?, geometry: SCNGeometry?, light: SCNLight?, camera: SCNCamera?, skinner: SCNSkinner?
    var isHidden = false, castsShadow = true, opacity: CGFloat = 1, renderingOrder = 0
    var simdPosition = V3.zero, simdOrientation = simd_quatf(), simdScale = V3(1, 1, 1), simdPivot = matrix_identity_float4x4
    private(set) var childNodes: [SCNNode] = []
    private(set) weak var parent: SCNNode?
    private var values: [String: Any] = [:]
    init() {}
    init(geometry: SCNGeometry?) { self.geometry = geometry }

    var simdEulerAngles: V3 {
        get { .zero }
        set { simdOrientation = simd_quatf(angle: newValue.z, axis: V3(0, 0, 1)) * simd_quatf(angle: newValue.y, axis: V3(0, 1, 0)) * simd_quatf(angle: newValue.x, axis: V3(1, 0, 0)) }
    }
    var simdTransform: float4x4 {
        get {
            var m = float4x4(place: simdPosition, simdOrientation, simdScale)
            let p = simdPivot.columns.3
            if p.x != 0 || p.y != 0 || p.z != 0 { m.columns.3 = m * SIMD4(-p.x, -p.y, -p.z, 1) }
            return m
        }
        set { let c = newValue.columns; simdPosition = V3(c.3.x, c.3.y, c.3.z); simdOrientation = simd_quatf(); simdScale = V3(1, 1, 1) }     // only used to put things back where they started
    }
    var simdWorldTransform: float4x4 { parent.map { $0.simdWorldTransform * simdTransform } ?? simdTransform }
    /// `to: nil` means the world.
    func simdConvertPosition(_ p: V3, to n: SCNNode?) -> V3 { simdWorldTransform.point(p) }
    func simdConvertVector(_ v: V3, from n: SCNNode?) -> V3 {
        var q = simdOrientation, up = parent
        while let p = up { q = p.simdOrientation * q; up = p.parent }
        return q.inverse.act(v)
    }
    func addChildNode(_ n: SCNNode) { n.removeFromParentNode(); n.parent = self; childNodes.append(n) }
    func removeFromParentNode() { guard let p = parent else { return }; if let i = p.childNodes.lastIndex(where: { $0 === self }) { p.childNodes.remove(at: i) }; parent = nil }
    func childNode(withName s: String, recursively r: Bool) -> SCNNode? {
        for c in childNodes { if c.name == s { return c }; if r, let f = c.childNode(withName: s, recursively: true) { return f } }
        return nil
    }
    func enumerateHierarchy(_ f: (SCNNode, UnsafeMutablePointer<Bool>) -> Void) { var stop = false; walk(f, &stop) }
    private func walk(_ f: (SCNNode, UnsafeMutablePointer<Bool>) -> Void, _ stop: inout Bool) { f(self, &stop); for c in childNodes where !stop { c.walk(f, &stop) } }
    func clone() -> SCNNode {
        let n = SCNNode(geometry: geometry)
        n.name = name; n.isHidden = isHidden; n.castsShadow = castsShadow; n.opacity = opacity; n.renderingOrder = renderingOrder
        n.simdPosition = simdPosition; n.simdOrientation = simdOrientation; n.simdScale = simdScale; n.simdPivot = simdPivot
        for c in childNodes { n.addChildNode(c.clone()) }
        return n
    }
    func value(forKey k: String) -> Any? { values[k] }
    func setValue(_ v: Any?, forKey k: String) { values[k] = v }
    func runAction(_ a: SCNAction) { SCNAction.running.append((self, a, 0)) }
}

final class SCNScene {
    let rootNode = SCNNode(), background = SCNMaterialProperty(), lightingEnvironment = SCNMaterialProperty()
}
enum SCNTransaction { nonisolated(unsafe) static var animationDuration = 0.0; static func begin() {}; static func commit() {} }
struct SCNSceneRenderer {}

enum SCNAction {
    case sequence([SCNAction]), wait(duration: Double), fadeOut(duration: Double), scale(to: CGFloat, duration: Double), hide(once: Bool), removeFromParentNode(once: Bool)
    static func hide() -> SCNAction { .hide(once: true) }
    static func removeFromParentNode() -> SCNAction { .removeFromParentNode(once: true) }
    nonisolated(unsafe) static var running: [(node: SCNNode, action: SCNAction, t: Double)] = []
    private var length: Double { switch self { case .sequence(let a): return a.reduce(0) { $0 + $1.length }; case .wait(let d), .fadeOut(let d), .scale(_, let d): return d; default: return 0 } }
    private func apply(_ n: SCNNode, _ t: Double) {
        switch self {
        case .sequence(let a): var at = 0.0; for x in a { if t < at { return }; let l = x.length; x.apply(n, min(t - at, l)); at += l }
        case .wait: break
        case .fadeOut(let d): n.opacity = CGFloat(max(0, 1 - t / d))
        case .scale(let k, let d): let u = Float(t / d); n.simdScale = V3(repeating: lerpf(1, Float(k), u))
        case .hide: n.isHidden = true
        case .removeFromParentNode: n.removeFromParentNode()
        }
    }
    static func advance(_ dt: Double) {
        for i in running.indices { running[i].t += dt; running[i].action.apply(running[i].node, running[i].t) }
        running.removeAll { $0.t >= $0.action.length || $0.node.parent == nil }
    }
}
