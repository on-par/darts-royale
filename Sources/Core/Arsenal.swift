import Foundation
import simd

// Data tables for docs/02-blasters-and-ammo.md. Tune here; nothing else hard-codes a stat.

enum Family: Int, CaseIterable, Codable {
    case dart, jumbo, ball, disc, rocket
    var name: String { ["Darts", "Jumbo darts", "Balls", "Discs", "Rockets"][rawValue] }
    var ammo: AmmoSpec { AmmoSpec.table[rawValue] }
}

struct AmmoSpec {
    var speed: Float, gravity: Float, drag: Float, radius: Float
    var bounces: Int, life: Float, reserveCap: Int, pickup: Int
    static let table: [AmmoSpec] = [
        AmmoSpec(speed: 31, gravity: 3.2, drag: 0.0075, radius: 0.05, bounces: 0, life: 4, reserveCap: 120, pickup: 14),
        AmmoSpec(speed: 23, gravity: 6.5, drag: 0.0060, radius: 0.10, bounces: 0, life: 5, reserveCap: 16, pickup: 4),
        AmmoSpec(speed: 41, gravity: 8.5, drag: 0.0130, radius: 0.06, bounces: 2, life: 4, reserveCap: 120, pickup: 16),
        AmmoSpec(speed: 19, gravity: 0.7, drag: 0.0040, radius: 0.10, bounces: 1, life: 4.5, reserveCap: 50, pickup: 8),
        AmmoSpec(speed: 16, gravity: 5.0, drag: 0.0020, radius: 0.16, bounces: 0, life: 6, reserveCap: 5, pickup: 1),
    ]
}

enum Mechanism: Int { case springer, flywheel, airTank, bow
    var name: String { ["Springer", "Flywheel", "Air tank", "String"][rawValue] }
}

/// Drives the procedural model.
enum Shape: Int { case pistol, revolver, rifle, long, drum, wide, cannon, hopper, minigun, discPistol, discRifle, launcher, bow, gatling
    /// Barrels that turn as a bundle: held low, and the bundle spins about the bore.
    var rotary: Bool { self == .minigun || self == .gatling }
}

struct BlasterSpec {
    var id: Int
    var key: String, name: String, blurb: String
    var family: Family, mech: Mechanism, shape: Shape
    var damage: Float, mag: Int
    var cycle: Float          // seconds between shots (springers: the prime)
    var auto = false
    var reload: Float
    var charge: Float = 0     // flywheel rev or tank pump time
    var spread: Float         // degrees
    var pellets = 1
    var speed: Float = 1
    var noise: Float          // metres at which bots hear it
    var zoom: Float = 1.35
    var weight: Float         // floor loot weight; 0 = special only
    var bounceBonus = 0
    var splits = false
}

enum Arsenal {
    static let all: [BlasterSpec] = {
        var a: [BlasterSpec] = [
            // Darts
            BlasterSpec(id: 0, key: "popper", name: "Pocket Popper", blurb: "Everyone's fallback. One spring, no fuss.", family: .dart, mech: .springer, shape: .pistol, damage: 22, mag: 10, cycle: 0.34, reload: 1.2, spread: 0.7, noise: 22, weight: 3),
            BlasterSpec(id: 0, key: "ferris", name: "Ferris Six", blurb: "Six-dart cylinder that turns like the big wheel.", family: .dart, mech: .springer, shape: .revolver, damage: 27, mag: 6, cycle: 0.46, reload: 1.9, spread: 0.6, speed: 1.08, noise: 26, weight: 7),
            BlasterSpec(id: 0, key: "pump", name: "Boardwalk Pump", blurb: "Quickest springer in town once you learn the snap.", family: .dart, mech: .springer, shape: .rifle, damage: 34, mag: 8, cycle: 0.62, reload: 2.3, spread: 0.5, speed: 1.15, noise: 26, weight: 8),
            BlasterSpec(id: 0, key: "lever", name: "Longhorn Lever", blurb: "Clack, thwap, clack, thwap.", family: .dart, mech: .springer, shape: .rifle, damage: 40, mag: 7, cycle: 0.78, reload: 2.4, spread: 0.3, speed: 1.28, noise: 28, zoom: 1.6, weight: 7),
            BlasterSpec(id: 0, key: "bolt", name: "Lighthouse Bolt", blurb: "Flattest dart in the game. They can still see it coming.", family: .dart, mech: .springer, shape: .long, damage: 78, mag: 5, cycle: 1.35, reload: 2.8, spread: 0.08, speed: 1.75, noise: 34, zoom: 3.0, weight: 5),
            BlasterSpec(id: 0, key: "buzz", name: "Buzz Button", blurb: "Pocket flywheels. Rev, then tap.", family: .dart, mech: .flywheel, shape: .pistol, damage: 16, mag: 12, cycle: 0.15, reload: 1.5, charge: 0.22, spread: 1.1, noise: 34, weight: 7),
            BlasterSpec(id: 0, key: "carbine", name: "Whirligig", blurb: "Full-auto all-rounder with a tell-tale whine.", family: .dart, mech: .flywheel, shape: .rifle, damage: 13, mag: 25, cycle: 0.105, auto: true, reload: 2.0, charge: 0.35, spread: 1.3, noise: 42, weight: 9),
            BlasterSpec(id: 0, key: "drum", name: "Carousel", blurb: "Forty-five darts and a long wind-up.", family: .dart, mech: .flywheel, shape: .drum, damage: 13, mag: 45, cycle: 0.095, auto: true, reload: 3.4, charge: 0.8, spread: 2.0, noise: 50, weight: 5),
            BlasterSpec(id: 0, key: "triple", name: "Triple Scoop", blurb: "Three darts, one hammer, short argument.", family: .dart, mech: .springer, shape: .wide, damage: 25, mag: 5, cycle: 0.82, reload: 2.4, spread: 3.2, pellets: 3, speed: 0.98, noise: 30, weight: 7),
            // Jumbo
            BlasterSpec(id: 0, key: "dip", name: "Double Dip", blurb: "Two barrels, two very big darts.", family: .jumbo, mech: .springer, shape: .wide, damage: 62, mag: 2, cycle: 0.5, reload: 2.2, spread: 0.9, noise: 38, weight: 5),
            BlasterSpec(id: 0, key: "foghorn", name: "Foghorn", blurb: "Pump it up, then warn the harbour.", family: .jumbo, mech: .airTank, shape: .cannon, damage: 92, mag: 1, cycle: 0.3, reload: 1.5, charge: 1.1, spread: 0.3, speed: 1.35, noise: 52, weight: 4),
            // Balls
            BlasterSpec(id: 0, key: "gumball", name: "Gumball", blurb: "Bank it off the wall. Act surprised.", family: .ball, mech: .springer, shape: .pistol, damage: 23, mag: 10, cycle: 0.36, reload: 1.6, spread: 0.8, noise: 24, weight: 7),
            BlasterSpec(id: 0, key: "popcorn", name: "Popcorn Hopper", blurb: "Gravity-fed. Top it off whenever you like.", family: .ball, mech: .flywheel, shape: .hopper, damage: 13, mag: 32, cycle: 0.12, auto: true, reload: 1.4, charge: 0.4, spread: 1.7, noise: 42, weight: 7),
            BlasterSpec(id: 0, key: "cloudburst", name: "Cloudburst", blurb: "A belt-driven argument winner. Bring friends.", family: .ball, mech: .flywheel, shape: .minigun, damage: 11, mag: 90, cycle: 0.066, auto: true, reload: 4.2, charge: 1.2, spread: 2.6, noise: 60, weight: 2),
            // Discs
            BlasterSpec(id: 0, key: "skimmer", name: "Skimmer", blurb: "Strafe as you fire to bend it.", family: .disc, mech: .springer, shape: .discPistol, damage: 29, mag: 6, cycle: 0.45, reload: 1.6, spread: 0.4, noise: 22, weight: 6),
            BlasterSpec(id: 0, key: "gull", name: "Seagull Repeater", blurb: "Discs around both sides of the same tree.", family: .disc, mech: .flywheel, shape: .discRifle, damage: 24, mag: 12, cycle: 0.24, auto: true, reload: 2.2, charge: 0.4, spread: 0.9, speed: 1.1, noise: 36, weight: 6),
            BlasterSpec(id: 0, key: "skipjack", name: "Skipjack", blurb: "Skips off the ground, under the cart, into the shins.", family: .disc, mech: .springer, shape: .discRifle, damage: 44, mag: 5, cycle: 0.8, reload: 2.2, spread: 0.2, speed: 1.35, noise: 26, weight: 5, bounceBonus: 3),
            // Specials
            BlasterSpec(id: 0, key: "float", name: "Parade Float", blurb: "One foam rocket. One moment of quiet afterwards.", family: .rocket, mech: .airTank, shape: .launcher, damage: 95, mag: 1, cycle: 0.4, reload: 2.4, charge: 0.8, spread: 0.3, speed: 1.4, noise: 60, weight: 0),
            BlasterSpec(id: 0, key: "harp", name: "Harbor Harp", blurb: "Draw, hold, breathe, loose. Not a sound.", family: .jumbo, mech: .bow, shape: .bow, damage: 88, mag: 1, cycle: 0.15, reload: 0.8, charge: 0.75, spread: 0.1, speed: 1.7, noise: 8, zoom: 1.8, weight: 0),
            // Grails
            BlasterSpec(id: 0, key: "firework", name: "The Founder's Firework", blurb: "Every dart becomes three. Nobody knows how.", family: .dart, mech: .springer, shape: .rifle, damage: 34, mag: 10, cycle: 0.4, reload: 1.9, spread: 0.2, speed: 1.35, noise: 30, zoom: 1.6, weight: 0, splits: true),
            BlasterSpec(id: 0, key: "superball", name: "Superball '06", blurb: "Five bounces. Do the geometry.", family: .ball, mech: .flywheel, shape: .hopper, damage: 19, mag: 40, cycle: 0.11, auto: true, reload: 1.5, charge: 0.15, spread: 0.9, speed: 1.1, noise: 42, weight: 0, bounceBonus: 3),
            // Later arrivals go last: saves and loadouts remember a blaster by its place in this list.
            BlasterSpec(id: 0, key: "corkscrew", name: "Corkscrew", blurb: "Six barrels, seventy-two darts, one long belt. Hold on to your hat.", family: .dart, mech: .flywheel, shape: .gatling, damage: 12, mag: 72, cycle: 0.075, auto: true, reload: 4.0, charge: 1.1, spread: 2.4, noise: 60, weight: 2),
        ]
        for i in a.indices { a[i].id = i }
        return a
    }()
    static func index(_ key: String) -> Int { all.firstIndex { $0.key == key }! }
    static let grails = [index("firework"), index("superball")]
    static let specials = [index("float"), index("harp")]
}

struct Mods: OptionSet, Hashable {
    let rawValue: Int
    static let barrel = Mods(rawValue: 1), scope = Mods(rawValue: 2), feed = Mods(rawValue: 4)
    static let power = Mods(rawValue: 8), grip = Mods(rawValue: 16)
    static let each: [Mods] = [.barrel, .scope, .feed, .power, .grip]
    var count: Int { rawValue.nonzeroBitCount }
    var name: String {
        switch self {
        case .barrel: return "Long barrel"
        case .scope: return "Arc scope"
        case .feed: return "Extended feed"
        case .power: return "Hot spring & motor"
        case .grip: return "Quick grip"
        default: return "Mod"
        }
    }
    var symbol: String {
        switch self {
        case .barrel: return "arrow.right.to.line"
        case .scope: return "scope"
        case .feed: return "square.stack.3d.up.fill"
        case .power: return "bolt.fill"
        default: return "hand.raised.fill"
        }
    }
}

enum Tier {
    static let names = ["Stock", "Tuned", "Modded", "Overhauled", "Grail"]
    static let slots = [0, 1, 2, 5, 5]
}

/// A blaster in someone's hands, with its live mechanism state.
struct Blaster {
    var spec: Int
    var tier: Int
    var mods: Mods = []
    var mag: Int = 0
    var charge: Float = 0      // rev 0...1 or tank pressure 0...1
    var cooldown: Float = 0
    var needsPrime = false

    init(_ spec: Int, tier: Int = 0, mods: Mods = [], loaded: Bool = true) {
        self.spec = spec; self.tier = tier; self.mods = mods
        if loaded { mag = magSize }
    }
    var info: BlasterSpec { Arsenal.all[spec] }
    var family: Family { info.family }
    var magSize: Int {
        let b = info.mag
        return mods.contains(.feed) ? max(b + 1, Int((Float(b) * 1.4).rounded())) : b
    }
    var damage: Float { info.damage * (1 + 0.05 * Float(min(tier, 3))) }
    var speed: Float {
        info.family.ammo.speed * info.speed * (1 + 0.03 * Float(min(tier, 3)))
            * (mods.contains(.barrel) ? 1.1 : 1) * (mods.contains(.power) ? 1.12 : 1)
    }
    var cycle: Float {
        var c = info.cycle
        if info.mech == .springer { c *= (mods.contains(.power) ? 1.1 : 1) * (mods.contains(.grip) ? 0.82 : 1) }
        return c
    }
    var chargeTime: Float { info.charge * (mods.contains(.power) ? 1.15 : 1) * (mods.contains(.grip) ? 0.85 : 1) }
    var reload: Float { info.reload * (mods.contains(.grip) ? 0.85 : 1) * (1 - 0.04 * Float(min(tier, 3))) }
    var spread: Float { info.spread * (mods.contains(.barrel) ? 0.75 : 1) }
    var zoom: Float { info.zoom * (mods.contains(.scope) ? 1.5 : 1) }
    var freeSlots: Int { Tier.slots[tier] - mods.count }
    /// Used by bots and by auto-pickup to compare blasters.
    var score: Float {
        let s = info
        let cyc = s.mech == .airTank || s.mech == .bow ? s.reload + s.charge : s.cycle
        let sidearm: Float = s.id == 0 ? 0.75 : 1        // it hits as hard as some finds, but nobody should put a find down for it
        return min(170, s.damage * Float(s.pellets) / cyc) * sidearm * (1 + 0.14 * Float(tier)) + (tier == 4 ? 80 : 0) + (s.weight == 0 ? 40 : 0)
    }
}

enum GadgetKind: Int, CaseIterable, Codable {
    case burst, sock, fort, vacuum
    var name: String { ["Burst ball", "Sock bomb", "Pop-up fort", "Dart vacuum"][rawValue] }
    var symbol: String { ["burst.fill", "tornado", "shield.lefthalf.filled", "wind"][rawValue] }
    var stack: Int { [3, 3, 2, 2][rawValue] }
}

enum SnackKind: Int, CaseIterable {
    case juice, sandwich, pop
    var name: String { ["Juice box", "Sandwich", "Ice pop"][rawValue] }
    var time: Float { [1.1, 3.0, 0.7][rawValue] }
    var heal: Float { [25, 75, 40][rawValue] }
    var cap: Int { [4, 2, 3][rawValue] }
}
