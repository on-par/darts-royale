import Foundation
import Combine

struct Settings: Codable, Equatable {
    var look = LookSettings()
    var volume: Float = 0.9, music: Float = 0.5
    var quality = Quality.high
    var firstPerson = false
    var gyro = false, autoFire = false, leftHanded = false
    var buttonScale: Float = 1
    var haptics = true, subtitles = true, voice = false, reduceMotion = false, soundCues = true
    var difficulty = Difficulty.rookie
    var fps60 = true
    var aimLine: AimLine? = nil          // optional so older saves still load
    var motionBlur: Bool? = nil
    var blur: Bool { get { motionBlur ?? true } set { motionBlur = newValue } }
}

struct ProfileData: Codable {
    var name = "Contender"
    var xp = 0, matches = 0, wins = 0, tags = 0, bestDrill = 0
    var longest: Float = 0
    var paint = Paint(), outfit = Outfit()
    var mastery: [Int: Int] = [:]
    var loadout = 6
    var seenIntro = false
    var settings = Settings()
}

/// Local-only profile. Nothing leaves the device.
final class Profile: ObservableObject {
    static let shared = Profile()
    private let key = "profile.v1"
    @Published var data: ProfileData { didSet { save() } }
    init() {
        if let d = UserDefaults.standard.data(forKey: key), let p = try? JSONDecoder().decode(ProfileData.self, from: d) { data = p; if p.outfit.person == nil { data.outfit = Outfit() } } else { data = ProfileData() }
    }
    private func save() { if let d = try? JSONEncoder().encode(data) { UserDefaults.standard.set(d, forKey: key) } }

    static func need(_ level: Int) -> Int { 400 + level * 150 }
    static func level(_ xp: Int) -> (level: Int, into: Int, need: Int) {
        var l = 1, x = xp
        while x >= need(l) { x -= need(l); l += 1 }
        return (l, x, need(l))
    }
    var level: Int { Self.level(data.xp).level }

    // Everything here is earned by playing. Nothing affects a match.
    static let patternLevels = [1, 2, 3, 5, 7, 10], finishLevels = [1, 1, 4, 8]
    static let outfitLevels = [1, 1, 1, 1, 2, 3, 5, 7]
    static let names = ["Contender", "Salty Pretzel", "Captain Flip-Flop", "Snack Commander", "Beach Umbrella", "Foam Whisperer", "Seagull's Rival", "Tilted Windmill", "Quiet Sock", "Lucky Mailbox", "Porch Champion", "Deckchair"]

    struct Reward { var lines: [(String, Int)]; var total: Int; var before: Int; var after: Int; var unlocks: [String] }
    func award(_ m: Match) -> Reward {
        let s = m.owner.stats
        let won = m.winner == m.owner.team
        var lines: [(String, Int)] = []
        if m.mode.isRoyale {
            let p = max(1, m.player.placement), n = m.mode == .royaleSquads ? 6 : m.contenders.count
            lines.append(("Placed #\(p)", Int(300 * Float(n - p + 1) / Float(n))))
            if p == 1 { lines.append(("Last one dry", 300)) }
        } else if m.mode == .brawl { lines.append((won ? "Brawl won" : "Brawl played", won ? 260 : 120)) }
        if let g = m.call {
            // Only the owner of this profile earns; everyone else is a guest
            lines.append((won ? "Called it" : "Good sport", won ? 220 : 100))
            if g.seats[m.seat].made > 0 { lines.append(("\(g.seats[m.seat].made) trick shots", g.seats[m.seat].made * 15)) }
        }
        if m.call == nil && s.tags > 0 { lines.append(("\(s.tags) tags", s.tags * 40)) }
        if s.assists > 0 { lines.append(("\(s.assists) assists", s.assists * 20)) }
        if s.revives > 0 { lines.append(("\(s.revives) high-fives", s.revives * 40)) }
        if s.bankTags > 0 { lines.append(("\(s.bankTags) bank shots", s.bankTags * 15)) }
        if s.scavenged > 0 { lines.append(("\(s.scavenged) foam scavenged", min(80, s.scavenged))) }
        let total = lines.reduce(0) { $0 + $1.1 }, before = level
        var d = data
        d.xp += total; d.matches += 1; d.tags += s.tags; d.longest = max(d.longest, s.longest)
        if m.mode.isRoyale && m.player.placement == 1 || (m.mode == .brawl || m.mode == .callShot) && won { d.wins += 1 }
        for (b, n) in s.tagsByBlaster { d.mastery[b, default: 0] += n }
        data = d
        let after = level
        var un: [String] = []
        if after > before {
            for (i, l) in Self.patternLevels.enumerated() where l > before && l <= after { un.append("\(Paint.patterns[i]) wrap") }
            for (i, l) in Self.finishLevels.enumerated() where l > before && l <= after { un.append("\(Paint.finishes[i]) finish") }
            for (i, l) in Self.outfitLevels.enumerated() where l > before && l <= after { un.append("\(Outfit.kitNames[i]) outfit") }
        }
        return Reward(lines: lines, total: total, before: before, after: after, unlocks: un)
    }
}
