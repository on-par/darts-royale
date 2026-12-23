import Foundation
import simd

// Rules for Call Your Shot. They are written out for people in docs/14-games-and-events.md.

enum AimLine: Int, Codable, CaseIterable {
    case short, long, off
    var name: String { ["To first touch", "Whole path", "Off"][rawValue] }
}

struct CallRules {
    var humans = 1, bots = 1
    var word = "FOAM"
    var line = AimLine.short
    var playerBots = false          // tests and attract mode: every seat is a bot
    static let blasters = ["gumball", "skimmer", "popper"]
    static let planTime: Float = 75, attemptTime: Float = 30
    static let maxRun = 3, maxTurns = 30
    static let glimpse: Float = 3         // seconds a matcher is shown the called path
}

final class CallShot {
    enum Phase { case pass, plan, attempt, flight, verdict, over }
    struct Seat { var name: String, bot: Bool; var letters = 0, made = 0, tries = 0 }
    struct Call {
        var route: ShotRoute, spec: Int, spot: V3
        var yaw: Float, pitch: Float, bend: Float       // how it was pointed when it was called: bots start from here
        var path: [V3]
    }

    let rules: CallRules, yard: CallYard
    fileprivate(set) var seats: [Seat] = []
    fileprivate(set) var phase = Phase.pass
    fileprivate(set) var caller = 0, up = 0
    fileprivate(set) var call: Call?
    fileprivate(set) var timer: Float = 0
    fileprivate(set) var secondTry = false              // your last letter always gets another go
    fileprivate(set) var preview: CallYard.Trace?       // what the shot you are pointing at would do
    fileprivate(set) var problem: String?               // why it cannot be called yet
    fileprivate(set) var flown = ShotRoute()
    fileprivate(set) var made = false, why = "", nearest: Float = 99
    fileprivate(set) var history: [(seat: Int, route: ShotRoute, made: Bool, matching: Bool)] = []
    fileprivate var used: Set<String> = [], queue: [Int] = [], someoneMissed = false, run = 0, turns = 0
    fileprivate var holder: Int?                        // which person has the device
    fileprivate var last = Command(), shot: Projectile?
    fileprivate var brain = CallBrain()
    var active: [Int] { seats.indices.filter { seats[$0].letters < rules.word.count } }
    /// 1 ... 0 while someone about to match is being shown the shot.
    var glimpse: Float { phase == .attempt && up != caller ? clampf((timer - CallRules.attemptTime + CallRules.glimpse) / 0.6, 0, 1) : 0 }
    /// The called route, or the one about to be.
    var route: ShotRoute? { call?.route ?? (preview.flatMap { $0.route.target >= 0 ? $0.route : nil }) }

    init(_ r: CallRules, _ y: CallYard) { rules = r; yard = y }
    fileprivate func key(_ r: ShotRoute, _ spec: Int) -> String { yard.sentence(r) + "|\(Arsenal.all[spec].family.rawValue)" }
}

/// How a bot thinks: it throws imaginary shots with the real physics, then makes a human mess of the one it picks.
struct CallBrain {
    struct Idea { var route: ShotRoute, spec: Int, yaw: Float, pitch: Float, bend: Float; var score: Float = 0 }
    var spot = V3.zero, ideas: [Idea] = [], pick: Idea?, clock: Float = 0, seen: Set<String> = [], widen: Float = 0
    var sigma: Float = 0.012        // radians of wobble
}

extension Match {
    func setupCall() {
        let r = config.call, yard = CallYard(terrain: world.terrain)
        world.dynamic = yard.colliders
        call = CallShot(r, yard)
        var names = Lines.names
        for i in 0..<max(2, r.humans + r.bots) {
            let bot = i >= r.humans || r.playerBots
            let n = !bot ? (i == 0 ? config.playerName : "Player \(i + 1)") : names.remove(at: rng.int(names.count))
            let c = Contender(id: i, name: n, team: i, isPlayer: !bot)
            c.infinite = true; c.outfit = i * 5 + 2
            c.hands = CallRules.blasters.map { Blaster(Arsenal.index($0)) }
            let s = config.difficulty.skill
            if bot { c.bot = BotBrain(skill: rng.f(s.0, s.1), seed: rng.next()) }
            contenders.append(c)
            call.seats.append(.init(name: n, bot: bot))
            sideline(c)
        }
        soak.radius = 1000; soak.nextRadius = 1000; soak.finished = true
        say("Lou", "Call a shot, make the shot, and everybody else has to copy it. First one to spell \(r.word) buys the ice cream.", force: true)
        startTurn(0, fresh: true)
    }
    /// Everyone who is not up watches from beside the pier.
    private func sideline(_ c: Contender) {
        c.pos = V3(11 + Float(c.id % 2) * 1.1, 0, 122.5 + Float(c.id) * 1.3); c.pos.y = groundY(c.pos, maxY: 2).y
        c.prevPos = c.pos; c.vel = .zero; c.aiming = false; c.last = Command(); c.life = .active
        c.yaw = yawPitch(flat(V3(25, 0, 122) - c.pos)).yaw; c.pitch = 0
    }

    // MARK: Turns

    private func stepUp(_ seat: Int) {
        let g = call!
        if g.up != seat || me != seat { sideline(contenders[g.up]) }
        g.up = seat; me = seat
        let c = contenders[seat]
        c.crouching = false; c.vel = .zero; c.onGround = true; c.reloading = 0; c.switching = 0; c.bend = 0; c.aiming = false
        for i in c.hands.indices { c.hands[i] = Blaster(c.hands[i].spec) }
        g.preview = nil; g.shot = nil; g.flown = ShotRoute(); g.nearest = 99; g.last = Command(); g.last.fire = true; g.last.interact = true
    }
    /// Passing the device only matters when somebody else was holding it.
    private func handOver(_ then: CallShot.Phase) {
        let g = call!
        let someone = !g.seats[g.up].bot, others = g.seats.filter { !$0.bot }.count > 1
        if someone && others && g.holder != g.up { g.phase = .pass } else { g.phase = then; startClock() }
        if someone { g.holder = g.up }
        emit(.stepUp(g.up))
    }
    private func startClock() { call.timer = call.phase == .plan ? CallRules.planTime : CallRules.attemptTime }

    private func startTurn(_ seat: Int, fresh: Bool) {
        let g = call!
        g.turns += 1
        if g.turns > CallRules.maxTurns { finish(); return }
        g.run = fresh ? 1 : g.run + 1
        g.caller = seat; g.call = nil; g.someoneMissed = false; g.secondTry = false; g.problem = nil
        stepUp(seat)
        let c = contenders[seat]
        c.pos = V3(25, 0, 118); c.pos.y = groundY(c.pos, maxY: 2).y; c.prevPos = c.pos
        face(c, from: c.pos)
        if g.seats[seat].bot { newIdeaSpot(c) }
        handOver(.plan)
    }
    /// Everyone starts an attempt looking at the middle of the yard, the caller included: remembering the aim is part of the shot.
    private func face(_ c: Contender, from p: V3) { let a = yawPitch(CallYard.centre - (p + V3(0, 1.6, 0))); c.yaw = a.yaw; c.pitch = a.pitch }
    private func startAttempt(_ seat: Int) {
        let g = call!, k = g.call!
        stepUp(seat)
        let c = contenders[seat]
        c.pos = k.spot; c.prevPos = k.spot
        c.active = c.hands.firstIndex { $0.spec == k.spec } ?? 0
        face(c, from: k.spot)
        g.brain.clock = 0; g.brain.widen = 0
        handOver(.attempt)
    }

    private func nextSeat(after s: Int) -> Int {
        let a = call.active
        return a.first { $0 > s } ?? a.first ?? 0
    }

    private func settle() {
        let g = call!, matching = g.up != g.caller
        if !matching {
            if g.made {
                let a = g.active
                g.queue = a.filter { $0 > g.caller } + a.filter { $0 < g.caller }
                startAttempt(g.queue.removeFirst())
            } else { startTurn(nextSeat(after: g.caller), fresh: true) }
            return
        }
        if !g.made {
            if g.seats[g.up].letters == g.rules.word.count - 1 && !g.secondTry {
                g.secondTry = true
                say("Lou", "Last letter, so \(g.seats[g.up].name) gets a second try. House rules.", force: true)
                startAttempt(g.up); return
            }
            g.seats[g.up].letters += 1; g.someoneMissed = true
        }
        g.secondTry = false
        if g.active.count <= 1 { finish(); return }
        if !g.queue.isEmpty { startAttempt(g.queue.removeFirst()) }
        else if g.someoneMissed && g.run < CallRules.maxRun { startTurn(g.caller, fresh: false) }
        else { startTurn(nextSeat(after: g.caller), fresh: true) }
    }
    private func finish() {
        let g = call!, best = g.seats.map(\.letters).min()!, w = g.seats.indices.filter { g.seats[$0].letters == best }
        g.phase = .over; ended = true; winner = w.count == 1 ? w[0] : nil
        if let i = winner { stepUp(i); g.phase = .over; let c = contenders[i]; c.pos = V3(25, 0, 118); c.pos.y = groundY(c.pos, maxY: 2).y; c.prevPos = c.pos; face(c, from: c.pos); emit(.stepUp(i)) }
        say("Lou", winner.map { "\(g.seats[$0].name) wins it! Everyone else, the ice cream van is by the pier." } ?? "Too close to call. Shared trophy, shared ice cream.", force: true)
        emit(.ended)
    }

    // MARK: Step

    func callCurve(_ c: Contender) -> Float { c.blaster.family == .disc ? c.bend * 0.95 : 0 }
    /// The shot that would leave the blaster right now.
    private func loaded(_ c: Contender, _ aimPoint: V3?) -> Projectile {
        let (m, d) = shotLine(c, aimPoint), b = c.blaster, f = b.family.ammo
        return Projectile(id: 0, owner: c.id, team: c.team, family: b.family, spec: b.spec, pos: m, prev: m, vel: d * b.speed, damage: 0,
                          bounces: f.bounces + b.info.bounceBonus, curve: callCurve(c), life: f.life, origin: m)
    }

    func stepCall(_ human: Command, _ dt: Float) {
        let g = call!, c = contenders[g.up], bot = g.seats[g.up].bot
        for o in contenders { o.prevPos = o.pos }
        var cmd = bot ? botCall(c, dt) : human
        let pressed = cmd.interact && !g.last.interact
        switch g.phase {
        case .over: break
        case .pass:
            if pressed { g.phase = g.call == nil ? .plan : .attempt; startClock(); g.last = cmd; g.last.fire = true; return }
        case .plan, .attempt:
            g.timer -= dt
            let planted = g.phase == .attempt || cmd.aim
            if planted {
                if c.blaster.family == .disc { c.bend = clampf(c.bend + cmd.move.x * dt * 1.1, -1, 1) }
                cmd.move = .zero
            }
            cmd.sprint = false; cmd.crouch = false; cmd.jump = false; cmd.roll = false; cmd.gadget = false; cmd.snack = false; cmd.melee = false; cmd.interact = false; cmd.nextGadget = false; cmd.reload = false
            if g.phase == .attempt { cmd.swap = false; cmd.select = nil }
            if g.last.fire { cmd.fire = cmd.fire && !(c.last.fire == false) }      // a trigger still held from before does not count
            let before = projectiles.count
            stepContender(c, cmd, dt); c.last = cmd
            c.pos.x = clampf(c.pos.x, CallYard.lo.x, CallYard.hi.x); c.pos.z = clampf(c.pos.z, CallYard.lo.z, CallYard.hi.z)
            g.preview = g.yard.trace(loaded(c, cmd.aimPoint), world, time: time)
            if g.phase == .plan {
                g.problem = trouble(g.preview!, c)
                if pressed && g.problem == nil { lock(c, cmd) }
                else if g.timer <= 0 { say("Lou", "Time! The call moves on.", force: true); g.run = CallRules.maxRun; verdict(false, "Out of time") }
            } else if projectiles.count > before {
                g.shot = projectiles.last; g.phase = .flight; g.seats[g.up].tries += 1
                g.flown = ShotRoute(bend: CallYard.isBend(projectiles.last!))
            } else if g.timer <= 0 { g.seats[g.up].tries += 1; verdict(false, "Out of time") }
        case .flight: break
        case .verdict:
            g.timer -= dt
            if g.timer <= 0 { settle() }
        }
        g.last = cmd; g.last.interact = human.interact && !bot
        flyCalled()
    }

    private func trouble(_ t: CallYard.Trace, _ c: Contender) -> String? {
        let g = call!
        guard t.route.target >= 0 else { return "Point the line at a target" }
        if flatDistance(g.yard.targets[t.route.target].at(time), c.pos) < CallYard.minDistance { return "Too close. Step back" }
        if g.used.contains(g.key(t.route, c.blaster.spec)) { return "Already used. Find another way" }
        return nil
    }
    private func lock(_ c: Contender, _ cmd: Command) {
        let g = call!, r = g.preview!.route, aim = yawPitch(shotLine(c, cmd.aimPoint).dir)
        g.call = .init(route: r, spec: c.blaster.spec, spot: c.pos, yaw: aim.yaw, pitch: aim.pitch, bend: c.bend, path: g.preview!.points)
        g.used.insert(g.key(r, c.blaster.spec))
        projectiles.removeAll()
        emit(.shotCalled(g.yard.sentence(r)))
        let bend = c.bend
        startAttempt(g.up)
        c.bend = bend * 0          // the bend has to be dialled in again too
    }
    private func verdict(_ ok: Bool, _ why: String) {
        let g = call!
        g.made = ok; g.why = why; g.phase = .verdict; g.timer = ok ? 2.0 : 2.6; g.preview = nil
        if ok { g.seats[g.up].made += 1 }
        if let k = g.call { g.history.append((g.up, k.route, ok, g.up != g.caller)) }
        emit(.verdict(made: ok))
    }

    /// Practice foam and the shot that counts fly by the same rules; only one of them is judged.
    private func flyCalled() {
        let g = call!
        for i in projectiles.indices {
            var p = projectiles[i]
            let judged = g.phase == .flight && p.id == g.shot?.id
            var steps = judged ? g.flown.steps : []
            let hit = g.yard.advance(&p, world, time: time, &steps)
            if judged {
                g.flown.steps = steps
                if let k = g.call { let t = g.yard.targets[k.route.target].at(time); g.nearest = min(g.nearest, segmentDistance(p.prev, p.pos, t, t).dist - g.yard.targets[k.route.target].radius) }
            }
            switch hit {
            case .bounce(let q): emit(.bounce(q, p.family))
            case .stop(let w): emit(.impact(w.point, w.normal, p.family, w.surface))
            case .target(let t, let q): emit(.struck(t, q)); if judged { g.flown.target = t }
            default: break
            }
            projectiles[i] = p
            if judged && p.spent { judge() }
        }
        projectiles.removeAll { $0.spent }
    }
    private func judge() {
        let g = call!, k = g.call!
        if g.flown.satisfies(k.route) { verdict(true, g.up == g.caller ? "Now they have to match it" : "Matched!"); return }
        let why: String
        if g.flown.target == k.route.target {
            let n = g.flown.matched(k.route)
            why = n < k.route.steps.count ? "Hit it, but not \(g.yard.words(k.route.steps[n]))" : "Hit it, but without the bend"
        } else if g.flown.target >= 0 { why = "Wrong target" }
        else { why = g.nearest < 1.5 ? "Missed by \(max(1, Int(g.nearest * 100))) cm" : "Missed" }
        verdict(false, why)
    }

    // MARK: Bots

    private func newIdeaSpot(_ c: Contender) {
        let g = call!
        g.brain = CallBrain()
        g.brain.spot = V3(rng.f(CallYard.lo.x + 2, CallYard.hi.x - 1), 0, rng.f(116, 121)); g.brain.spot.y = groundY(g.brain.spot, maxY: 2).y
    }
    func imagined(_ at: V3, _ spec: Int, _ yaw: Float, _ pitch: Float, _ bend: Float) -> Projectile {
        let b = Blaster(spec), f = b.family.ammo, d = direction(yaw: yaw, pitch: pitch)
        let m = at + V3(0, 1.8 - 0.16 - 0.22, 0) + rightOf(yaw: yaw) * 0.2 + d * 0.55
        return Projectile(id: 0, owner: 0, team: 0, family: b.family, spec: spec, pos: m, prev: m, vel: d * b.speed, damage: 0, bounces: f.bounces + b.info.bounceBonus,
                          curve: b.family == .disc ? bend * 0.95 : 0, life: f.life, origin: m)
    }
    private func gauss() -> Float { sqrt(-2 * log(max(1e-6, rng.f()))) * cos(2 * .pi * rng.f()) }

    private func botCall(_ c: Contender, _ dt: Float) -> Command {
        let g = call!, skill = c.bot?.skill ?? 0.5
        var cmd = Command(); cmd.yaw = c.yaw; cmd.pitch = c.pitch
        g.brain.clock += dt
        g.brain.sigma = lerpf(0.024, 0.006, skill) * (g.up == g.caller ? 1 : 1.6)     // copying is harder than inventing
        func turn(_ y: Float, _ p: Float, _ k: Float) { cmd.yaw = c.yaw + wrapAngle(y - c.yaw) * k; cmd.pitch = c.pitch + (p - c.pitch) * k }
        switch g.phase {
        case .plan:
            // Walk to the spot, dreaming up shots from there on the way
            let to = flat(g.brain.spot - c.pos), far = simd_length(to)
            if far > 0.35 {
                let h = yawPitch(to).yaw
                turn(h, -0.05, 0.12); let d = to / far
                cmd.move = V2(simd_dot(d, rightOf(yaw: cmd.yaw)), simd_dot(d, flat(direction(yaw: cmd.yaw, pitch: 0)))) * min(1, far)
            }
            if g.brain.pick == nil {
                for _ in 0..<8 {
                    let spec = Arsenal.index(rng.pick(CallRules.blasters)), disc = Arsenal.all[spec].family == .disc
                    let yaw = wrapAngle(.pi + rng.f(-1.35, 1.35)), pitch = rng.f(-0.32, 0.28), bend = disc && rng.chance(0.7) ? rng.f(-1, 1) : 0
                    let t = g.yard.trace(imagined(g.brain.spot, spec, yaw, pitch, bend), world, time: time, points: false)
                    guard t.route.target >= 0, g.yard.targets[t.route.target].drift == 0, flatDistance(g.yard.targets[t.route.target].pos, g.brain.spot) > CallYard.minDistance + 0.3 else { continue }
                    let k = g.key(t.route, spec)
                    if !g.used.contains(k), g.brain.seen.insert(k).inserted { g.brain.ideas.append(.init(route: t.route, spec: spec, yaw: yaw, pitch: pitch, bend: bend)) }
                }
                if g.brain.clock > 3.2 {
                    for i in g.brain.ideas.indices.prefix(16) {
                        let k = g.brain.ideas[i]
                        var ok = 0
                        for _ in 0..<16 { if g.yard.trace(imagined(g.brain.spot, k.spec, k.yaw + gauss() * g.brain.sigma, k.pitch + gauss() * g.brain.sigma, k.bend), world, time: time, points: false).route.satisfies(k.route) { ok += 1 } }
                        g.brain.ideas[i].score = Float(k.route.steps.count) * 0.35 + (k.route.bend ? 0.3 : 0) - 2.5 * abs(Float(ok) / 16 - 0.75) - (k.route.steps.count > 2 ? 0.8 : 0) - (k.route.steps.contains(.bank(CallYard.sand)) ? 0.4 : 0)
                    }
                    if let b = g.brain.ideas.prefix(16).max(by: { $0.score < $1.score }) { g.brain.pick = b; g.brain.clock = 0 }
                    else { newIdeaSpot(c) }
                }
            } else if let k = g.brain.pick, far <= 0.35 {
                c.pos.x = g.brain.spot.x; c.pos.z = g.brain.spot.z
                if c.blaster.spec != k.spec { cmd.select = c.hands.firstIndex { $0.spec == k.spec } }
                c.bend = k.bend; cmd.aim = true
                turn(k.yaw, k.pitch, 0.09)
                if g.brain.clock > 2.4 { cmd.yaw = k.yaw; cmd.pitch = k.pitch }
                if g.brain.clock > 2.9 { cmd.interact = true; if g.problem != nil { newIdeaSpot(c) } }
            } else { g.brain.clock = 0 }
        case .attempt:
            guard let k = g.call else { break }
            cmd.aim = true; c.bend = k.bend
            turn(k.yaw + 0.03 * sin(time * 2.1), k.pitch + 0.02 * sin(time * 2.7), 0.07)
            if g.brain.clock > 2.2 {
                // Find the line again from where it was called, then let the hands wobble
                for _ in 0..<10 {
                    let w = g.brain.widen, y = k.yaw + gauss() * w, p = k.pitch + gauss() * w
                    g.brain.widen = min(0.07, w + 0.0004)
                    if g.yard.trace(imagined(c.pos, k.spec, y, p, k.bend), world, time: time, points: false).route.satisfies(k.route) || g.brain.clock > 6 {
                        cmd.yaw = y + gauss() * g.brain.sigma; cmd.pitch = p + gauss() * g.brain.sigma; cmd.fire = true
                        break
                    }
                }
            }
        default: break
        }
        return cmd
    }
}
