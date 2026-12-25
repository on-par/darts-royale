import Foundation
import simd

extension Match {
    static let step: Float = 0.52
    static let gravity: Float = 17

    func stepContender(_ c: Contender, _ cmd: Command, _ dt: Float) {
        c.yaw = cmd.yaw
        c.pitch = clampf(cmd.pitch, -1.4, 1.4)
        c.rollCooldown -= dt; c.meleeTime -= dt; c.switching -= dt
        switch c.life {
        case .aboard:
            ride(c, cmd)
        case .gliding: glide(c, cmd, dt)
        case .downed:
            c.downTime -= dt
            crawl(c, cmd, dt)
            if c.downTime <= 0 { tagOut(c, by: c.lastHitBy, spec: -1) }
        case .active:
            walk(c, cmd, dt)
            blasterLogic(c, cmd, dt)
            useLogic(c, cmd, dt)
        case .out: break
        }
        let e = map.extent - 5
        c.pos.x = clampf(c.pos.x, -e, e); c.pos.z = clampf(c.pos.z, -e, e)
    }

    private func glide(_ c: Contender, _ cmd: Command, _ dt: Float) {
        let f = flat(direction(yaw: c.yaw, pitch: 0)), r = rightOf(yaw: c.yaw)
        let dive = clampf(-c.pitch * 1.3, 0, 1)
        let want = (f * (cmd.move.y * 11 + 9) + r * cmd.move.x * 13) * (1 - 0.45 * dive)
        let k = 1 - exp(-1.8 * dt)
        c.vel.x += (want.x - c.vel.x) * k; c.vel.z += (want.z - c.vel.z) * k
        let sink: Float = -(7.5 + 13 * dive)
        c.vel.y += (sink - c.vel.y) * (1 - exp(-2.5 * dt))
        c.pos += c.vel * dt
        _ = world.resolve(&c.pos, radius: 0.4, height: 1.8, step: 0.6)
        let g = groundY(c.pos, maxY: c.pos.y + 1.2)
        if c.pos.y <= g.y + 0.05 {
            c.pos.y = g.y; c.vel = V3(c.vel.x * 0.4, 0, c.vel.z * 0.4)
            c.life = .active; c.onGround = true
            emit(.land(c.id))
        }
    }

    func groundY(_ p: V3, maxY: Float) -> (y: Float, surface: Surface, bouncy: Bool) {
        var g = world.ground(p.x, p.z, maxY: maxY)
        if g.y < -1.05 { g.y = -1.05; g.surface = .water }     // wading depth
        else if g.y < -0.7 { g.surface = .water }
        return g
    }

    private func crawl(_ c: Contender, _ cmd: Command, _ dt: Float) {
        let d = flat(direction(yaw: c.yaw, pitch: 0)) * cmd.move.y + rightOf(yaw: c.yaw) * cmd.move.x
        c.vel = V3(d.x * 1.1, c.vel.y - Match.gravity * dt, d.z * 1.1)
        c.pos += flat(c.vel) * dt
        _ = world.resolve(&c.pos, radius: 0.38, height: 0.9, step: Match.step)
        c.pos.y += c.vel.y * dt
        let g = groundY(c.pos, maxY: c.pos.y + Match.step + 0.2)
        if c.pos.y < g.y { c.pos.y = g.y; c.vel.y = 0 }
    }

    private func walk(_ c: Contender, _ cmd: Command, _ dt: Float) {
        // Mantling overrides everything
        if c.mantle > 0 {
            c.mantle -= dt
            let t = clampf(1 - c.mantle / 0.32, 0, 1)
            let up = min(1, t * 1.6), over = clampf(t * 1.8 - 0.8, 0, 1)
            c.pos = V3(lerpf(c.mantleFrom.x, c.mantleTo.x, over), lerpf(c.mantleFrom.y, c.mantleTo.y, up), lerpf(c.mantleFrom.z, c.mantleTo.z, over))
            c.vel = .zero; c.onGround = true
            return
        }
        let f = flat(direction(yaw: c.yaw, pitch: 0)), r = rightOf(yaw: c.yaw)
        var mv = cmd.move
        let ml = simd_length(mv)
        if ml > 1 { mv /= ml }
        var wish = f * mv.y + r * mv.x
        let busy = c.eating != nil || c.reloading > 0
        c.aiming = cmd.aim && c.roll <= 0 && c.eating == nil
        c.sprinting = cmd.sprint && mv.y > 0.3 && !c.aiming && !cmd.fire && !c.crouching && c.eating == nil && c.slide <= 0
        let pressedCrouch = cmd.crouch && !c.last.crouch

        // Slide out of a sprint, crouch otherwise
        if pressedCrouch && c.onGround && simd_length(flat(c.vel)) > 5.6 && c.slide <= 0 {
            c.slide = 0.85; c.slideDir = safeNormalize(flat(c.vel), f)
            emit(.slide(c.id))
        }
        if c.slide > 0 { c.slide -= dt; if !c.onGround { c.slide = max(c.slide, 0.1) } }
        let wantCrouch = cmd.crouch && c.slide <= 0
        if c.crouching && !wantCrouch && world.ceiling(c.pos.x, c.pos.z, from: c.pos.y + 1.15, to: c.pos.y + 1.85) != nil { /* stay low */ }
        else { c.crouching = wantCrouch }

        // Dodge roll
        if cmd.roll && !c.last.roll && c.rollCooldown <= 0 && c.onGround {
            c.roll = 0.42; c.rollCooldown = 2.4; c.slide = 0
            c.rollDir = simd_length(wish) > 0.2 ? safeNormalize(wish) : -f
            c.eating = nil
            emit(.roll(c.id))
        }
        var speed: Float = c.crouching ? 2.6 : c.aiming ? 3.1 : c.sprinting ? 7.3 : 4.9
        if busy { speed *= 0.8 }
        if c.blaster.info.shape == .minigun || c.blaster.info.shape == .drum { speed *= 0.92 }
        let ground = groundY(c.pos, maxY: c.pos.y + Match.step)
        if ground.surface == .water && c.pos.y < -0.6 { speed *= 0.6 }
        wish *= speed
        if c.roll > 0 { c.roll -= dt; wish = c.rollDir * 9.6 }
        else if c.slide > 0 { wish = c.slideDir * lerpf(4, 10.5, c.slide / 0.85) + r * mv.x * 1.5 }

        let accel: Float = c.onGround ? (c.roll > 0 || c.slide > 0 ? 40 : 13) : 2.6
        let k = 1 - exp(-accel * dt)
        c.vel.x += (wish.x - c.vel.x) * k
        c.vel.z += (wish.z - c.vel.z) * k

        // Jump, or mantle if there is a ledge in front
        if cmd.jump && !c.last.jump || (cmd.jump && !c.onGround) {
            if tryMantle(c, simd_length(wish) > 0.5 ? safeNormalize(wish) : f) { return }
        }
        if cmd.jump && !c.last.jump && c.onGround {
            c.vel.y = 6.4; c.onGround = false; c.slide = 0
            emit(.jump(c.id))
        }

        let kv = 1 - exp(-6 * dt)
        c.knock -= c.knock * kv
        c.pos += (flat(c.vel) + c.knock) * dt
        _ = world.resolve(&c.pos, radius: 0.38, height: c.height, step: Match.step)

        // Vertical
        if c.onGround {
            let g = groundY(c.pos, maxY: c.pos.y + Match.step)
            if g.bouncy { bounce(c, g.y) }
            else if c.pos.y - g.y > 0.55 { c.onGround = false; c.vel.y = 0 }
            else {
                // Ease over steps so stairs feel like stairs
                c.pos.y += (g.y - c.pos.y) * (g.y > c.pos.y ? 1 - exp(-22 * dt) : 1 - exp(-30 * dt))
                c.vel.y = 0
            }
        } else {
            c.vel.y -= Match.gravity * dt
            var ny = c.pos.y + c.vel.y * dt
            if c.vel.y > 0, let top = world.ceiling(c.pos.x, c.pos.z, from: c.pos.y + c.height - 0.1, to: ny + c.height) {
                ny = min(ny, top - c.height); c.vel.y = 0
            }
            let g = groundY(c.pos, maxY: c.pos.y + 0.3)
            if ny <= g.y {
                ny = g.y
                if g.bouncy { c.pos.y = ny; bounce(c, g.y); return }
                if c.vel.y < -3 { emit(.land(c.id)) }
                c.vel.y = 0; c.onGround = true
            }
            c.pos.y = ny
        }
        // Launch pads
        if c.onGround {
            for pad in map.cannons where flatDistance(pad.pos, c.pos) < 1.3 && abs(c.pos.y - pad.pos.y) < 1 {
                c.vel = pad.vel; c.onGround = false; c.slide = 0; c.roll = 0
                c.pos.y += 0.3
                emit(.cannon(c.pos))
            }
            let sp = simd_length(flat(c.vel))
            c.stepDistance += sp * dt
            if c.stepDistance > (c.sprinting ? 2.5 : 1.9) && c.slide <= 0 { c.stepDistance = 0; if !c.crouching { emit(.step(c.id)) } }
        }
    }

    private func bounce(_ c: Contender, _ y: Float) {
        c.pos.y = y + 0.05; c.vel.y = 13.5; c.onGround = false; c.slide = 0
        emit(.trampoline(c.pos))
    }

    private func tryMantle(_ c: Contender, _ dir: V3) -> Bool {
        let probe = c.pos + dir * 0.75
        let g = world.ground(probe.x, probe.z, maxY: c.pos.y + 2.15, pad: 0)
        let rise = g.y - c.pos.y
        guard rise > 0.55, rise < 2.15, !g.bouncy, world.ceiling(probe.x, probe.z, from: g.y + 0.3, to: g.y + 1.2) == nil else { return false }
        var spot = V3(probe.x, g.y, probe.z)
        _ = world.resolve(&spot, radius: 0.3, height: 1.1, step: 0.3)
        guard flatDistance(spot, probe) < 0.35 else { return false }
        c.mantleFrom = c.pos; c.mantleTo = V3(spot.x, g.y, spot.z); c.mantle = 0.32
        c.vel = .zero; c.slide = 0
        emit(.jump(c.id))
        return true
    }

    // MARK: Blasters

    private func blasterLogic(_ c: Contender, _ cmd: Command, _ dt: Float) {
        // Switching
        var want: Int?
        if let s = cmd.select, s < c.hands.count, s != c.active { want = s }
        else if cmd.swap && !c.last.swap && c.hands.count > 1 { want = (c.active + 1) % c.hands.count }
        if let w = want {
            c.active = w; c.switching = 0.35; c.reloading = 0; c.eating = nil
            c.hands[w].charge = 0
            emit(.swapped(c.id))
        }
        let pressed = cmd.fire && !c.last.fire, released = !cmd.fire && c.last.fire
        var b = c.blaster
        let s = b.info
        b.cooldown -= dt

        // Reload
        if c.reloading > 0 {
            if pressed && b.mag > 0 && s.mech != .airTank && s.mech != .bow { c.reloading = 0 }
            else {
                c.reloading -= dt
                if c.reloading <= 0 {
                    let need = b.magSize - b.mag, got = min(need, c.ammo(for: b.family))
                    b.mag += got
                    if !c.infinite { c.reserve[b.family.rawValue] -= got }
                    b.needsPrime = false; b.cooldown = 0
                    emit(.reload(c.id, started: false))
                }
            }
        }
        let canReload = b.mag < b.magSize && c.ammo(for: b.family) > 0 && c.reloading <= 0
        let blocked = c.switching > 0 || c.reloading > 0 || c.roll > 0 || c.eating != nil || c.meleeTime > 0
        if (cmd.reload && !c.last.reload || (b.mag == 0 && b.cooldown < -0.05 && !blocked)) && canReload && c.eating == nil {
            c.reloading = b.reload; b.charge = 0
            emit(.reload(c.id, started: true))
        }
        if pressed && b.mag == 0 && !canReload && c.reloading <= 0 { emit(.dry(c.id)) }

        var shot: Float?
        switch s.mech {
        case .springer:
            if b.needsPrime {
                let prog = 1 - b.cooldown / max(0.01, b.cycle)
                if pressed && prog >= 0.5 && prog <= 0.82 {
                    b.cooldown = 0; b.needsPrime = false; c.stats.snaps += 1
                    emit(.primed(c.id, snap: true))
                } else if b.cooldown <= 0 { b.needsPrime = false; emit(.primed(c.id, snap: false)) }
            }
            if cmd.fire && !blocked && b.cooldown <= 0 && b.mag > 0 { shot = 1; b.cooldown = b.cycle; b.needsPrime = b.mag > 1 }
        case .flywheel:
            let rev = (cmd.fire || cmd.aim) && !blocked && b.mag > 0
            b.charge = clampf(b.charge + (rev ? dt / max(0.01, b.chargeTime) : -dt * 0.9), 0, 1)
            if cmd.fire && !blocked && b.cooldown <= 0 && b.mag > 0 && b.charge > 0.82 {
                shot = lerpf(0.72, 1, b.charge)
                b.charge -= s.auto ? 0.05 : 0.08
                b.cooldown = b.cycle * (s.auto || pressed ? 1 : 1.35)
            }
        case .airTank, .bow:
            if cmd.fire && !blocked && b.mag > 0 && b.cooldown <= 0 { b.charge = min(1, b.charge + dt / b.chargeTime) }
            else if released && !blocked && b.mag > 0 && b.charge > 0.2 { shot = lerpf(0.55, 1, b.charge); b.cooldown = b.cycle; b.charge = 0 }
            else if !cmd.fire { b.charge = max(0, b.charge - dt * 3) }
        }
        if let power = shot {
            b.mag -= 1
            c.lastShot = time
            fire(c, b, power, cmd)
        }
        c.blaster = b
    }

    /// Where foam leaves from and which way it goes, before spread.
    func shotLine(_ c: Contender, _ aimPoint: V3?) -> (from: V3, dir: V3) {
        var m = c.muzzle
        if let h = world.raycast(c.eye, m, radius: 0.05) { m = c.eye + (m - c.eye) * max(0, h.t - 0.1) }
        var dir = c.forward
        if let a = aimPoint, simd_length(a - m) > 1.2, simd_dot(simd_normalize(a - m), c.forward) > 0.3 { dir = simd_normalize(a - m) }
        return (m, dir)
    }

    private func fire(_ c: Contender, _ b: Blaster, _ power: Float, _ cmd: Command) {
        let s = b.info
        let (m, dir) = shotLine(c, cmd.aimPoint)
        let moving = simd_length(flat(c.vel))
        let loose: Float = (c.aiming ? 0.4 : 1) * (c.crouching ? 0.8 : 1) * (moving > 3 ? 1.25 : 1) * (c.onGround ? 1 : 1.9)
        // Called shots go exactly where they are pointed: a miss is yours, never the dice's
        let called = mode == .callShot, power = called ? 1 : power
        let curve: Float = called ? callCurve(c) : s.family == .disc ? clampf(simd_dot(c.vel, rightOf(yaw: c.yaw)) / 4.9, -1, 1) * 0.95 : 0
        for i in 0..<s.pellets {
            let k = called ? 0 : b.spread * .pi / 180
            var yo: Float, po: Float
            if s.pellets > 1 {
                yo = (Float(i) - Float(s.pellets - 1) / 2) * k * (c.aiming ? 0.6 : 1); po = rng.f(-0.25, 0.25) * k
            } else {
                let a = rng.f(0, 2 * .pi), r = sqrt(rng.f()) * k * loose
                yo = cos(a) * r; po = sin(a) * r
            }
            let yp = yawPitch(dir)
            let d = direction(yaw: yp.yaw - yo, pitch: yp.pitch + po)
            var damage = b.damage
            if s.mech == .airTank || s.mech == .bow { damage *= lerpf(0.55, 1, (power - 0.55) / 0.45) }
            spawnProjectile(Projectile(id: newID(), owner: c.id, team: c.team, family: s.family, spec: s.id, pos: m, prev: m,
                                       vel: d * b.speed * power, damage: damage, bounces: s.family.ammo.bounces + s.bounceBonus,
                                       curve: curve, life: s.family.ammo.life, origin: m, splits: s.splits))
        }
        c.stats.shots += s.pellets
        noises.append((c.pos, s.noise, c.team, time))
        emit(.fired(who: c.id, spec: s.id, pos: m, dir: dir, power: power))
    }

    // MARK: Snacks, gadgets, melee, interaction

    private func useLogic(_ c: Contender, _ cmd: Command, _ dt: Float) {
        if c.slowHeal > 0 { let h = min(c.slowHeal, 8 * dt); c.slowHeal -= h; c.vest = min(100, c.vest + h) }
        if let e = c.eating {
            c.eatTime -= dt
            if cmd.fire && !c.last.fire { c.eating = nil }
            else if c.eatTime <= 0 {
                c.eating = nil
                if !c.infinite { c.snacks[e.rawValue] -= 1 }
                if e == .pop { c.slowHeal += e.heal } else { c.vest = min(100, c.vest + e.heal) }
                emit(.snack(c.id, done: true))
            }
        } else if cmd.snack && !c.last.snack {
            let missing = 100 - c.vest
            let order: [SnackKind] = missing > 55 ? [.sandwich, .pop, .juice] : [.juice, .pop, .sandwich]
            if missing < 1 { if c.isPlayer { emit(.denied(c.id, "Vest is full")) } }
            else if let k = order.first(where: { c.snacks[$0.rawValue] > 0 }) {
                c.eating = k; c.eatTime = k.time; c.reloading = 0
                emit(.snack(c.id, done: false))
            } else if c.isPlayer { emit(.denied(c.id, "No snacks")) }
        }
        if cmd.nextGadget && !c.last.nextGadget {
            for i in 1...4 { let g = GadgetKind(rawValue: (c.gadget.rawValue + i) % 4)!; if c.gadgets[g.rawValue] > 0 { c.gadget = g; break } }
        }
        if cmd.gadget && !c.last.gadget { useGadget(c, cmd) }
        if cmd.melee && !c.last.melee && c.meleeTime <= 0 {
            c.meleeTime = 0.5; c.eating = nil; c.reloading = 0
            emit(.melee(c.id))
            for t in contenders where t.id != c.id && t.team != c.team && (t.life == .active || t.life == .downed) {
                let d = t.chest - c.eye
                if simd_length(d) < 2.5 && simd_dot(simd_normalize(d), c.forward) > 0.6 && world.clear(c.eye, t.chest) {
                    t.knock += safeNormalize(flat(d)) * 9
                    damage(t, by: c.id, amount: 22, zone: .vest, at: t.chest, spec: -1)
                }
            }
        }
        if cmd.interact { interact(c, first: !c.last.interact, dt) }
        else { for t in contenders where t.life == .downed && t.team == c.team { t.reviveProgress = max(0, t.reviveProgress - dt * 0.3) } }
    }

    private func useGadget(_ c: Contender, _ cmd: Command) {
        if c.gadgets[c.gadget.rawValue] == 0, let g = GadgetKind.allCases.first(where: { c.gadgets[$0.rawValue] > 0 }) { c.gadget = g }
        let g = c.gadget
        guard c.gadgets[g.rawValue] > 0 else { if c.isPlayer { emit(.denied(c.id, "No gadgets")) }; return }
        c.gadgets[g.rawValue] -= 1
        switch g {
        case .burst, .sock:
            let d = direction(yaw: c.yaw, pitch: c.pitch + 0.18)
            spawnProjectile(Projectile(id: newID(), owner: c.id, team: c.team, family: .jumbo, spec: -1, pos: c.eye + d * 0.5, prev: c.eye, vel: d * (g == .burst ? 17 : 19) + flat(c.vel) * 0.4,
                                       damage: g == .burst ? 48 : 58, bounces: g == .burst ? 2 : 0, life: g == .burst ? 1.6 : 4, origin: c.eye, gadget: g))
            emit(.melee(c.id))
        case .fort:
            let f = flat(direction(yaw: c.yaw, pitch: 0)), p = c.pos + f * 1.5
            forts.append(Fort(id: newID(), pos: V3(p.x, world.ground(p.x, p.z, maxY: c.pos.y + 0.8).y, p.z), health: 220, expires: time + 40, alongX: abs(f.z) > abs(f.x), born: time))
            emit(.fort(p))
        case .vacuum:
            emit(.vacuum(c.pos))
            for i in pickups.indices.reversed() where simd_length(pickups[i].pos - c.pos) < 16 && !pickups[i].fixed {
                if case .ammo(let f, let n) = pickups[i].kind {
                    let room = f.ammo.reserveCap - c.reserve[f.rawValue]
                    if room > 0 { c.reserve[f.rawValue] += min(room, n); c.stats.scavenged += min(room, n); pickups.remove(at: i) }
                }
            }
        }
    }

    enum Interaction { case chest(Int), vending(Int), blaster(Int), revive(Int), station(Int) }

    func interaction(for c: Contender) -> (kind: Interaction, label: String)? {
        var best: Float = 2.4, out: (Interaction, String)?
        for t in contenders where t.life == .downed && t.team == c.team && t.id != c.id {
            if simd_length(t.pos - c.pos) < 2.3 { return (.revive(t.id), "High-five \(t.name)") }
        }
        for (i, s) in map.stations.enumerated() { let d = simd_length(s.pos - c.pos); if d < best { best = d; out = (.station(i), stationLabel(s)) } }
        for (i, h) in chests.enumerated() where !h.opened && h.fall < 0.5 {
            let d = simd_length(h.pos - c.pos)
            if d < best { best = d; out = (.chest(i), h.kind == .toy ? "Open toy chest" : h.kind == .grail ? "Open Grail crate" : "Open supply drop") }
        }
        for (i, v) in map.vending.enumerated() where mode != .range {
            let d = simd_length(v - c.pos)
            if d < best { best = d; out = (.vending(i), c.tickets > 0 ? "Vending machine · 1 of \(c.tickets) tickets" : "Vending machine · needs a ticket") }
        }
        for (i, p) in pickups.enumerated() {
            if case .blaster(let b) = p.kind {
                let d = simd_length(p.pos - c.pos)
                if d < best { best = d; out = (.blaster(i), "\(Tier.names[b.tier]) \(b.info.name)") }
            }
        }
        return out.map { ($0.0, $0.1) }
    }

    private func interact(_ c: Contender, first: Bool, _ dt: Float) {
        guard let it = interaction(for: c) else { return }
        if case .revive(let id) = it.kind {
            let t = contenders[id]
            t.reviveProgress += dt / 2
            if t.reviveProgress >= 1 {
                t.life = .active; t.vest = 40; t.reviveProgress = 0; t.damagedBy = [:]; t.onGround = true
                c.stats.revives += 1
                emit(.revived(id, by: c.id))
            }
            return
        }
        guard first else { return }
        switch it.kind {
        case .chest(let i): openChest(i, by: c)
        case .vending(let i):
            guard c.tickets > 0 else { if c.isPlayer { emit(.denied(c.id, "Tag someone to earn a ticket")) }; return }
            c.tickets -= 1
            let p = map.vending[i] + V3(0, 0.3, 0), b = randomBlaster(quality: 4)
            drop(.blaster(b), at: p, scatter: 1.8); drop(.ammo(b.family, b.family.ammo.pickup * 2), at: p, scatter: 1.8); drop(.snack(.juice), at: p, scatter: 1.8)
            emit(.chest(p, .toy))
        case .blaster(let i): take(c, i)
        case .station(let i): useStation(map.stations[i], c)
        case .revive: break
        }
    }

    /// Pick up a blaster by hand, swapping out the current one when both slots are full.
    func take(_ c: Contender, _ i: Int) {
        guard case .blaster(var b) = pickups[i].kind else { return }
        if pickups[i].fixed { b = Blaster(b.spec, tier: range.tier, mods: range.mods) }
        if c.hands.count < 3 { c.hands.append(b); c.active = c.hands.count - 1 }
        else {
            let slot = c.active == 0 ? 1 : c.active
            if !pickups[i].fixed { drop(.blaster(c.hands[slot]), at: c.pos, scatter: 0.8) }
            c.hands[slot] = b; c.active = slot
        }
        c.switching = 0.35; c.reloading = 0
        if !pickups[i].fixed { pickups.remove(at: i) }
        emit(.pickup(c.id, "\(Tier.names[b.tier]) \(b.info.name)")); emit(.swapped(c.id))
    }

    /// Walk-over pickups.
    func collect() {
        for c in contenders where c.life == .active {
            for i in pickups.indices.reversed() {
                let p = pickups[i]
                if p.fixed { continue }
                let d = p.pos - c.pos
                if d.x * d.x + d.z * d.z > 1.5 || abs(d.y) > 1.2 { continue }
                var gone = false
                switch p.kind {
                case .ammo(let f, let n):
                    let room = f.ammo.reserveCap - c.reserve[f.rawValue]
                    if room > 0 {
                        let k = min(room, n)
                        c.reserve[f.rawValue] += k
                        if p.spent { c.stats.scavenged += k }
                        if k < n { pickups[i].kind = .ammo(f, n - k) } else { gone = true }
                        emit(.pickup(c.id, "+\(k) \(f.name.lowercased())"))
                    }
                case .blaster(let b):
                    if c.hands.count < 3 {
                        c.hands.append(b); gone = true
                        if c.active == 0 { c.active = c.hands.count - 1; c.switching = 0.3; c.reloading = 0 }
                        emit(.pickup(c.id, "\(Tier.names[b.tier]) \(b.info.name)"))
                    }
                case .mod(let m):
                    if let h = ([c.active] + Array(c.hands.indices)).first(where: { c.hands[$0].freeSlots > 0 && !c.hands[$0].mods.contains(m) }) {
                        c.hands[h].mods.insert(m); gone = true
                        emit(.pickup(c.id, "\(m.name) → \(c.hands[h].info.name)"))
                    }
                case .padding(let n):
                    if c.padding < 99 { c.padding = min(100, c.padding + Float(n)); gone = true; emit(.pickup(c.id, "+\(n) padding")) }
                case .snack(let s):
                    if c.snacks[s.rawValue] < s.cap { c.snacks[s.rawValue] += 1; gone = true; emit(.pickup(c.id, s.name)) }
                case .gadget(let g, let n):
                    if c.gadgets[g.rawValue] < g.stack {
                        if c.gadgets.allSatisfy({ $0 == 0 }) { c.gadget = g }
                        c.gadgets[g.rawValue] = min(g.stack, c.gadgets[g.rawValue] + n); gone = true
                        emit(.pickup(c.id, g.name))
                    }
                case .ticket: c.tickets += 1; gone = true
                }
                if gone { pickups.remove(at: i) }
            }
        }
    }
}
