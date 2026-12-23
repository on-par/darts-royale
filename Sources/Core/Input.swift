import Foundation
import simd

/// A snapshot of an extended gamepad. Kept free of GameController so the mapping can be unit tested.
struct PadState: Equatable {
    var left = V2.zero, right = V2.zero
    var a = false, b = false, x = false, y = false
    var lb = false, rb = false, l3 = false, r3 = false
    var lt: Float = 0, rt: Float = 0
    var up = false, down = false, leftPad = false, rightPad = false
    var menu = false, options = false
}

struct LookSettings: Codable, Equatable {
    var touch: Float = 1, stick: Float = 1, aimScale: Float = 0.62, gyro: Float = 1
    var invertY = false
    var assist = true
}

/// Turns gamepad state into a Command. Look is returned separately because the camera owns yaw and pitch.
///
/// RT fire · LT aim · A jump/mantle · B crouch/slide · X reload/use · Y swap · LB dodge roll · RB gadget
/// L3 sprint · R3 noodle · D-pad: up snack, down camera, left/right gadget choice · Menu pause · Options map
struct PadMapper {
    private(set) var sprint = false, crouch = false
    private var prev = PadState()
    private var ramp: Float = 0

    static func deadzone(_ v: V2, _ dz: Float = 0.14) -> V2 {
        let l = simd_length(v)
        guard l > dz else { return .zero }
        return v / l * min(1, (l - dz) / (0.96 - dz))
    }

    struct Output { var command = Command(); var look = V2.zero; var toggleCamera = false, pause = false, map = false }

    mutating func map(_ p: PadState, canUse: Bool, aiming: Bool, settings s: LookSettings, dt: Float) -> Output {
        var o = Output()
        o.command.move = Self.deadzone(p.left)
        if p.l3 && !prev.l3 { sprint.toggle() }
        if o.command.move.y < 0.35 { sprint = false }
        if p.b && !prev.b { crouch.toggle(); if crouch { /* a running press becomes a slide in the sim */ } }
        if p.a && !prev.a || sprint && !(p.b && !prev.b) { crouch = crouch && !p.a && !sprint }
        o.command.sprint = sprint
        o.command.crouch = crouch || p.b
        o.command.fire = p.rt > 0.35; o.command.aim = p.lt > 0.3
        o.command.jump = p.a; o.command.swap = p.y; o.command.roll = p.lb; o.command.gadget = p.rb; o.command.melee = p.r3
        o.command.snack = p.up; o.command.nextGadget = p.rightPad || p.leftPad
        // X uses whatever is in reach, otherwise reloads
        if canUse { o.command.interact = p.x } else { o.command.reload = p.x }
        o.toggleCamera = p.down && !prev.down; o.pause = p.menu && !prev.menu; o.map = p.options && !prev.options

        // Look: gentle near centre, quick at the rim, with a short ramp for half turns
        let r = Self.deadzone(p.right), l = simd_length(r)
        ramp = l > 0.94 ? min(1, ramp + dt * 3) : 0
        if l > 0 {
            let speed = (0.35 * l + 2.75 * l * l * l) * (1 + 0.55 * ramp) * s.stick * (aiming ? s.aimScale : 1)
            o.look = r / l * speed * dt
            o.look.y *= 0.72 * (s.invertY ? -1 : 1)
        }
        prev = p
        return o
    }
    mutating func reset() { sprint = false; crouch = false; prev = PadState() }
}

/// Turns thumb travel into look angle.
enum TouchLook {
    static let perPoint: Float = 0.0052
    /// Lining up a called shot: slow drags are fine work, quick ones still turn you round.
    static func care(_ points: V2) -> Float { lerpf(0.3, 1, smooth(2, 16, simd_length(points))) }
}

/// Helps you track; never calculates the lead for you (docs/01).
enum AimAssist {
    /// Returns a look-speed multiplier and a small rotational nudge that follows the target's apparent motion.
    static func evaluate(eye: V3, yaw: Float, pitch: Float, targets: [(pos: V3, vel: V3)], playerVel: V3, engaged: Bool, dt: Float) -> (friction: Float, nudge: V2) {
        var best: Float = 1, nudge = V2.zero
        let f = direction(yaw: yaw, pitch: pitch)
        for t in targets {
            let d = t.pos - eye, dist = simd_length(d)
            guard dist > 1.5, dist < 48 else { continue }
            let ang = acos(clampf(simd_dot(d / dist, f), -1, 1)), cone = 0.035 + 0.75 / dist
            guard ang < cone else { continue }
            let k = 1 - ang / cone, fr = 1 - 0.45 * k
            if fr < best {
                best = fr
                let rel = t.vel - playerVel, now = yawPitch(d), later = yawPitch(d + rel * dt)
                nudge = engaged ? V2(wrapAngle(later.yaw - now.yaw), later.pitch - now.pitch) * 0.45 * k : .zero
            }
        }
        return (best, nudge)
    }
}
