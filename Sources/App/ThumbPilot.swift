#if targetEnvironment(simulator)
import Foundation
import simd

/// Plays Call Your Shot through the touch layer with a clumsy thumb: late, jittery and in whole points of screen travel.
/// It drives captures and gives a first number for "is lining a bank shot up fiddly?". It is not a person.
final class ThumbPilot {
    private struct Idea { var route: ShotRoute, spec: Int, yaw: Float, pitch: Float, bend: Float, seen = 1 }
    private var ideas: [String: Idea] = [:], goal: Idea?, clock: Float = 0, settled: Float = 0, phase: CallShot.Phase?, seat = -1
    private var rng = RNG(12), history: [V2] = [], pressed = false, spot = V3.zero, planned = 0, carry = V2.zero
    let tremor: Float
    init() { tremor = Float(DebugLaunch.value("pilot") ?? "") ?? 0.5 }
    private var log: [String] = []

    func drive(_ m: Match, _ s: GameSession, aim: V3, dt: Float) {
        guard let g = m.call, m.player.bot == nil else { phase = nil; return }
        let me = m.player, t = s.touch
        if g.phase != phase || g.up != seat { phase = g.phase; seat = g.up; clock = 0; settled = 0; pressed = false; history = []; t.clear(); if g.phase == .plan { ideas = [:]; goal = nil } }
        clock += dt
        switch g.phase {
        case .pass: if clock > 2, !pressed { pressed = true; s.pressUse = true }
        case .plan:
            // Stroll a little, then look for a shot worth calling
            if clock < 0.9 { t.setMove(V2(planned % 2 == 0 ? 0.75 : -0.75, 0.15), sprint: false); return }
            t.setMove(.zero, sprint: false)
            if clock < 1.7 { return }
            if clock < 3.2 {
                spot = me.pos
                for _ in 0..<110 {
                    let spec = Arsenal.index(rng.pick(CallRules.blasters)), disc = Arsenal.all[spec].family == .disc, bend: Float = disc ? rng.f(-0.9, 0.9) : 0, y = wrapAngle(.pi + rng.f(-1.1, 1.1)), p = rng.f(-0.25, 0.22)
                    let r = g.yard.trace(m.imagined(spot, spec, y, p, bend), m.world, time: m.time, points: false).route
                    guard r.target >= 0, g.yard.targets[r.target].drift == 0, !r.steps.contains(.bank(CallYard.sand)) else { continue }
                    let k = g.yard.sentence(r) + "\(spec)"; if ideas[k] == nil { ideas[k] = Idea(route: r, spec: spec, yaw: y, pitch: p, bend: bend) } else {
                        // Drift towards the middle of the window
                        var i = ideas[k]!; i.seen += 1; let w = 1 / Float(i.seen), a = i.yaw + wrapAngle(y - i.yaw) * w, b = i.pitch + (p - i.pitch) * w, c = i.bend + (bend - i.bend) * w
                        if g.yard.trace(m.imagined(spot, spec, a, b, c), m.world, time: m.time, points: false).route == i.route { i.yaw = a; i.pitch = b; i.bend = c }
                        ideas[k] = i
                    }
                }
                return
            }
            if goal == nil {
                let good = ideas.values.filter { $0.seen > 2 }.sorted { ($0.route.steps.count, $0.seen, $0.spec, $0.yaw) > ($1.route.steps.count, $1.seen, $1.spec, $1.yaw) }
                goal = good.dropFirst(0).first ?? ideas.values.max { $0.seen < $1.seen }; planned += 1
                if let q = goal { ideas = ideas.filter { $0.value.route != q.route } }
            }
            guard let k = goal else { clock = 0; return }
            if me.blaster.spec != k.spec { s.slotRequest = me.hands.firstIndex { $0.spec == k.spec }; return }
            if point(m, s, aim, k.yaw, k.pitch, k.bend, dt), g.problem == nil, g.preview?.route == k.route, !pressed { settled += dt; if settled > 0.7 { pressed = true; s.pressUse = true } }
            else if clock > 11 { goal = nil; clock = 3.2 }
        case .attempt:
            guard let k = g.call, clock > 0.6 else { return }
            if point(m, s, aim, k.yaw, k.pitch, k.bend, dt) { settled += dt; if settled > 0.25, !pressed { pressed = true; t.press(.fire); t.release(.fire) } }
        case .verdict: if !pressed { pressed = true; let e = "PILOT \(g.up == g.caller ? "call" : "match") \(g.made ? "MADE" : "missed") after \(String(format: "%.1f", aimed))s | \(g.call.map { g.yard.sentence($0.route) } ?? "-") | \(g.why)"; print(e); log.append(e); save() }
        default: break
        }
    }
    private var aimed: Float = 0
    /// Steer towards an aim. True once it looks right to the thumb, which is not the same as being right.
    private func point(_ m: Match, _ s: GameSession, _ aim: V3, _ yaw: Float, _ pitch: Float, _ bend: Float, _ dt: Float) -> Bool {
        let me = m.player, d = yawPitch(m.shotLine(me, aim).dir)
        if me.blaster.family == .disc && m.call.phase == .attempt || me.blaster.family == .disc && me.aiming { let e = bend - me.bend; s.touch.setMove(V2(abs(e) > 0.03 ? clampf(e * 4, -1, 1) : 0, 0), sprint: false) }
        if m.call.phase == .plan && me.blaster.family == .disc && !me.aiming && !pressedAim { pressedAim = true; s.touch.press(.aim); s.touch.release(.aim) }
        if me.aiming { pressedAim = false }
        history.append(V2(wrapAngle(yaw - d.yaw), pitch - d.pitch)); if history.count < 10 { return false }
        let e = history.removeFirst(), now = history.last!                              // eyes to thumb takes about 150 ms
        let move = e * 57.3 * (simd_length(e) > 0.12 ? 0.24 : 0.5)                      // points this frame
        carry += V2(-move.x, move.y) + V2(rng.f(-1, 1), rng.f(-1, 1)) * tremor * (simd_length(e) > 0.004 ? 1 : 0)
        let whole = V2(carry.x.rounded(), carry.y.rounded()); carry -= whole            // touch arrives in whole points here
        if simd_length(now) > 0.006 || settled == 0 { s.touch.addLook(whole) }
        aimed = clock
        return simd_length(now) < 0.009 && abs(bend - me.bend) < 0.06
    }
    private var pressedAim = false
    private func save() { let u = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("pilot.txt"); try? log.joined(separator: "\n").write(to: u, atomically: true, encoding: .utf8) }
}
#endif
