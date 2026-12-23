import Foundation
import simd

struct RangeState {
    var tier = 0
    var mods: Mods = []
    var dodge = false
    var turretTimer: Float = 0
    var drill: Float = 0           // seconds left
    var drillOver = false
    var score = 0, combo = 0, best = 0
    var shots = 0, hits = 0
    var lesson = -1                // tutorial step, -1 = not running
    var lessonProgress: Float = 0
    var lessonTimer: Float = 0
    var botCount = 0
    var chrono: (speed: Float, distance: Float, time: Float, drop: Float)?
    var dodged = 0
}

struct Lesson { var title: String; var text: String; var done: String }

extension Match {
    static let medals: [(String, Int)] = [("Dez's record", 4200), ("Gold", 2800), ("Silver", 1700), ("Bronze", 800)]
    static let lessons: [Lesson] = [
        Lesson(title: "Prime and fire", text: "That's a springer. Tag the 5 metre target. Tap fire again mid-prime for a snap prime.", done: "Hear that clack? That's happiness."),
        Lesson(title: "Darts drop", text: "Foam is light. Aim a little high and tag the 30 metre target.", done: "There's the arc. You'll never unsee it."),
        Lesson(title: "Lead the target", text: "Now one that moves. Aim where it's going, not where it is. Right-hand rail.", done: "Ahead of the target. Always ahead."),
        Lesson(title: "Rev, then fire", text: "Flywheels need a spin-up. Hold fire, or aim to pre-rev. Tag any three targets.", done: "Loud, isn't it? They'll hear you too."),
        Lesson(title: "Pick up after yourself", text: "Your spent darts are lying downrange. Walk over any pile to scavenge it.", done: "Free ammo. The oldest trick in the Royale."),
        Lesson(title: "Bank a ball", text: "Balls bounce. Bank one off a side wall into the hidden target in the Bounce Room, on the left.", done: "Geometry finally paid off."),
        Lesson(title: "Bend a disc", text: "Strafe while you fire a disc and it curves that way. Tag any target with one.", done: "Beautiful. That's the whole lesson. Ring the drill bell when you're ready."),
    ]

    func setupRange() {
        let c = Contender(id: 0, name: config.playerName, team: 0, isPlayer: true)
        c.pos = map.spawn; c.prevPos = c.pos; c.infinite = true
        c.snacks = [1, 1, 1]; c.gadgets = [3, 3, 2, 1]
        if config.playerIsBot { c.bot = BotBrain(skill: 0.7, seed: rng.next()) }
        contenders = [c]
        soak.radius = 1000; soak.nextRadius = 1000; soak.finished = true
        for (i, p) in map.blasterWall.enumerated() where i < Arsenal.all.count {
            pickups.append(Pickup(id: newID(), kind: .blaster(Blaster(i, tier: Arsenal.grails.contains(i) ? 4 : 0)), pos: p, fixed: true))
        }
    }

    func stationLabel(_ s: Station) -> String {
        switch s.kind {
        case .drill: return range.drill > 0 ? "Stop the drill" : "Start 60-second drill"
        case .tier: return "Tier bench: \(Tier.names[range.tier])"
        case .mods: return range.mods.isEmpty ? "Mod bench: fit everything" : "Mod bench: strip mods"
        case .dodge: return range.dodge ? "Stop the dodge lane" : "Start the dodge lane"
        case .bots: return range.botCount >= 5 ? "Clear the bot yard" : "Bot yard: add an opponent (\(range.botCount)/5)"
        case .tutorial: return range.lesson >= 0 ? "Skip this lesson" : "Start Dez's lesson"
        }
    }

    func useStation(_ s: Station, _ c: Contender) {
        switch s.kind {
        case .drill: range.drill > 0 ? endDrill() : startDrill()
        case .tier:
            range.tier = (range.tier + 1) % 4
            for i in c.hands.indices where c.hands[i].tier < 4 { c.hands[i].tier = range.tier }
        case .mods:
            range.mods = range.mods.isEmpty ? [.barrel, .scope, .feed, .power, .grip] : []
            for i in c.hands.indices { c.hands[i].mods = range.mods }
        case .dodge: range.dodge.toggle(); range.turretTimer = 1.5; range.dodged = 0
        case .bots:
            if range.botCount >= 5 { range.botCount = 0; contenders.removeAll { $0.id != 0 } }
            else {
                range.botCount += 1
                let b = Contender(id: contenders.count, name: Lines.names[rng.int(Lines.names.count)], team: contenders.count, isPlayer: false)
                b.team = 1
                b.bot = BotBrain(skill: rng.f(config.difficulty.skill.0, config.difficulty.skill.1), seed: rng.next())
                placeYardBot(b)
                contenders.append(b)
            }
        case .tutorial: range.lesson < 0 ? startLesson(0) : startLesson(range.lesson + 1)
        }
        emit(.pickup(c.id, stationLabel(s)))
    }
    private func placeYardBot(_ b: Contender) {
        let p = map.nav.point(map.nav.nearestOpen(V3(rng.f(-40, 40), 0, rng.f(34, 54))) ?? 0)
        b.pos = p; b.prevPos = p; b.life = .active; b.vest = 100; b.padding = 25; b.infinite = true
        let pool = Arsenal.all.filter { $0.weight > 2 }.map(\.id)
        b.hands = [Blaster(0), Blaster(rng.pick(pool))]; b.active = 1
        b.bot?.reset()
    }

    func startLesson(_ i: Int) {
        guard i < Match.lessons.count else { range.lesson = -1; emit(.tutorial(-1)); return }
        range.lesson = i; range.lessonProgress = 0; range.lessonTimer = 0
        let c = player
        func hand(_ key: String) { c.hands = [Blaster(0, tier: range.tier), Blaster(Arsenal.index(key), tier: range.tier)]; c.active = 1; c.reloading = 0; emit(.swapped(0)) }
        switch i {
        case 0: c.hands = [Blaster(0)]; c.active = 0
        case 1: hand("pump")
        case 3: hand("carbine")
        case 4: c.stats.scavenged = 0; c.reserve = [0, 0, 0, 0, 0]
        case 5: hand("gumball")
        case 6: hand("skimmer")
        default: break
        }
        emit(.tutorial(i)); emit(.caption("Dez", Match.lessons[i].text))
    }

    func startDrill() {
        range.drill = 60; range.score = 0; range.combo = 0; range.shots = player.stats.shots; range.hits = 0; range.drillOver = false
        for i in map.targets.indices where map.targets[i].popup { map.targets[i].active = false; map.targets[i].downFor = rng.f(0, 1.2) }
        emit(.drill(started: true)); emit(.caption("Dez", "Sixty seconds. Far ones pay more. Don't break the streak!"))
    }
    func endDrill() {
        range.drill = 0; range.drillOver = true; range.best = max(range.best, range.score)
        for i in map.targets.indices where map.targets[i].popup { map.targets[i].active = false }
        emit(.drill(started: false))
        let m = Match.medals.first { range.score >= $0.1 }
        emit(.caption("Dez", m.map { "\(range.score) points. \($0.0)!" } ?? "\(range.score) points. Again?"))
    }

    /// Projectile versus range targets. Returns true if the projectile was consumed.
    func hitTarget(_ p: inout Projectile) -> Bool {
        guard p.owner == 0 else { return false }
        for i in map.targets.indices {
            let t = map.targets[i]
            guard t.active, t.downFor <= 0 else { continue }
            let c = t.at(time), s = segmentDistance(p.prev, p.pos, c, c)
            guard s.dist < t.radius + p.family.ammo.radius else { continue }
            if let w = world.raycast(p.prev, p.pos), w.t < s.t { continue }
            let at = p.prev + (p.pos - p.prev) * s.t, d = simd_length(p.origin - c)
            map.targets[i].downFor = t.popup ? 0.9 : 1.3
            if t.popup { map.targets[i].active = false }
            p.pos = at; p.spent = true
            let line = safeNormalize(c - p.origin)
            let drop = p.origin.y + line.y * d - at.y
            range.chrono = (simd_length(p.vel), d, p.age, drop)
            player.stats.hits += 1
            emit(.targetHit(pos: at, distance: d, time: p.age, drop: drop, offset: V2(at.x - c.x, at.y - c.y) / t.radius))
            // Ammo falls in front of the target
            if p.gadget == nil { drop_(p, c) }
            if range.drill > 0 {
                range.combo += 1; range.hits += 1
                range.score += Int((40 + d * 4) * (1 + Float(min(range.combo, 10)) * 0.1) * (t.speed > 0 ? 1.6 : 1))
            }
            lessonHit(t, d, p)
            return true
        }
        return false
    }
    private func drop_(_ p: Projectile, _ c: V3) { drop(.ammo(p.family, 1), at: c + V3(0, -0.8, 0.8), spent: true, expires: time + 60) }

    private func lessonHit(_ t: RangeTarget, _ d: Float, _ p: Projectile) {
        var step: Float = 0
        switch range.lesson {
        case 0: step = 1
        case 1: step = d > 24 && t.speed == 0 ? 1 : 0
        case 2: step = t.speed > 0 ? 1 : 0
        case 3: step = p.spec >= 0 && Arsenal.all[p.spec].mech == .flywheel ? 0.34 : 0
        case 5: step = p.family == .ball && p.bounces < Family.ball.ammo.bounces ? 1 : 0
        case 6: step = p.family == .disc && abs(p.curve) > 0.25 ? 1 : 0
        default: break
        }
        if range.lessonTimer <= 0 { range.lessonProgress += step }
    }

    func stepRange(_ dt: Float) {
        for i in map.targets.indices where map.targets[i].downFor > 0 {
            map.targets[i].downFor -= dt
        }
        if range.drill > 0 {
            range.drill -= dt
            let up = map.targets.filter { $0.popup && $0.active }.count
            if up < 3, let i = map.targets.indices.filter({ map.targets[$0].popup && !map.targets[$0].active && map.targets[$0].downFor <= 0 }).randomElement(using: &rng) {
                map.targets[i].pos = V3(rng.f(-12, 12), rng.f(1, 2.6), -rng.f(8, 38))
                map.targets[i].rail = rng.chance(0.4) ? V3(rng.f(3, 7), 0, 0) : .zero
                map.targets[i].speed = map.targets[i].rail.x > 0 ? rng.f(2, 4.5) : 0
                map.targets[i].active = true
            }
            if range.drill <= 0 { endDrill() }
        }
        // Tutorial
        if range.lesson >= 0 {
            if range.lesson == 4 && player.stats.scavenged > 0 && range.lessonTimer <= 0 { range.lessonProgress = 1 }
            if range.lessonTimer > 0 {
                range.lessonTimer -= dt
                if range.lessonTimer <= 0 { startLesson(range.lesson + 1) }
            } else if range.lessonProgress >= 1 {
                range.lessonTimer = 2.4
                emit(.caption("Dez", Match.lessons[range.lesson].done))
            }
        }
        // Dodge lane turret
        let c = player, inLane = c.pos.x > 37 && c.pos.x < 51 && c.pos.z > -45 && c.pos.z < -4
        if range.dodge {
            range.turretTimer -= dt
            if range.turretTimer <= 0 && inLane {
                range.turretTimer = rng.f(0.5, 1.15)
                let from = V3(44, 1.6, -46.6), fam: Family = rng.pick([.dart, .dart, .jumbo, .ball, .disc])
                let sp = fam.ammo.speed * 0.85, d = simd_length(c.chest - from), t = d / sp
                let aim = c.chest + flat(c.vel) * t * rng.f(0, 0.7) + V3(0, 0.5 * fam.ammo.gravity * t * t, 0)
                spawnProjectile(Projectile(id: newID(), owner: -1, team: 99, family: fam, spec: -1, pos: from, prev: from, vel: simd_normalize(aim - from) * sp, damage: 10, bounces: 0, life: 4, origin: from))
                emit(.turret(from))
            }
        }
        for b in contenders where b.id != 0 && b.life == .out { b.respawn -= dt; if b.respawn <= 0 { placeYardBot(b); emit(.respawned(b.id)) } }
        if c.vest < 100 && time - c.lastHitTime > 4 { c.vest = min(100, c.vest + 20 * dt) }
        for g in GadgetKind.allCases where tick % 600 == 0 { c.gadgets[g.rawValue] = g.stack }
    }
}
