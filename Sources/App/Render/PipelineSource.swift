import SceneKit
import simd

/// Something that moves on its own, so its pixels need their own motion. `half` is its size either side of `centre`, in the node's space.
struct Mover { let node: SCNNode, centre: V3, half: V3; init(_ n: SCNNode, _ c: V3, _ h: V3) { node = n; centre = c; half = h } }

protocol PipelineSource: AnyObject {
    func frame(_ r: SCNSceneRenderer, at t: TimeInterval)
    var movers: [Mover] { get }
    var hasSea: Bool { get }
    /// 0 switches motion blur off; 1 is a normal camera shutter.
    var shutter: Float { get }
    /// Where mist pools, as `WorldMap.mist` gives it. Zero when there is none.
    var mist: SIMD4<Float> { get }
    /// How far ahead the camera is focused, in metres: on your Contender's eyes in the menus. Zero leaves everything sharp, as a match needs.
    var focus: Float { get }
    /// The pond that can be a mirror, as `WorldMap.pond` gives it. Zero when there is none.
    var pond: SIMD4<Float> { get }
    /// Which water is the mirror for a camera at `p`, as `WorldMap.mirror(from:)` gives it.
    func mirror(from p: V3) -> SIMD2<Float>
}
