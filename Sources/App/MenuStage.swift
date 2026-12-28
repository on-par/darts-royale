import SceneKit
import simd

/// The town, the camera and your Contender behind the menus. The browser version uses it too.
final class MenuStage: NSObject, PipelineSource {
    var hasSea: Bool { world?.hasSea ?? false }
    var mist: SIMD4<Float> { world?.map.mist ?? .zero }
    var pond: SIMD4<Float> { world?.map.pond ?? .zero }
    private(set) var focus: Float = 0
    func mirror(from p: V3) -> SIMD2<Float> { world?.map.mirror(from: p) ?? .zero }
    var shutter: Float { 0 }
    var movers: [Mover] { (figure.map { [Mover($0.root, V3(0, 1.02, 0), V3(0.75, 0.98, 0.85))] } ?? []) + (world?.movers ?? []) }
    let scene = SCNScene(), cam = SCNNode(), stage = SCNNode()
    var figure: CharacterNode?, dummy = Contender(id: 0, name: "", team: 0, isPlayer: false)
    var key = "", locker = false, portrait = false, t: Float = 0, last: TimeInterval = 0, blend: Float = 0, near: Float = 0
    weak var world: WorldRenderer?
    func frame(_ r: SCNSceneRenderer, at time: TimeInterval) {
        if last == 0 { last = time }
        let dt = Float(min(0.1, time - last)); last = time; t += dt
        SCNTransaction.begin(); SCNTransaction.animationDuration = 0; defer { SCNTransaction.commit() }
        world?.update(dt, in: scene)
        let face = locker && portrait
        blend += ((locker ? 1 : 0) - blend) * min(1, dt * 5); near += ((face ? 1 : 0) - near) * min(1, dt * 5)
        // Standing on the pier approach with the wheel and the sea behind
        let at = V3(-1.75, 0.42, 113.5)
        let home = V3(0.3, 1.7, 109.3), close = V3(-0.55, 1.5, 111.0)
        cam.simdPosition = lerp3(lerp3(home, close, blend), V3(-1.33, 2.12, 112.28), near) + (1 - near) * V3(sin(t * 0.25) * 0.12, sin(t * 0.33) * 0.05, 0)
        let look = lerp3(lerp3(V3(0.1, 1.95, 113.5), V3(-0.75, 1.3, 113.5), blend), V3(-1.33, 2.0, 113.5), near), d = simd_normalize(look - cam.simdPosition), yp = yawPitch(d)
        focus = figure == nil ? 0 : simd_dot(V3(at.x + 0.3, at.y + 1.6, at.z) - cam.simdPosition, d)      // the eyes, measured straight ahead as depth is
        cam.simdOrientation = simd_quatf(angle: yp.yaw, axis: V3(0, 1, 0)) * simd_quatf(angle: yp.pitch, axis: V3(1, 0, 0))
        dummy.pos = at; dummy.prevPos = at; dummy.yaw = -0.35 + (locker ? sin(t * 0.5) * 0.9 + 0.2 : sin(t * 0.4) * 0.12); dummy.pitch = 0.05 + sin(t * 0.9) * 0.03
        if face { dummy.yaw = sin(t * 0.6) * 0.75 }
        dummy.sprinting = face      // carries the blaster low, out of the way of your face
        figure?.update(dummy, dt: dt, alpha: 1)
    }
    func refresh(_ p: ProfileData) {
        let o = p.outfit, k = "\(o)-\(p.paint.hashValueKey)\(p.loadout)"
        guard k != key else { return }
        key = k; figure?.root.removeFromParentNode()
        let c = CharacterNode(outfit: p.outfit, relation: .own); dummy.hands = [Blaster(p.loadout, tier: 1)]; dummy.vest = 100
        c.setBlaster(dummy.blaster, paint: p.paint); scene.rootNode.addChildNode(c.root); figure = c
    }
}
