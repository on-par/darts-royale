import Foundation
import simd

/// Believable, beatable opponents. They see, hear, lead their shots, miss, dodge and raid the snack bar.
final class BotBrain {
    let skill: Float
    private var rng: RNG
    private var path: [V3] = [], pathIndex = 0, goal: V3?, goalKind = GoalKind.roam
    private var target: Int?, seenSince: Float = 0, lastSeen: Float = -99, lastPos = V3.zero
    private var nextLook: Float = 0, nextPlan: Float = 0, nextError: Float = 0, nextStrafe: Float = 0, nextDodge: Float = 0
    private var err = V2.zero, errGoal = V2.zero, strafe: Float = 1
    private var stance = Stance.strafe
    /// What the feet are doing in a fight. Each lasts a second or two, so an opponent can be read and led.
    private enum Stance { case plant, strafe, press, give }
    private var yaw: Float = 0, pitch: Float = 0, started = false
    private var stuckPos = V3.zero, stuckTime: Float = 0, wantJump = false
    private var holdFire: Float = 0, burst: Float = 0
    private var landing: V3?
    private var tapUp = false
    private enum GoalKind { case roam, loot, soak, hunt, revive, follow }

    init(skill: Float, seed: UInt64) { self.skill = skill; rng = RNG(seed) }
    func reset() { path = []; goal = nil; target = nil; started = false; nextPlan = 0 }

    func think(_ c: Contender, _ m: Match) -> Command {
        if !started { started = true; yaw = c.yaw; pitch = 0; stuckPos = c.pos; nextLook = m.time + rng.f(0, 0.3) }
        var cmd = Command()
        switch c.life {
        case .aboard: launch(c, m, &cmd)
        case .gliding: glide(c, m, &cmd)
        case .active: fightOrWander(c, m, &cmd)
        default: break
        }
        cmd.yaw = yaw; cmd.pitch = pitch
        return cmd
    }

    // MARK: Arrival

    /// The Match fires the cannons when a crew's number comes up; all a bot does is choose where to go from there.
    private func launch(_ c: Contender, _ m: Match, _ cmd: inout Command) {
        guard m.lottery.released[c.team] != nil || m.barge.t >= Lottery.lastCall else { return }
        let lead = m.mode == .royaleSquads ? m.contenders.first { $0.team == c.team }! : c
        if landing == nil {
            // Squadmates pick the leader's landing spot
            if lead.id != c.id, let l = lead.bot?.landing { landing = l + V3(rng.f(-9, 9), 0, rng.f(-9, 9)) }
            else if lead.isPlayer { landing = nil }
            else {
                let near = m.map.places.filter { flatDistance($0.pos, m.bargePos) < 150 }
                let p = near.isEmpty ? m.map.places.min { flatDistance($0.pos, m.bargePos) < flatDistance($1.pos, m.bargePos) }! : rng.pick(near)
                landing = p.pos + V3(rng.f(-1, 1), 0, rng.f(-1, 1)) * p.radius * 0.7
            }
        }
        if let l = landing { yaw = yawPitch(flat(l - m.bargePos)).yaw } else { yaw = lead.yaw }
    }
    private func glide(_ c: Contender, _ m: Match, _ cmd: inout Command) {
        if m.mode == .royaleSquads, let lead = m.contenders.first(where: { $0.team == c.team }), lead.isPlayer, lead.life == .gliding || lead.life == .active {
            // Head for where they will touch down, not for the air underneath them
            let up = max(0, lead.pos.y - m.map.ground(lead.pos.x, lead.pos.z)), drift = lead.life == .gliding ? flat(lead.vel) * (up / max(6, -lead.vel.y)) : .zero
            landing = lead.pos + V3(clampf(drift.x, -110, 110), 0, clampf(drift.z, -110, 110)) + V3(Float(c.id % 4) * 4 - 8, 0, 5)
        }
        let to = flat((landing ?? .zero) - c.pos), d = simd_length(to)
        let want = yawPitch(safeNormalize(to)).yaw
        yaw += clampf(wrapAngle(want - yaw), -0.05, 0.05)
        let height = c.pos.y - m.map.ground(c.pos.x, c.pos.z)
        pitch = d < height * 0.9 ? -0.75 : -0.1
        cmd.move = V2(0, d > 6 ? 1 : -0.8)
    }

    // MARK: Awareness

    private func look(_ c: Contender, _ m: Match) {
        nextLook = m.time + 0.18 + rng.f(0, 0.12)
        var seen: [(Float, Contender)] = []
        let f = flat(direction(yaw: yaw, pitch: 0))
        for e in m.contenders where e.team != c.team && (e.life == .active || e.life == .downed) {
            let d = e.pos - c.pos, dist = simd_length(d)
            let sight: Float = 38 + 22 * skill
            if dist > sight { continue }
            let known = e.id == target || (c.lastHitBy == e.id && m.time - c.lastHitTime < 2)
            if !known && dist > 7 && simd_dot(simd_normalize(d), f) < 0.25 { continue }
            seen.append((dist + (e.id == target ? -8 : 0) + (e.life == .downed ? 25 : 0) + (e.crouching ? 8 : 0), e))
        }
        seen.sort { $0.0 < $1.0 }
        for (_, e) in seen.prefix(3) where m.world.clear(c.eye, e.chest) {
            if target != e.id { target = e.id; seenSince = m.time }
            else if m.time - lastSeen > 1.5 { seenSince = m.time }
            lastSeen = m.time; lastPos = e.pos
            return
        }
        if m.time - lastSeen > 3.5 { target = nil }
        // Something noisy nearby?
        if target == nil && rng.chance(0.12 + 0.2 * skill), let n = m.noises.first(where: { $0.team != c.team && simd_length($0.pos - c.pos) < $0.radius }) {
            if goalKind == .roam || goalKind == .loot && c.hands.count > 1 { go(n.pos + V3(rng.f(-5, 5), 0, rng.f(-5, 5)), .hunt, c, m) }
        }
    }

    // MARK: Decisions

    private func fightOrWander(_ c: Contender, _ m: Match, _ cmd: inout Command) {
        if m.time >= nextLook { look(c, m) }
        let e = target.map { m.contenders[$0] }
        let visible = e != nil && m.time - lastSeen < 0.5 && (e!.life == .active || e!.life == .downed)
        let dt = Match.dt

        if visible, let e {
            fight(c, e, m, &cmd)
        } else {
            holdFire = 0
            plan(c, m)
            follow(c, m, &cmd, sprint: true)
            // Look where we are going, or back towards whoever hit us
            var face = yaw
            if m.time - c.lastHitTime < 1.2 { face = yawPitch(flat(c.lastHitFrom - c.pos)).yaw }
            else if let p = currentPoint { face = yawPitch(flat(p - c.pos)).yaw }
            yaw += clampf(wrapAngle(face - yaw), -7 * dt, 7 * dt)
            pitch += (0 - pitch) * 0.1
            let calm = m.time - c.lastHitTime > 3
            if calm && c.eating == nil && c.vest < 70 && c.snacks.contains(where: { $0 > 0 }) { cmd.snack = m.tick % 20 == 0 }
            if calm && Float(c.blaster.mag) < Float(c.blaster.magSize) * 0.6 && c.ammo(for: c.blaster.family) > 0 { cmd.reload = m.tick % 20 == 0 }
            chooseHands(c, m, &cmd)
        }
        dodge(c, m, &cmd)
        // Open whatever we are standing next to
        if m.tick % 15 == c.id % 15, let it = m.interaction(for: c) {
            switch it.kind {
            case .chest: cmd.interact = true
            case .vending: cmd.interact = c.tickets > 0
            case .blaster(let i):
                if case .blaster(let b) = m.pickups[i].kind, c.hands.count == 3 {
                    let slot = c.active == 0 ? 1 : c.active
                    if b.score > c.hands[slot].score * 1.12 { cmd.interact = true }
                }
            default: break
            }
        }
        if goalKind == .revive, let id = m.interaction(for: c), case .revive = id.kind { cmd.interact = true; cmd.move = .zero }
        // Unstick
        if m.time - stuckTime > 0.9 {
            if simd_length(cmd.move) > 0.4 && flatDistance(c.pos, stuckPos) < 0.45 { wantJump = true; path = []; nextPlan = 0; strafe = -strafe }
            stuckTime = m.time; stuckPos = c.pos
        }
        if wantJump { cmd.jump = true; wantJump = false }
    }

    private func chooseHands(_ c: Contender, _ m: Match, _ cmd: inout Command) {
        guard m.tick % 45 == c.id % 45 else { return }
        var best = c.active, bs: Float = -1
        for (i, b) in c.hands.enumerated() where b.mag > 0 || c.ammo(for: b.family) > 0 { if b.score > bs { bs = b.score; best = i } }
        if best != c.active { cmd.select = best }
    }

    private var currentPoint: V3? { pathIndex < path.count ? path[pathIndex] : nil }

    private func go(_ p: V3, _ k: GoalKind, _ c: Contender, _ m: Match) {
        goal = p; goalKind = k
        path = m.map.nav.path(from: c.pos, to: p); pathIndex = 0
        nextPlan = m.time + rng.f(2.5, 4.5)
    }

    private func plan(_ c: Contender, _ m: Match) {
        // The Soak outranks everything
        if m.mode != .range {
            let s = m.soak, next = s.shrinking || s.timer < 22
            let ctr = next ? s.nextCenter : s.center, rad = next ? s.nextRadius : s.radius
            let off = simd_length(V2(c.pos.x, c.pos.z) - ctr)
            if off > rad * 0.92 && (goalKind != .soak || pathIndex >= path.count || m.time > nextPlan) {
                let a = rng.f(0, 2 * .pi), r = rad * rng.f(0, 0.65)
                go(V3(ctr.x + cos(a) * r, 0, ctr.y + sin(a) * r), .soak, c, m)
                return
            }
        }
        if m.mode == .royaleSquads, goalKind != .revive || pathIndex >= path.count,
           let d = m.contenders.first(where: { $0.team == c.team && $0.life == .downed && flatDistance($0.pos, c.pos) < 45 }) {
            go(d.pos, .revive, c, m); return
        }
        guard m.time > nextPlan || pathIndex >= path.count else { return }
        guard m.time > nextPlan - 2.2 else { return }
        if m.time - lastSeen < 6 && target != nil && c.total > 60 { go(lastPos, .hunt, c, m); return }
        // Keep near the squad's leader
        if m.mode == .royaleSquads, let lead = m.contenders.first(where: { $0.team == c.team && $0.isUp }), lead.id != c.id, flatDistance(lead.pos, c.pos) > 20 {
            go(lead.pos + V3(rng.f(-6, 6), 0, rng.f(-6, 6)), .follow, c, m); return
        }
        if let l = loot(c, m) { go(l, .loot, c, m); return }
        // Wander: towards the fight in Brawl, around the circle otherwise
        if m.mode == .brawl, let e = m.contenders.filter({ $0.team != c.team && $0.life == .active }).randomElement(using: &rng) { go(e.pos, .hunt, c, m); return }
        if m.mode == .range { go(V3(rng.f(-45, 45), 0, rng.f(24, 54)), .roam, c, m); return }
        let a = rng.f(0, 2 * .pi), r = m.soak.radius * rng.f(0.1, 0.8)
        let p = V3(m.soak.center.x + cos(a) * r, 0, m.soak.center.y + sin(a) * r)
        let near = c.pos + safeNormalize(flat(p - c.pos)) * min(55, flatDistance(p, c.pos))
        go(near, .roam, c, m)
    }

    private func loot(_ c: Contender, _ m: Match) -> V3? {
        if m.mode == .range { return nil }
        var best: V3?, bs: Float = 46
        let armed = c.hands.count
        for p in m.pickups {
            var d = flatDistance(p.pos, c.pos)
            if d > 46 || abs(p.pos.y - m.map.ground(p.pos.x, p.pos.z)) > 0.7 || !m.soak.contains(p.pos, margin: 4) { continue }
            switch p.kind {
            case .blaster(let b): d *= armed < 3 ? 0.4 : (b.score > c.blaster.score * 1.15 ? 0.7 : 9)
            case .ammo(let f, let n): d *= c.hands.contains { $0.family == f } && c.reserve[f.rawValue] < f.ammo.reserveCap / 2 ? (n > 3 ? 0.8 : 1.6) : 9
            case .padding: d *= c.padding < 70 ? 0.6 : 9
            case .snack(let s): d *= c.snacks[s.rawValue] < s.cap ? 1 : 9
            case .gadget(let g, _): d *= c.gadgets[g.rawValue] < g.stack ? 1.1 : 9
            case .mod(let k): d *= c.hands.contains { $0.freeSlots > 0 && !$0.mods.contains(k) } ? 0.9 : 9
            case .ticket: break
            }
            if d < bs { bs = d; best = p.pos }
        }
        for h in m.chests where !h.opened && m.soak.contains(h.pos, margin: 4) && abs(h.pos.y - m.map.ground(h.pos.x, h.pos.z)) < 0.7 {
            let d = flatDistance(h.pos, c.pos) * (h.kind == .toy ? 0.55 : 0.4)
            if d < bs { bs = d; best = h.pos + safeNormalize(flat(c.pos - h.pos)) * 1 }
        }
        return best
    }

    private func follow(_ c: Contender, _ m: Match, _ cmd: inout Command, sprint: Bool) {
        while pathIndex < path.count && flatDistance(path[pathIndex], c.pos) < 0.7 { pathIndex += 1 }
        // String-pull: skip ahead to the furthest directly walkable node
        if m.tick % 8 == c.id % 8 {
            var k = min(path.count - 1, pathIndex + 14)
            while k > pathIndex { if m.map.nav.walkable(c.pos, path[k]) { pathIndex = k; break }; k -= 4 }
        }
        guard let p = currentPoint else { return }
        steer(c, flat(p - c.pos), &cmd)
        cmd.sprint = sprint && path.count - pathIndex > 5
    }
    private func steer(_ c: Contender, _ dir: V3, _ cmd: inout Command) {
        let d = safeNormalize(dir)
        cmd.move = V2(simd_dot(d, rightOf(yaw: yaw)), simd_dot(d, flat(direction(yaw: yaw, pitch: 0))))
    }

    // MARK: Fighting

    private func fight(_ c: Contender, _ e: Contender, _ m: Match, _ cmd: inout Command) {
        let dt = Match.dt
        let b = c.blaster, s = b.info, dist = simd_length(e.chest - c.eye)
        // Lead and hold-over, then deliberately get it a bit wrong
        let v = b.speed, t = dist / v * (1 + s.family.ammo.drag * dist * 0.6)
        let lead = e.vel * t * lerpf(0.45, 1.0, skill)
        let drop = 0.5 * s.family.ammo.gravity * t * t
        let zone: V3 = skill > 0.75 && s.mech != .flywheel ? V3(0, e.height * 0.24, 0) : .zero
        let aim = e.chest + zone + V3(lead.x, max(-1, lead.y * 0.3) + drop, lead.z) - (c.muzzle)
        if m.time > nextError {
            nextError = m.time + rng.f(0.35, 0.9)
            let warm = clampf((m.time - seenSince) / 3.5, 0, 1)     // settles in over a few seconds
            let size = lerpf(0.105, 0.022, skill) * lerpf(1.7, 0.8, warm) * (1 + simd_length(flat(e.vel)) * 0.09) * (c.aiming ? 0.75 : 1)
            errGoal = V2(rng.f(-1, 1), rng.f(-0.7, 0.7)) * size
        }
        err += (errGoal - err) * 0.08
        let yp = yawPitch(aim), turn = lerpf(3.2, 9, skill) * dt
        let dy = wrapAngle(yp.yaw + err.x - yaw), dp = yp.pitch + err.y - pitch
        yaw += clampf(dy, -turn, turn); pitch = clampf(pitch + clampf(dp, -turn, turn), -1.3, 1.3)

        // Footwork
        let ideal: Float = s.shape == .long ? 34 : s.pellets > 1 || s.family == .jumbo && s.mech == .springer ? 8 : s.family == .ball ? 12 : 18
        if m.time > nextStrafe {
            nextStrafe = m.time + rng.f(1.1, 2.6)
            let r = rng.f(), still = lerpf(0.5, 0.12, skill)
            stance = r < still ? .plant : r < still + 0.2 ? .press : r < still + 0.3 ? .give : .strafe
            if rng.chance(0.5) { strafe = -strafe }
        }
        let to = safeNormalize(flat(e.pos - c.pos)), side = V3(-to.z, 0, to.x) * strafe
        var dir = V3.zero, pace = lerpf(0.5, 0.95, skill)
        switch stance {
        case .plant: break
        case .strafe: dir = side
        case .press: dir = side * 0.5 + to
        case .give: dir = side * 0.6 - to * 0.8
        }
        let hurt = c.total < 45 && e.total > 45 && skill > 0.3
        if hurt { dir -= to * 1.4; pace = max(pace, 0.8) } else if dist > ideal * 1.35 { dir += to * 1.1 } else if dist < ideal * 0.55 { dir -= to * 0.8 }
        let moving = simd_length(dir) > 0.1
        dir = safeNormalize(dir, side)
        let ahead = m.map.nav.cell(c.pos + dir * 1.4)
        if !m.map.nav.open[ahead] || (m.mode != .range && !m.soak.contains(c.pos + dir * 3)) { strafe = -strafe; dir = safeNormalize(-side + to * 0.4) }
        if !moving && m.soak.contains(c.pos, margin: 1) { cmd.move = .zero } else { steer(c, dir, &cmd); cmd.move *= pace }
        cmd.aim = dist > 14 && skill > 0.25

        // Trigger discipline
        let react = lerpf(0.95, 0.28, skill)
        let onTarget = abs(dy) < 0.12 + 1.2 / max(dist, 4) && abs(dp) < 0.16
        let inRange = dist < (s.shape == .long ? 60 : s.pellets > 1 ? 16 : 44)
        if m.time - seenSince > react && onTarget && inRange && b.mag > 0 {
            switch s.mech {
            case .airTank, .bow: cmd.fire = b.charge < 0.98
            case .flywheel:
                burst -= dt
                if burst < -lerpf(0.9, 0.25, skill) { burst = rng.f(0.5, 1.4) }
                cmd.fire = burst > 0; cmd.aim = true
            case .springer:
                holdFire -= dt
                if holdFire <= 0 && b.cooldown <= 0 { cmd.fire = true; holdFire = b.cycle + rng.f(0.02, lerpf(0.7, 0.12, skill)) }
            }
        }
        if b.mag == 0 && c.reloading <= 0 || c.reloading > 0 && dist < 10 {
            if let i = c.hands.indices.first(where: { $0 != c.active && c.hands[$0].mag > 0 }) { cmd.select = i }
        }
        // Gadgets and noodles
        if c.gadgets.contains(where: { $0 > 0 }) && m.tick % 120 == c.id * 5 % 120 && rng.chance(0.35 + 0.3 * skill) {
            if c.gadgets[c.gadget.rawValue] == 0 { cmd.nextGadget = true }
            else if (c.gadget == .burst || c.gadget == .sock) && dist < 20 && dist > 5 { cmd.gadget = true }
            else if c.gadget == .fort && m.time - c.lastHitTime < 1 { cmd.gadget = true }
        }
        if dist < 2 { cmd.melee = m.tick % 30 == 0 }
    }

    private func dodge(_ c: Contender, _ m: Match, _ cmd: inout Command) {
        guard m.time > nextDodge, skill > 0.35 else { return }      // Rookies stand and trade
        nextDodge = m.time + 0.12
        for p in m.projectiles where p.team != c.team {
            let d = c.chest - p.pos, dist = simd_length(d)
            if dist > 14 || dist < 2 { continue }
            let v = simd_normalize(p.vel)
            if simd_dot(d / dist, v) > 0.985 && rng.chance(0.05 + 0.3 * skill) {
                strafe = -strafe; if stance == .plant { stance = .strafe }
                if p.damage > 40 && c.rollCooldown <= 0 && rng.chance(skill) { steer(c, V3(-v.z, 0, v.x) * strafe, &cmd); cmd.roll = true }
                else if rng.chance(0.25 * skill) { cmd.jump = true }
                nextDodge = m.time + 0.7
                return
            }
        }
    }
}
