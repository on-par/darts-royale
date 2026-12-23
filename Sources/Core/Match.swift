import Foundation
import simd

enum Mode: String, Codable, CaseIterable {
    case royaleSolo, royaleSquads, brawl, range, callShot
    var title: String {
        switch self {
        case .royaleSolo: return "Mini Royale — Solo"
        case .royaleSquads: return "Mini Royale — Squads"
        case .brawl: return "Backyard Brawl"
        case .range: return "Firing Range"
        case .callShot: return "Call Your Shot"
        }
    }
    var isRoyale: Bool { self == .royaleSolo || self == .royaleSquads }
}

enum Difficulty: Int, Codable, CaseIterable {
    case rookie, regular, champion
    var name: String { ["Rookie", "Regular", "Champion"][rawValue] }
    var skill: (Float, Float) { [(0.05, 0.35), (0.3, 0.65), (0.6, 0.95)][rawValue] }
}

struct MatchConfig {
    var mode: Mode
    var seed: UInt64 = 1
    var difficulty: Difficulty = .rookie
    var playerName = "You"
    var contenders = 24
    var loadout = 6            // Brawl primary
    var arena = 0              // Brawl arena
    var playerIsBot = false    // attract mode and soak tests
    var call = CallRules()
    /// Two people on two devices, in seat order. Both devices build the same match; only `seat` differs.
    var players: [PlayerCard] = []
    var seat = 0
    var online: Bool { players.count > 1 }
}
/// Who is coming to play, as the other device needs to know them.
struct PlayerCard: Equatable { var name: String, loadout = 6 }

final class Match {
    static let dt: Float = 1 / 60
    /// Whose eyes the device has. The owner's, except in Call Your Shot where the turn goes round.
    /// Never let the simulation depend on it: it is not the same on two devices playing together.
    var me = 0
    /// Which contender the owner of this device is. Always 0 unless two devices are playing together.
    var seat: Int { config.seat }
    var owner: Contender { contenders[seat] }
    /// The eyes belong to someone holding this device, not to a bot or to a friend across the room.
    var yours: Bool { player.bot == nil && (!config.online || me == seat) }
    private var inputs: [Command] = []
    /// This tick's command for a person. On one device whoever is up gets it.
    func input(_ id: Int) -> Command { inputs.count == 1 ? inputs[0] : inputs.indices.contains(id) ? inputs[id] : Command() }

    let config: MatchConfig
    let map: WorldMap
    var world: CollisionWorld { map.world }
    var rng: RNG
    private(set) var time: Float = 0
    private(set) var tick = 0
    var contenders: [Contender] = []
    var projectiles: [Projectile] = []
    var pickups: [Pickup] = []
    var chests: [Chest] = []
    var forts: [Fort] = []
    var soak = Soak()
    var events: [SimEvent] = []
    var noises: [(pos: V3, radius: Float, team: Int, time: Float)] = []
    var ended = false
    var winner: Int?                      // team
    var scores = [0, 0]
    var timeLeft: Float = 300
    var barge = (from: V3.zero, to: V3.zero, t: Float(0))
    static let bargeTime: Float = 20
    var lottery = Lottery(teams: 0, seed: 0)
    var range = RangeState()
    var call: CallShot!
    private var nextID = 1
    private var captionCooldown: Float = 0
    private var announcedTen = false

    var player: Contender { contenders[me] }
    var mode: Mode { config.mode }

    init(_ config: MatchConfig, map: WorldMap? = nil) {
        self.config = config
        rng = RNG(config.seed)
        self.map = map ?? (config.mode == .range ? Maps.range() : Maps.marlowPoint())
        self.map.world.dynamic = []
        switch config.mode {
        case .royaleSolo, .royaleSquads: setupRoyale()
        case .brawl: setupBrawl()
        case .range: setupRange()
        case .callShot: setupCall()
        }
        if config.mode != .callShot { me = config.seat }
    }

    func newID() -> Int { nextID += 1; return nextID }
    func emit(_ e: SimEvent) { events.append(e) }
    func say(_ who: String, _ text: String, force: Bool = false) {
        guard force || captionCooldown <= 0 else { return }
        captionCooldown = 6
        emit(.caption(who, text))
    }

    // MARK: Setup

    private func addContenders(_ n: Int, team: (Int) -> Int) {
        var names = Lines.names
        for i in 0..<n {
            let isP = i == 0
            let c = Contender(id: i, name: isP ? config.playerName : names.remove(at: rng.int(names.count)), team: team(i), isPlayer: isP && !config.playerIsBot)
            if !isP || config.playerIsBot {
                let s = config.difficulty.skill
                c.bot = BotBrain(skill: rng.f(s.0, s.1), seed: rng.next())
            }
            contenders.append(c)
        }
    }

    private func setupRoyale() {
        let squads = config.mode == .royaleSquads
        addContenders(config.contenders) { squads ? $0 / 4 : $0 }
        // Floor loot
        for s in map.loot where rng.chance(0.88) { spawnLoot(at: s.pos, quality: s.quality) }
        for c in map.chests { chests.append(Chest(id: newID(), pos: c, kind: .toy)) }
        let a = rng.f(0, 2 * .pi), side = V3(cos(a), 0, sin(a)), off = V3(-side.z, 0, side.x) * rng.f(-30, 30)
        barge = (off - side * 150 + V3(0, 75, 0), off + side * 150 + V3(0, 75, 0), 0)
        for c in contenders {
            c.reserve[Family.dart.rawValue] = 24
            c.life = .aboard; c.pos = barge.from; c.prevPos = c.pos
            c.yaw = yawPitch(side).yaw; c.pitch = -0.25
        }
        lottery = Lottery(teams: contenders.last!.team + 1, seed: rng.next())
        soak.timer = Soak.plan[0].wait + 10
        chooseNextSoak()
        say("Bea", rng.pick(Lines.opening), force: true)
    }

    static let arenas: [(name: String, center: V3, radius: Float)] = [
        ("Cul-de-Sac", V3(-94, 0, -80), 46), ("Old Town", V3(0, 0, 0), 48), ("Harbor Yard", V3(112, 0, 80), 40), ("Toy Works", V3(108, 0, -32), 38),
    ]
    private func setupBrawl() {
        if config.online {
            for (i, p) in config.players.enumerated() { contenders.append(Contender(id: i, name: p.name, team: i, isPlayer: true)) }
        } else { addContenders(12) { $0 % 2 } }
        var a = Match.arenas[config.arena % Match.arenas.count]
        if config.online { a.radius *= 0.7 }       // two people should not have to go looking for each other
        soak.center = V2(a.center.x, a.center.z); soak.radius = a.radius; soak.nextCenter = soak.center; soak.nextRadius = a.radius
        soak.finished = true; soak.dps = 14
        for s in map.loot where soak.contains(s.pos, margin: 3) && rng.chance(0.5) { spawnLoot(at: s.pos, quality: s.quality) }
        for c in map.chests where soak.contains(c, margin: 3) { chests.append(Chest(id: newID(), pos: c, kind: .toy)) }
        for c in contenders { spawnBrawler(c) }
        say("Lou", config.online ? "One against one, first to ten tags. Keep it friendly." : "First to thirty tags. Keep it friendly. Keep it loud.", force: true)
    }

    func spawnBrawler(_ c: Contender) {
        let ctr = V3(soak.center.x, 0, soak.center.y)
        var best = ctr, bestScore: Float = -1e9
        let side: Float = c.team == 0 ? -1 : 1
        for _ in 0..<14 {
            let a = rng.f(-1.1, 1.1), r = soak.radius * rng.f(0.55, 0.85)
            let p = ctr + V3(side * cos(a) * r, 0, sin(a) * r)
            guard let cell = map.nav.nearestOpen(p, within: 6) else { continue }
            let q = map.nav.point(cell)
            var s = rng.f(0, 6)
            for e in contenders where e.team != c.team && e.isUp && e.id != c.id { s += min(0, flatDistance(e.pos, q) - 24) * 2 }
            if s > bestScore { bestScore = s; best = q }
        }
        c.pos = best; c.prevPos = best; c.vel = .zero; c.life = .active; c.vest = 100; c.padding = 50
        c.yaw = yawPitch(ctr - best).yaw; c.pitch = 0
        let pool = Arsenal.all.filter { $0.weight > 2 }.map(\.id)
        c.hands = [Blaster(0, tier: 1), Blaster(c.isPlayer ? (config.online ? config.players[c.id].loadout : config.loadout) : rng.pick(pool), tier: 1), Blaster(rng.pick(pool), tier: 1)]
        c.active = 1; c.reloading = 0; c.eating = nil; c.switching = 0
        for f in Family.allCases { c.reserve[f.rawValue] = f.ammo.reserveCap }
        c.snacks = [1, 0, 1]; c.gadgets = [0, 0, 0, 0]; c.gadgets[rng.int(4)] = 1
        c.gadget = GadgetKind(rawValue: c.gadgets.firstIndex(of: 1)!)!
        c.damagedBy = [:]; c.knock = .zero; c.slide = 0; c.roll = 0; c.mantle = 0
        c.bot?.reset()
    }

    // MARK: Loot

    func randomBlaster(quality: Int) -> Blaster {
        let pool = Arsenal.all.filter { $0.weight > 0 }
        var r = rng.f(0, pool.reduce(0) { $0 + $1.weight }), pick = pool[0]
        for p in pool { r -= p.weight; if r <= 0 { pick = p; break } }
        let roll = rng.f() + Float(quality) * 0.22
        let tier = roll > 1.22 ? 3 : roll > 0.92 ? 2 : roll > 0.58 ? 1 : 0
        return Blaster(pick.id, tier: tier)
    }
    @discardableResult
    func drop(_ k: PickupKind, at p: V3, spent: Bool = false, expires: Float = .infinity, scatter: Float = 0) -> Int {
        var q = p
        if scatter > 0 {
            let a = rng.f(0, 2 * .pi), r = rng.f(scatter * 0.4, scatter)
            let t = q + V3(cos(a) * r, 0, sin(a) * r)
            if world.clear(q + V3(0, 0.6, 0), t + V3(0, 0.6, 0)) { q = t }
        }
        q.y = max(-1, world.ground(q.x, q.z, maxY: p.y + 0.7).y)
        let id = newID()
        pickups.append(Pickup(id: id, kind: k, pos: q, expires: expires, spent: spent))
        return id
    }
    func spawnLoot(at p: V3, quality: Int) {
        let r = rng.f()
        switch r {
        case ..<0.42:
            let b = randomBlaster(quality: quality)
            drop(.blaster(b), at: p)
            drop(.ammo(b.family, b.family.ammo.pickup * 2), at: p, scatter: 1.1)
        case ..<0.58: drop(.ammo(rng.pick([.dart, .dart, .ball, .disc, .jumbo]), 0), at: p); fixAmmo()
        case ..<0.70: drop(.padding(rng.chance(0.25 + Float(quality) * 0.2) ? 50 : 25), at: p)
        case ..<0.82: drop(.snack(rng.pick([.juice, .juice, .sandwich, .pop])), at: p)
        case ..<0.90: drop(.mod(rng.pick(Mods.each)), at: p)
        default: let g = rng.pick(GadgetKind.allCases); drop(.gadget(g, 1), at: p)
        }
    }
    private func fixAmmo() {
        if case .ammo(let f, 0) = pickups[pickups.count - 1].kind { pickups[pickups.count - 1].kind = .ammo(f, f.ammo.pickup * 2) }
    }
    func openChest(_ i: Int, by c: Contender?) {
        guard !chests[i].opened else { return }
        chests[i].opened = true
        let p = chests[i].pos + V3(0, 0.3, 0), k = chests[i].kind
        emit(.chest(p, k)); c?.stats.chests += 1
        switch k {
        case .toy:
            let b = randomBlaster(quality: 2)
            drop(.blaster(b), at: p, scatter: 1.5); drop(.ammo(b.family, b.family.ammo.pickup * 3), at: p, scatter: 1.7)
            drop(.padding(rng.chance(0.4) ? 50 : 25), at: p, scatter: 1.7)
            drop(rng.chance(0.5) ? .mod(rng.pick(Mods.each)) : .snack(rng.pick(SnackKind.allCases)), at: p, scatter: 1.8)
        case .supply:
            let b = Blaster(rng.chance(0.5) ? rng.pick(Arsenal.specials) : randomBlaster(quality: 3).spec, tier: 3, mods: [.barrel, .grip])
            drop(.blaster(b), at: p, scatter: 1.6); drop(.ammo(b.family, b.family.ammo.reserveCap / 2), at: p, scatter: 1.8)
            drop(.padding(100), at: p, scatter: 1.8); drop(.snack(.sandwich), at: p, scatter: 2); drop(.gadget(rng.pick(GadgetKind.allCases), 2), at: p, scatter: 2)
        case .grail:
            let b = Blaster(rng.pick(Arsenal.grails), tier: 4, mods: [.barrel, .power, .scope])
            drop(.blaster(b), at: p, scatter: 1.4); drop(.ammo(b.family, b.family.ammo.reserveCap / 2), at: p, scatter: 1.8)
            drop(.padding(100), at: p, scatter: 1.8); drop(.snack(.sandwich), at: p, scatter: 1.8)
        }
    }

    // MARK: Step

    func step(player cmd: Command) { step([cmd]) }
    /// One command, or one per seat when two devices play together.
    func step(_ commands: [Command]) {
        inputs = commands
        let dt = Match.dt
        time += dt; tick += 1
        captionCooldown -= dt
        noises.removeAll { time - $0.time > 0.6 }
        if mode == .callShot { stepCall(dt); return }
        if mode.isRoyale { stepBarge(dt) }
        for c in contenders {
            c.prevPos = c.pos
            if c.life == .out {
                if mode == .brawl && !ended { c.respawn -= dt; if c.respawn <= 0 { spawnBrawler(c); emit(.respawned(c.id)) } }
                continue
            }
            let input = c.bot != nil ? c.bot!.think(c, self) : input(c.id)
            stepContender(c, input, dt)
            c.last = input
        }
        stepProjectiles(dt)
        stepForts()
        stepChests(dt)
        if tick % 6 == 0 { collect() }
        if tick % 60 == 0 { pickups.removeAll { $0.expires < time } }
        if mode == .range { stepRange(dt) } else { stepSoak(dt); checkEnd(dt) }
    }

    private func stepBarge(_ dt: Float) {
        barge.t = min(1.2, barge.t + dt / Match.bargeTime)
        stepLottery()
    }
    var bargePos: V3 { barge.from + (barge.to - barge.from) * barge.t }

    private func stepSoak(_ dt: Float) {
        if !soak.finished {
            soak.timer -= dt
            let plan = Soak.plan[soak.stage]
            if soak.shrinking {
                let t = clampf(1 - soak.timer / plan.shrink, 0, 1)
                soak.radius = lerpf(soak.fromRadius, soak.nextRadius, t)
                soak.center = soak.fromCenter + (soak.nextCenter - soak.fromCenter) * t
                if soak.timer <= 0 {
                    soak.shrinking = false
                    if soak.stage + 1 < Soak.plan.count {
                        soak.stage += 1; soak.timer = Soak.plan[soak.stage].wait
                        chooseNextSoak()
                        emit(.soak(stage: soak.stage, shrinking: false))
                    } else { soak.finished = true }
                }
            } else if soak.timer <= 0 {
                soak.shrinking = true; soak.timer = plan.shrink; soak.dps = plan.dps
                soak.fromCenter = soak.center; soak.fromRadius = soak.radius
                emit(.soak(stage: soak.stage, shrinking: true))
                say("Bea", rng.pick(Lines.soak), force: true)
                if soak.stage == 0 { supplyDrop(grail: true) } else if soak.stage < 4 { supplyDrop(grail: false) }
            }
        }
        for c in contenders where c.life == .active || c.life == .downed {
            let out = !soak.contains(c.pos)
            c.soaked = out
            if out { damage(c, by: nil, amount: soak.dps * dt, zone: .vest, at: c.chest, spec: -2, silent: true) }
        }
    }
    private func chooseNextSoak() {
        let plan = Soak.plan[soak.stage]
        soak.nextRadius = plan.radius
        let maxOff = max(0, min(soak.radius - plan.radius, soak.stage == 0 ? 70 : soak.radius * 0.6))
        var best = soak.center
        for _ in 0..<12 {
            let a = rng.f(0, 2 * .pi), r = sqrt(rng.f()) * maxOff, p = soak.center + V2(cos(a), sin(a)) * r
            let cell = map.nav.cell(V3(p.x, 0, p.y))
            if abs(p.x) < 125, p.y > -125, p.y < 108, map.nav.open[cell] { best = p; break }
        }
        soak.nextCenter = best
    }
    private func supplyDrop(grail: Bool) {
        for _ in 0..<20 {
            let a = rng.f(0, 2 * .pi), r = sqrt(rng.f()) * soak.nextRadius * 0.7
            let p = V3(soak.nextCenter.x + cos(a) * r, 0, soak.nextCenter.y + sin(a) * r)
            let c = map.nav.cell(p)
            guard map.nav.open[c], Maps.free(map, p.x, p.z, 1.6) else { continue }
            let q = map.nav.point(c)
            chests.append(Chest(id: newID(), pos: q, kind: grail ? .grail : .supply, fall: 55))
            emit(.supply(q, grail: grail))
            say("Lou", rng.pick(grail ? Lines.grail : Lines.supply), force: true)
            return
        }
    }
    private func stepChests(_ dt: Float) {
        for i in chests.indices where chests[i].fall > 0 { chests[i].fall = max(0, chests[i].fall - 4.5 * dt) }
    }

    /// Tags that win a Brawl.
    var goal: Int { config.online ? 10 : 30 }
    private func checkEnd(_ dt: Float) {
        guard !ended else { return }
        if mode == .brawl {
            timeLeft -= dt
            if scores.max()! >= goal || timeLeft <= 0 {
                ended = true
                winner = scores[0] == scores[1] ? nil : (scores[0] > scores[1] ? 0 : 1)
                emit(.ended)
            }
            return
        }
        // A squad with nobody standing is out.
        if tick % 10 == 0 {
            for c in contenders where c.life == .downed && !contenders.contains(where: { $0.team == c.team && ($0.isUp || $0.life == .aboard) }) {
                tagOut(c, by: c.lastHitBy, spec: -1)
            }
        }
        let teams = Set(contenders.filter { $0.life != .out }.map(\.team))
        if !announcedTen && contenders.filter({ $0.life != .out }).count <= 10 { announcedTen = true; say("Bea", rng.pick(Lines.finalTen), force: true) }
        if teams.count <= 1 {
            ended = true; winner = teams.first ?? contenders.min { $0.placement < $1.placement }?.team
            for c in contenders where c.team == winner { c.placement = 1 }
            say("Bea", rng.pick(Lines.win), force: true)
            emit(.ended)
        }
    }
    var aliveCount: Int { contenders.reduce(0) { $0 + ($1.life != .out ? 1 : 0) } }
    var aliveTeams: Int { Set(contenders.filter { $0.life != .out }.map(\.team)).count }

    // MARK: Damage

    func damage(_ t: Contender, by: Int?, amount: Float, zone: Zone, at p: V3, spec: Int, silent: Bool = false) {
        guard t.life == .active || t.life == .gliding || t.life == .downed, !ended else { return }
        let hadPadding = t.padding > 0
        var a = amount
        if spec != -2 { let s = min(t.padding, a); t.padding -= s; a -= s }   // the Soak ignores padding
        t.vest -= a
        if let by, by != t.id {
            t.lastHitBy = by; t.lastHitTime = time; t.lastHitFrom = contenders[by].pos
            t.damagedBy[by, default: 0] += amount
            contenders[by].stats.damage += amount
        }
        if !silent { emit(.hit(target: t.id, by: by ?? -1, amount: amount, zone: zone, pos: p, padding: hadPadding)) }
        if silent == false { t.eating = nil }
        guard t.vest <= 0 else { return }
        if mode == .range && t.isPlayer { t.vest = 100; return }
        t.vest = 0
        if t.life != .downed && mode == .royaleSquads && contenders.contains(where: { $0.team == t.team && $0.id != t.id && ($0.isUp || $0.life == .aboard) }) {
            t.life = .downed; t.vest = 60; t.downTime = 45; t.reviveProgress = 0; t.vel = .zero; t.eating = nil; t.reloading = 0
            emit(.downed(t.id, by: by))
            if t.isPlayer || contenders[0].team == t.team { say("Lou", rng.pick(Lines.downed)) }
        } else {
            tagOut(t, by: by ?? (time - t.lastHitTime < 12 ? t.lastHitBy : nil), spec: spec)
        }
    }

    func tagOut(_ t: Contender, by: Int?, spec: Int) {
        guard t.life != .out else { return }
        t.life = .out; t.vest = 0
        t.placement = mode.isRoyale ? aliveTeams + (contenders.contains { $0.team == t.team && $0.life != .out } ? 0 : 1) : 0
        t.respawn = 4
        if let by, by != t.id {
            let k = contenders[by]
            k.stats.tags += 1; k.tickets += 1
            if spec >= 0 { k.stats.tagsByBlaster[spec, default: 0] += 1 }
            k.stats.longest = max(k.stats.longest, simd_length(k.pos - t.pos))
            for (h, d) in t.damagedBy where h != by && d > 25 { contenders[h].stats.assists += 1 }
            if mode == .brawl { scores[k.team] += 1 }
            if k.isPlayer, k.stats.tags % 3 == 0 { say("Lou", rng.pick(Lines.streak)) } else if rng.chance(0.2) { say(rng.chance(0.5) ? "Bea" : "Lou", rng.pick(Lines.tag).replacingOccurrences(of: "%A", with: k.name).replacingOccurrences(of: "%B", with: t.name)) }
        }
        emit(.out(t.id, by: by, spec: spec))
        if mode == .range { return }
        // Spill the backpack
        let keep = mode == .brawl ? time + 20 : .infinity
        if mode.isRoyale {
            for b in t.hands.dropFirst() { drop(.blaster(b), at: t.pos, expires: keep, scatter: 1.6) }
            if t.padding > 10 || rng.chance(0.4) { drop(.padding(25), at: t.pos, scatter: 1.6) }
            for s in SnackKind.allCases where t.snacks[s.rawValue] > 0 { drop(.snack(s), at: t.pos, scatter: 1.8) }
            for g in GadgetKind.allCases where t.gadgets[g.rawValue] > 0 { drop(.gadget(g, t.gadgets[g.rawValue]), at: t.pos, scatter: 1.8) }
        }
        for f in Family.allCases where t.reserve[f.rawValue] > 0 {
            drop(.ammo(f, mode == .brawl ? min(t.reserve[f.rawValue], f.ammo.pickup) : t.reserve[f.rawValue]), at: t.pos, expires: keep, scatter: 1.4)
            if mode == .brawl { break }
        }
    }

    // MARK: Projectiles

    func spawnProjectile(_ p: Projectile) { if projectiles.count < 260 { projectiles.append(p) } }

    private func stepProjectiles(_ dt: Float) {
        var spawned: [Projectile] = []
        for i in projectiles.indices {
            var p = projectiles[i]
            p.prev = p.pos
            p.age += dt
            if p.age > p.life { p.spent = true; if p.gadget != nil { gadgetPop(p) }; projectiles[i] = p; continue }
            Ballistics.step(pos: &p.pos, vel: &p.vel, family: p.family, curve: p.curve, dt: dt)
            if p.splits && p.age > 0.22 {
                p.splits = false
                for s in [-1, 1] as [Float] {
                    var q = p
                    let a = s * 0.07, c = cos(a), sn = sin(a)
                    q.id = newID(); q.vel = V3(p.vel.x * c - p.vel.z * sn, p.vel.y, p.vel.x * sn + p.vel.z * c)
                    q.damage *= 0.7
                    spawned.append(q)
                }
            }
            // Contenders first, then the world, whichever is nearer along the segment
            let r = p.family.ammo.radius
            var wall = world.raycast(p.prev, p.pos, radius: min(r, 0.05))
            let limit = wall?.t ?? 1
            let mid = (p.prev + p.pos) * 0.5
            var bestT = limit + 0.0001, victim: Contender?, zone = Zone.vest
            for c in contenders where c.life == .active || c.life == .gliding || c.life == .downed {
                if c.team == p.team || c.id == p.owner { continue }
                let d = c.pos - mid
                if d.x * d.x + d.z * d.z > 4 || abs(d.y) > 3.2 { continue }
                let h = c.height
                let head = segmentDistance(p.prev, p.pos, c.pos + V3(0, h - 0.16, 0), c.pos + V3(0, h - 0.08, 0))
                if head.dist < 0.19 + r && head.t <= bestT { bestT = head.t; victim = c; zone = .beacon; continue }
                let torso = segmentDistance(p.prev, p.pos, c.pos + V3(0, h * 0.5, 0), c.pos + V3(0, h * 0.78, 0))
                if torso.dist < 0.33 + r && torso.t <= bestT { bestT = torso.t; victim = c; zone = .vest; continue }
                let legs = segmentDistance(p.prev, p.pos, c.pos + V3(0, 0.1, 0), c.pos + V3(0, h * 0.5, 0))
                if legs.dist < 0.24 + r && legs.t <= bestT { bestT = legs.t; victim = c; zone = .limb }
            }
            if mode == .range, hitTarget(&p) { projectiles[i] = p; continue }
            if let v = victim {
                let at = p.prev + (p.pos - p.prev) * bestT
                p.pos = at; p.spent = true
                if p.gadget == .burst || p.family == .rocket { explode(p) }
                else {
                    let k: Float = zone == .beacon ? 1.6 : zone == .limb ? 0.75 : 1
                    let falloff = clampf(simd_length(p.vel) / (p.family.ammo.speed * 0.9), 0.65, 1)
                    register(p, zone)
                    damage(v, by: p.owner >= 0 ? p.owner : nil, amount: p.damage * k * falloff, zone: zone, at: at, spec: p.spec)
                    if p.gadget == .sock { v.knock += safeNormalize(flat(p.vel)) * 5 }
                    landAmmo(p, near: v.pos)
                }
            } else if let w = wall {
                if Ballistics.bounce(&p, w) {
                    emit(.bounce(p.pos, p.family))
                } else {
                    p.pos = w.point; p.spent = true
                    if p.gadget == .burst || p.family == .rocket { explode(p) }
                    else {
                        emit(.impact(w.point, w.normal, p.family, w.surface))
                        hitFort(at: w.point, amount: p.damage)
                        landAmmo(p, near: w.point + w.normal * 0.3)
                    }
                }
                wall = nil
            } else {
                for c in contenders where c.isPlayer && c.id != p.owner && c.life == .active {
                    let e = c.eye, before = simd_length_squared(p.prev - e), after = simd_length_squared(p.pos - e)
                    if after < 3.5, after < before, simd_dot(p.vel, e - p.prev) > 0, p.age > p.hitGrace { p.hitGrace = 99; emit(.nearMiss(c.id, p.pos)) }
                }
            }
            projectiles[i] = p
        }
        projectiles.removeAll { $0.spent }
        projectiles.append(contentsOf: spawned)
    }
    private func register(_ p: Projectile, _ z: Zone) {
        guard p.owner >= 0 else { return }
        let o = contenders[p.owner]
        o.stats.hits += 1
        if z == .beacon { o.stats.beaconHits += 1 }
        if p.family == .ball, p.spec >= 0, p.bounces < Family.ball.ammo.bounces + Arsenal.all[p.spec].bounceBonus { o.stats.bankTags += 1 }
    }
    /// Fired foam becomes pickup ammo, merged into piles and capped.
    private func landAmmo(_ p: Projectile, near q: V3) {
        guard p.gadget == nil, p.owner >= 0, p.family != .rocket, mode != .range || p.owner == 0 else { return }
        for i in pickups.indices where pickups[i].spent {
            if case .ammo(let f, let n) = pickups[i].kind, f == p.family, simd_length_squared(pickups[i].pos - q) < 2.2 {
                pickups[i].kind = .ammo(f, min(n + 1, 30)); pickups[i].expires = time + 45
                return
            }
        }
        drop(.ammo(p.family, 1), at: q, spent: true, expires: time + 45)
        let spent = pickups.reduce(0) { $0 + ($1.spent ? 1 : 0) }
        if spent > 150, let i = pickups.firstIndex(where: { $0.spent }) { pickups.remove(at: i) }
    }
    private func gadgetPop(_ p: Projectile) { if p.gadget == .burst { explode(p) } }

    func explode(_ p: Projectile) {
        let radius: Float = p.family == .rocket ? 4.8 : 4.0
        emit(.burst(p.pos, p.gadget))
        hitFort(at: p.pos, amount: 80, radius: radius)
        for c in contenders where c.life == .active || c.life == .downed || c.life == .gliding {
            if c.team == p.team && c.id != p.owner { continue }
            let d = simd_length(c.chest - p.pos)
            guard d < radius, world.clear(p.pos + V3(0, 0.25, 0), c.chest) else { continue }
            let k = 1 - 0.6 * d / radius, push = safeNormalize(flat(c.pos - p.pos), V3(0, 0, 1))
            c.knock += push * 9 * k
            c.vel.y = max(c.vel.y, 5 * k); c.onGround = false
            if c.id == p.owner { continue }          // boosting yourself is encouraged
            register(p, .vest)
            damage(c, by: p.owner, amount: p.damage * k, zone: .vest, at: c.chest, spec: p.spec)
        }
        if p.gadget == .burst {
            for i in 0..<10 {
                let a = Float(i) * 0.628 + rng.f(0, 0.4)
                spawnProjectile(Projectile(id: newID(), owner: p.owner, team: p.team, family: .ball, spec: -1, pos: p.pos + V3(0, 0.3, 0), prev: p.pos,
                                           vel: V3(cos(a) * 13, rng.f(2, 6), sin(a) * 13), damage: 12, bounces: 1, life: 1.4, origin: p.pos))
            }
        }
    }

    private func hitFort(at p: V3, amount: Float, radius: Float = 0.6) {
        for i in forts.indices where simd_length(forts[i].pos + V3(0, 0.8, 0) - p) < radius + 1.6 { forts[i].health -= amount }
    }
    private func stepForts() {
        guard !forts.isEmpty else { return }
        forts.removeAll { $0.health <= 0 || $0.expires < time }
        world.dynamic = forts.map { f in
            let h = 1.9 * clampf((time - f.born) / 0.8, 0.1, 1), w: Float = 1.6, d: Float = 0.3
            let e = f.alongX ? V3(w, 0, d) : V3(d, 0, w)
            return Collider(lo: f.pos - e, hi: f.pos + e + V3(0, h, 0), surface: .plastic)
        }
    }
}
