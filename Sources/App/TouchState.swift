import Foundation
import simd

/// Shared between the UIKit touch layer (main thread) and the simulation (render thread).
final class TouchState {
    private let lock = NSLock()
    private var move = V2.zero, sprint = false, look = V2.zero
    private var held: Set<TouchButton> = [], tapped: Set<TouchButton> = []
    /// Main thread: which controls make sense right now.
    var onPhase: ((_ life: Life, _ canThrow: Bool) -> Void)?
    /// Main thread: modes that only need a few buttons name them; nil means the usual rules.
    var onButtons: ((Set<TouchButton>?) -> Void)?
    func setMove(_ v: V2, sprint s: Bool) { lock.lock(); move = v; sprint = s; lock.unlock() }
    func addLook(_ v: V2) { lock.lock(); look += v; lock.unlock() }
    func press(_ b: TouchButton) { lock.lock(); held.insert(b); tapped.insert(b); lock.unlock() }
    func release(_ b: TouchButton) { lock.lock(); held.remove(b); lock.unlock() }
    func clear() { lock.lock(); held = []; tapped = []; move = .zero; look = .zero; sprint = false; lock.unlock() }
    /// Taps shorter than a frame still count: they are latched until read.
    func read() -> (move: V2, sprint: Bool, look: V2, down: Set<TouchButton>) {
        lock.lock(); defer { lock.unlock() }
        let r = (move, sprint, look, held.union(tapped)); look = .zero; tapped = []
        return r
    }
}

enum TouchButton: Int, CaseIterable {
    case fire, fireLeft, aim, jump, crouch, roll, reload, swap, gadget, snack, melee, camera, pause, use
    var symbol: String {
        switch self {
        case .fire, .fireLeft: return "target"; case .aim: return "scope"; case .jump: return "arrow.up"; case .crouch: return "arrow.down.to.line"; case .roll: return "arrow.triangle.2.circlepath"
        case .reload: return "arrow.clockwise"; case .swap: return "arrow.left.arrow.right"; case .gadget: return "burst.fill"; case .snack: return "takeoutbag.and.cup.and.straw.fill"
        case .melee: return "figure.fencing"; case .camera: return "camera.fill"; case .pause: return "pause.fill"; case .use: return "hand.tap.fill"
        }
    }
    var label: String { switch self { case .fire, .fireLeft: return "Fire"; case .aim: return "Aim"; case .jump: return "Jump"; case .crouch: return "Crouch or slide"; case .roll: return "Dodge roll"; case .reload: return "Reload"; case .swap: return "Swap blaster"; case .gadget: return "Use gadget"; case .snack: return "Eat snack"; case .melee: return "Pool noodle"; case .camera: return "Switch camera"; case .pause: return "Pause"; case .use: return "Use" } }
}
