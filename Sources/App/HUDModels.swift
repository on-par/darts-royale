import Foundation
import simd

// What the HUD shows, copied off the simulation. No views here: the browser version draws the same models its own way.

/// What the Call Your Shot screens need to know, copied off the simulation each frame.
struct HUDCall: Equatable {
    struct Seat: Equatable { var name: String, letters: Int, up: Bool, caller: Bool, bot: Bool }
    var seats: [Seat], word: String
    var phase: CallShot.Phase, title: String, line: String, problem: String?
    var steps: [String] = [], done = 0
    var time: Float, bend: Float?, blaster: String, mine: Bool, passTo: String?, passWhy = ""
    var verdict: String?, made = false, planted: Bool, watch = false
    var twist: String?, rule = "", icon = ""

    init(_ m: Match) {
        let g = m.call!, me = m.player, y = g.yard
        word = g.rules.word; phase = g.phase; time = g.timer; blaster = me.blaster.info.name; mine = m.yours; made = g.made
        seats = g.seats.enumerated().map { Seat(name: $1.name, letters: $1.letters, up: $0 == g.up, caller: $0 == g.caller, bot: $1.bot) }
        planted = g.phase == .attempt || me.aiming
        bend = me.blaster.family == .disc && (g.phase == .plan || g.phase == .attempt) ? me.bend : nil
        if let t = g.twist {
            twist = t.name; rule = t.rule
            let right = simd_dot(y.wind, rightOf(yaw: y.yaw)) > 0
            icon = ["arrow.triangle.turn.up.right.diamond.fill", right ? "arrow.right" : "arrow.left", "2.circle.fill", "circle.hexagongrid.fill", "ruler.fill", "eye.slash.fill"][t.rawValue]
        }
        let who = seats[g.up].name, setting = g.up == g.caller
        switch g.phase {
        case .plan: title = mine ? "Your call" : "\(who) is planning"
        case .over: title = "Game over"
        case .pass where setting: title = "\(who)'s call"
        default: title = mine ? (setting ? "Now make it" : g.secondTry ? "Second try" : "Match it") : "\(who) \(setting ? "goes for it" : "has to match")"
        }
        if let k = g.call {
            line = y.sentence(k.route); steps = k.route.steps.map(y.words) + [y.targets[k.route.target].verb]; if k.route.bend { steps.insert("bend it", at: 0) }
            done = g.phase == .flight || g.phase == .verdict ? (k.route.bend && g.flown.bend ? 1 : 0) + g.flown.matched(k.route) : 0
            if g.phase == .verdict && g.made { done = steps.count }
        } else if mine, let t = g.preview, t.route.target >= 0 { line = y.sentence(t.route) } else { line = mine ? "Walk around, then line one up" : "Looking for something nasty…" }
        watch = mine && g.glimpse > 0
        problem = g.phase == .plan && mine ? g.problem : nil
        if g.phase == .pass { passTo = who; passWhy = setting ? "It's your call." : "Match this: " + line }
        if g.phase == .verdict { verdict = g.why }
    }
}

/// What the player sees of the tumbler while the barge is overhead.
struct HUDDrop {
    struct Ball: Identifiable, Equatable { var id: Int, number: Int, name: String, mine: Bool }
    var recent: [Ball] = []        // newest first
    var mine = 0, inBag = 0, aboard = 0
    var fuse: Float = 0            // seconds until our cannon goes, 0 when not called
    var canThrow = false, squad = false
    var route: Float = 0

    init?(_ m: Match) {
        guard m.mode.isRoyale, m.player.life == .aboard else { return nil }
        let l = m.lottery, me = m.player.team
        recent = l.called.enumerated().suffix(5).reversed().map { Ball(id: $0.offset, number: $0.element.ball.number, name: m.crewName($0.element.ball.team), mine: $0.element.ball.team == me) }
        mine = l.balls[me].number; inBag = l.bag.count; aboard = m.contenders.reduce(0) { $0 + ($1.life == .aboard ? 1 : 0) }
        fuse = l.fuse.map { max(0.01, $0.ends - m.time) } ?? 0
        canThrow = m.canThrowBack; squad = m.mode == .royaleSquads; route = clampf(m.barge.t, 0, 1)
    }
}

/// How a match went, and what it earned.
struct ResultInfo { var title: String, subtitle: String, won: Bool, stats: [(String, String)], reward: Profile.Reward
    var best: String?, bots = true
    init(_ m: Match) {
        let s = (m.mode.isRoyale ? m.player : m.owner).stats, p = m.player.placement
        if let g = m.call {
            won = m.winner == m.seat; title = m.winner.map { g.seats[$0].name + " wins!" } ?? "Shared trophy"; subtitle = g.seats.map { $0.name + "  " + ($0.letters == 0 ? "clean" : String(g.rules.word.prefix($0.letters))) }.joined(separator: "   ·   ")
            let good = g.history.filter(\.made), hard = good.max { $0.route.steps.count < $1.route.steps.count }
            stats = g.seats.map { ($0.name, "\($0.made)/\($0.tries)") } + [("Shots called", "\(g.history.filter { !$0.matching }.count)")]
            best = hard.map { "Shot of the day: " + $0.text }; bots = g.seats.contains(where: \.bot)
            reward = Profile.shared.award(m); return
        }
        if m.mode == .brawl { let t = m.owner.team; won = m.winner == t; title = m.winner == nil ? "Dead heat" : won ? "Brawl won!" : m.config.online ? "\(m.contenders[1 - t].name) wins!" : "Good game"; subtitle = "\(m.scores[t]) – \(m.scores[1 - t])"; bots = !m.config.online }
        else { won = p == 1; title = won ? "Last one dry!" : "Tagged out"; subtitle = "Placed #\(p) of \(m.mode == .royaleSquads ? "6 squads" : "\(m.contenders.count)")" }
        stats = [("Tags", "\(s.tags)"), ("Assists", "\(s.assists)"), ("Points dealt", "\(Int(s.damage))"), ("Accuracy", s.shots > 0 ? "\(min(100, s.hits * 100 / s.shots))%" : "–"), ("Beacon hits", "\(s.beaconHits)"), ("Longest tag", s.longest > 0 ? "\(Int(s.longest)) m" : "–"), ("Bank shots", "\(s.bankTags)"), ("Foam scavenged", "\(s.scavenged)")]
        reward = Profile.shared.award(m)
    }
}
