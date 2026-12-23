import Foundation
import simd

/// One tick of intent. The player's touch or controller input and every bot produce the same thing.
struct Command {
    var move = V2.zero        // x right, y forward, length <= 1
    var yaw: Float = 0
    var pitch: Float = 0
    var aimPoint: V3?         // where the crosshair lands; third person needs it to cancel parallax
    var fire = false, aim = false, sprint = false, crouch = false, jump = false
    var roll = false, reload = false, swap = false, interact = false
    var gadget = false, nextGadget = false, snack = false, melee = false
    var select: Int?
}

enum Life { case aboard, gliding, active, downed, out }
enum Zone { case beacon, vest, limb }

struct Stats: Codable {
    var tags = 0, assists = 0, damage: Float = 0, shots = 0, hits = 0, beaconHits = 0, longest: Float = 0
    var bankTags = 0, snaps = 0, scavenged = 0, revives = 0, chests = 0
    var tagsByBlaster: [Int: Int] = [:]
}

final class Contender {
    let id: Int
    var name: String
    var team: Int
    let isPlayer: Bool
    var life: Life = .active
    var pos = V3.zero, prevPos = V3.zero, vel = V3.zero
    var yaw: Float = 0, pitch: Float = 0
    var onGround = true
    var vest: Float = 100, padding: Float = 0
    var crouching = false, aiming = false, sprinting = false
    var slide: Float = 0, slideDir = V3.zero
    var roll: Float = 0, rollCooldown: Float = 0, rollDir = V3.zero
    var mantle: Float = 0, mantleTo = V3.zero, mantleFrom = V3.zero
    var knock = V3.zero

    var hands: [Blaster] = [Blaster(0)]     // two blasters plus the sidearm in slot 0
    var active = 0
    var switching: Float = 0
    var reloading: Float = 0
    var reserve = [Int](repeating: 0, count: Family.allCases.count)
    var infinite = false
    var snacks = [0, 0, 0]
    var eating: SnackKind?, eatTime: Float = 0
    var slowHeal: Float = 0
    var gadgets = [0, 0, 0, 0]
    var gadget: GadgetKind = .burst
    var meleeTime: Float = 0
    var tickets = 0

    var lastHitBy: Int?, lastHitTime: Float = -99, lastHitFrom = V3.zero
    var lastShot: Float = -99
    var damagedBy: [Int: Float] = [:]
    var downTime: Float = 0, reviveProgress: Float = 0
    var respawn: Float = 0
    var soaked = false
    var placement = 0
    var stats = Stats()
    var last = Command()
    var bot: BotBrain?
    var outfit: Int
    var stepDistance: Float = 0
    var bobPhase: Float = 0
    var bend: Float = 0                     // Call Your Shot: how hard a disc curves, -1 left ... 1 right
    var cannon = 0                          // which of the barge's cannons fired them

    init(id: Int, name: String, team: Int, isPlayer: Bool) {
        self.id = id; self.name = name; self.team = team; self.isPlayer = isPlayer; outfit = id
    }
    var blaster: Blaster { get { hands[active] } set { hands[active] = newValue } }
    var height: Float { life == .downed ? 0.9 : (crouching || slide > 0 || roll > 0 ? 1.15 : 1.8) }
    var eye: V3 { pos + V3(0, height - 0.16, 0) }
    var chest: V3 { pos + V3(0, height * 0.66, 0) }
    var total: Float { vest + padding }
    var isUp: Bool { life == .active || life == .gliding }
    var forward: V3 { direction(yaw: yaw, pitch: pitch) }
    var muzzle: V3 {
        let r = rightOf(yaw: yaw)
        return eye + V3(0, -0.22, 0) + r * 0.2 + forward * 0.55
    }
    func ammo(for f: Family) -> Int { infinite ? 999 : reserve[f.rawValue] }
}

enum PickupKind {
    case ammo(Family, Int), blaster(Blaster), mod(Mods), padding(Int), snack(SnackKind), gadget(GadgetKind, Int), ticket
}
struct Pickup {
    var id: Int
    var kind: PickupKind
    var pos: V3
    var expires: Float = .infinity
    var spent = false          // came out of somebody's blaster
    var fixed = false          // range wall: never consumed
}

enum ChestKind { case toy, supply, grail }
struct Chest { var id: Int; var pos: V3; var kind: ChestKind; var opened = false; var fall: Float = 0 }

struct Fort { var id: Int; var pos: V3; var health: Float; var expires: Float; var alongX: Bool; var born: Float }

struct Soak {
    var center = V2.zero, radius: Float = 230
    var nextCenter = V2.zero, nextRadius: Float = 230
    var fromCenter = V2.zero, fromRadius: Float = 230
    var stage = 0, timer: Float = 0, shrinking = false, dps: Float = 1, finished = false
    static let plan: [(wait: Float, shrink: Float, radius: Float, dps: Float)] = [
        (70, 45, 112, 1.5), (45, 35, 68, 3), (35, 30, 38, 5), (25, 25, 17, 8), (15, 30, 0.5, 12),
    ]
    func contains(_ p: V3, margin: Float = 0) -> Bool { simd_length(V2(p.x, p.z) - center) < radius - margin }
}

enum SimEvent {
    case fired(who: Int, spec: Int, pos: V3, dir: V3, power: Float)
    case dry(Int), primed(Int, snap: Bool), reload(Int, started: Bool), swapped(Int)
    case bounce(V3, Family), impact(V3, V3, Family, Surface)
    case hit(target: Int, by: Int, amount: Float, zone: Zone, pos: V3, padding: Bool)
    case downed(Int, by: Int?), out(Int, by: Int?, spec: Int), revived(Int, by: Int), respawned(Int)
    case pickup(Int, String), chest(V3, ChestKind), denied(Int, String)
    case jump(Int), land(Int), slide(Int), roll(Int), step(Int), launch(Int), melee(Int)
    case called(team: Int, number: Int), tossed(Int)      // the barge's tumbler
    case burst(V3, GadgetKind?), fort(V3), vacuum(V3), trampoline(V3), cannon(V3)
    case snack(Int, done: Bool)
    case soak(stage: Int, shrinking: Bool), supply(V3, grail: Bool)
    case caption(String, String)
    case targetHit(pos: V3, distance: Float, time: Float, drop: Float, offset: V2)
    case turret(V3), nearMiss(Int, V3)
    case drill(started: Bool), tutorial(Int)
    // Call Your Shot
    case stepUp(Int), shotCalled(String), struck(Int, V3), popped(Int, V3), piped(V3, V3), verdict(made: Bool)
    case ended
}
