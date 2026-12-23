import Foundation
import simd

/// Everything that makes a place into a yard. Built with the same tools as the town, then kept beside it, so the other modes never meet it.
struct Dressing {
    let map: WorldMap, b: MapBuilder
    var surfaces: [YardSurface] = [], gates: [YardGate] = [], targets: [YardTarget] = []
    var lo = V3.zero, hi = V3.zero, start = V3.zero, centre = V3.zero, bench = V3.zero, benchStep = V3.zero
    var yaw: Float = .pi
    init(_ t: HeightField) { map = WorldMap(name: "Yard", extent: 160, terrain: t); b = MapBuilder(map, seed: 4) }
    mutating func named(_ n: String, _ lo: V3, _ hi: V3, springy: Bool = false, dull: Bool = false) { surfaces.append(YardSurface(name: n, lo: lo, hi: hi, springy: springy, dull: dull)) }

    /// A tilted mat that throws anything, darts included, back into the air. Rises towards `axis`, like any ramp.
    mutating func trampoline(_ x: Float, _ y: Float, _ z: Float, axis: UInt8) {
        let w: Float = 2.6, h: Float = 0.62, lo = V3(x - w / 2, y - 0.3, z - w / 2), hi = V3(x + w / 2, y + h, z + w / 2)
        b.ramp(lo, hi, axis: axis, RGB(0x24476B), .plain, surface: .fabric)
        // Bright pads down the two level sides, so the slope reads from a distance
        let along = axis < 2
        for s in [-1, 1] as [Float] {
            let c = V3(x, 0, z) + (along ? V3(0, 0, s) : V3(s, 0, 0)) * (w / 2 + 0.09), half = (along ? V3(w / 2, 0, 0.09) : V3(0.09, 0, w / 2))
            map.prims.append(Prim(kind: .ramp, pos: V3(c.x, y - 0.3 + (h + 0.42) / 2, c.z), size: V3(half.x * 2, h + 0.42, half.z * 2), color: RGB(0xFFC531), finish: .gloss, axis: axis))
        }
        named("the trampoline", V3(lo.x, y - 0.4, lo.z), V3(hi.x, y + h, hi.z), springy: true)
    }
}

extension CallYard {
    convenience init(_ p: CallPlace, terrain: HeightField) {
        var d = Dressing(terrain)
        switch p {
        case .golf: Self.golf(&d)
        case .docks: Self.docks(&d)
        case .square: Self.square(&d)
        case .beach, .tour: Self.beach(&d)
        }
        self.init(p, d)
    }
    private static let wood = RGB(0xB98B5A), white = RGB(0xF7F3EA), red = RGB(0xE4572E), navy = RGB(0x24476B), teal = RGB(0x1FA7A8), sun = RGB(0xFFC531), pink = RGB(0xF25F9C)

    // MARK: The beach beside the pier

    private static func beach(_ d: inout Dressing) {
        let b = d.b, s: Float = -0.95
        d.lo = V3(12.5, -1, 114.7); d.hi = V3(38, 3, 121.5); d.start = V3(25, 0, 118); d.centre = V3(25, 0.6, 133); d.yaw = .pi
        d.bench = V3(11, 0, 122.5); d.benchStep = V3(0, 0, 1.3)
        // The sea is something to skip off. It has no depth, so it is only drawn by the town
        b.solid(V3(7, s - 0.4, 130.6), V3(60, s, 157), .water)
        // Jetty
        b.block(20.5, 1.15, 131.75, 3, 0.2, 10.5, wood, .planks, bevel: 0.01)
        for x in [19.15, 21.85] as [Float] { for z in [127, 130.4, 133.6, 136.7] as [Float] { b.post(x, -3, z, r: 0.13, h: 4.15, RGB(0x7D5C3C), .matte, .planks) } }
        // The Marigold, moored side-on to the jetty
        b.block(31, s - 0.5, 133.5, 3.2, 2.1, 8, navy, .planks, .gloss, bevel: 0.25)
        b.block(31, s + 1.4, 133.5, 3.3, 0.2, 8.1, white, .plain, .gloss, solid: false, bevel: 0.08)
        b.block(31, 0.65, 135.4, 2.1, 1.75, 2.4, white, .planks, .gloss, surface: .plastic)
        b.block(31, 2.4, 135.4, 2.5, 0.14, 2.8, red, .plain, .gloss, surface: .plastic)
        b.block(31, 1.35, 134.18, 1.5, 0.65, 0.05, RGB(0x1D2733), .plain, .gloss, solid: false)
        b.post(31, 0.65, 131.4, r: 0.07, h: 4.2, RGB(0x8A623F), solid: false)
        // Scoreboard: a backboard for shots that come back
        for x in [14.6, 28.4] as [Float] { b.post(x, -4, 141.4, r: 0.18, h: 9.6, white, .gloss) }
        b.block(21.5, 0.2, 141.1, 13.6, 4.8, 0.3, teal, .plain, .gloss, surface: .plastic, bevel: 0.1)
        b.block(21.5, 0.35, 140.93, 13.1, 0.22, 0.06, sun, .plain, .gloss, solid: false); b.block(21.5, 4.65, 140.93, 13.1, 0.22, 0.06, sun, .plain, .gloss, solid: false)
        // Snack shack on the left
        b.block(41, -0.6, 126, 4, 3.7, 7, RGB(0xF4978E), .siding)
        b.block(41, 3.1, 126, 4.8, 0.2, 7.8, white, .shingle)
        b.block(38.96, 1.0, 126, 0.08, 1.1, 0.08, white, solid: false)
        // Windbreak: the pinwheel hides behind it
        b.block(35.4, -0.6, 124.6, 3.2, 2.7, 0.14, sun, .stripes, surface: .fabric, bevel: 0.02)
        for x in [33.8, 37] as [Float] { b.post(x, -0.8, 124.6, r: 0.06, h: 3.1, wood) }
        // Life ring on its frame
        for x in [25.15, 27.25] as [Float] { b.post(x, -1.5, 127.6, r: 0.07, h: 4.7, white, .gloss) }
        b.block(26.2, 3.15, 127.6, 2.4, 0.12, 0.12, white, .plain, .gloss)
        // Stands for the targets
        b.post(15.6, -3, 134.2, r: 0.1, h: 5.5, wood, solid: false); b.block(15.6, 2.42, 134.2, 0.12, 0.1, 0.5, wood, solid: false)
        b.post(35.4, -1, 126.7, r: 0.04, h: 2.1, white, solid: false)
        d.named("the boat", V3(29.3, -2, 129.4), V3(32.7, 5, 137.6)); d.named("the jetty", V3(18.9, -3, 126.4), V3(22.1, 1.45, 137.1))
        d.named("the scoreboard", V3(14, -1, 140.6), V3(29, 6, 141.6)); d.named("the shack", V3(38.9, -1, 122.4), V3(43.5, 3.5, 130))
        d.named("the pier", V3(6, -1, 113), V3(6.7, 1.6, 158)); d.named("the windbreak", V3(33.6, -1, 124.4), V3(37.2, 2.4, 124.8))
        d.trampoline(29.6, -0.05, 125.2, axis: 2)
        d.named("the sea", V3(6.8, s - 0.2, 130), V3(61, s + 0.12, 158)); d.named("the sand", V3(6.8, -1.2, 114), V3(61, 0.15, 131), dull: true)
        d.gates = [
            YardGate(name: "under the jetty", pos: V3(20.5, 0, 131.75), shape: .space(V3(19.1, s, 126.6), V3(21.9, 1.12, 136.9))),
            YardGate(name: "through the life ring", pos: V3(26.2, 1.9, 127.6), shape: .hoop(0.72, axis: 2), look: .lifeRing),
            YardGate(name: "pop the balloon", pos: V3(23.6, 3.1, 131), shape: .balloon(0.6)),
        ]
        d.targets = [
            YardTarget(kind: .bell, name: "Bell", verb: "ring the bell", pos: V3(15.6, 1.85, 134.2), radius: 0.5),
            YardTarget(kind: .cans, name: "Cans", verb: "knock over the cans", pos: V3(20.5, 1.78, 135.6), radius: 0.5),
            YardTarget(kind: .duck, name: "Duck", verb: "bop the duck", pos: V3(25.9, -0.42, 135.2), radius: 0.62, motion: .glide(V3(1.5, 0, 0), 0.55)),
            YardTarget(kind: .horn, name: "Horn", verb: "honk the boat horn", pos: V3(31, 2.95, 134.9), radius: 0.46),
            YardTarget(kind: .pinwheel, name: "Pinwheel", verb: "spin the pinwheel", pos: V3(35.4, 1.2, 126.6), radius: 0.62),
        ]
    }

    // MARK: Crazy golf

    private static func golf(_ d: inout Dressing) {
        let b = d.b
        d.lo = V3(-48, -1, 61); d.hi = V3(-31, 3, 69); d.start = V3(-41.5, 0, 66); d.centre = V3(-43, 1.9, 49); d.yaw = 0
        d.bench = V3(-51.5, 0, 63.8); d.benchStep = V3(0, 0, 1.25)
        // Bouncy castle: a soft wall down the left that even darts come off
        for (z, c) in [(46.4, red), (49.2, sun), (52, red)] as [(Float, RGB)] { b.block(-58.3, 0, z, 1.6, 3, 2.8, c, .plain, .gloss, surface: .fabric, bevel: 0.45) }
        for z in [44.6, 53.8] as [Float] { b.post(-58.3, 0, z, r: 0.95, h: 3.9, navy, .gloss, surface: .fabric); b.deco(.cone, V3(-58.3, 4.6, z), V3(2.3, 1.5, 2.3), sun, .gloss) }
        d.named("the bouncy castle", V3(-59.4, 0, 43.5), V3(-57.2, 4, 54.9), springy: true)
        // Scorecard along the back
        for x in [-42.4, -31.6] as [Float] { b.post(x, 0, 42.6, r: 0.13, h: 4.9, white, .gloss) }
        b.block(-37, 0.7, 42.6, 10.6, 4, 0.25, teal, .plain, .gloss, surface: .plastic, bevel: 0.1)
        for i in 0..<9 { b.block(-41.2 + Float(i) * 1.05, 1.2, 42.78, 0.85, 1.7, 0.06, i % 2 == 0 ? white : sun, .plain, .gloss, solid: false) }
        d.named("the scorecard", V3(-42.6, 0.4, 42.3), V3(-31.4, 5, 43))
        // Pro shop on the right
        b.block(-27.6, 0, 47, 2, 2.7, 6.2, RGB(0xF4978E), .siding); b.block(-27.6, 2.7, 47, 2.7, 0.2, 7, white, .shingle)
        d.named("the pro shop", V3(-29, 0, 43.4), V3(-26.2, 2.95, 50.6))
        // The big pipe: in at the bottom, out at the top
        for (c, s) in [(V3(-34, 0.95, 51.1), V3(1.3, 1.3, 1.8)), (V3(-34, 2.3, 49.7), V3(1.3, 4, 1.3))] { b.solid(c - s / 2, c + s / 2, .plastic) }
        d.named("the pipe", V3(-34.7, 0.2, 49), V3(-33.3, 4.4, 52.1))
        // The town draws the sails and the cap but nothing bumps into them. Here a shot must not pass through what you can see
        b.m.world.add(Collider(kind: .cylinder, lo: V3(-47.3, 4.2, 44.7), hi: V3(-44.7, 5.6, 47.3), surface: .plastic))
        for i in 0..<4 { let a = Float(i) * .pi / 2 + 0.5, c = V3(-46 + cos(a) * 1.6, 3.8 + sin(a) * 1.6, 47.7), h = abs(cos(a)) > abs(sin(a)) ? V3(1.5, 0.25, 0.04) : V3(0.25, 1.5, 0.04); b.solid(c - h, c + h, .plastic) }
        d.named("the windmill", V3(-49.2, 0, 44.4), V3(-42.9, 7, 47.95))
        for (x, z, r) in [(-58, 58, 1.2), (-38, 58, 0.9), (-28, 54, 1.4)] as [(Float, Float, Float)] { d.named("the giant golf ball", V3(x - r, 0, z - r), V3(x + r, r * 2.1, z + r)) }
        d.named("the dinosaur", V3(-54.2, 0, 70.8), V3(-49.8, 3.2, 73.2))
        d.named("the ground", V3(-66, -0.4, 38), V3(-22, 0.42, 76), dull: true)
        // Stands
        b.post(-42.6, 0, 49.1, r: 0.09, h: 4.3, navy, .gloss, solid: false); b.block(-42.6, 4.2, 49.55, 0.12, 0.12, 1.1, navy, .plain, .gloss, solid: false)
        b.deco(.cone, V3(-30.8, 0.45, 48.2), V3(0.5, 0.9, 0.5), white, .gloss); b.deco(.cylinder, V3(-30.8, 0.9, 48.2), V3(0.62, 0.12, 0.62), white, .gloss)
        b.deco(.blob, V3(-39.6, 0, 50.6), V3(1.9, 0.5, 1.7), RGB(0x8A5F3A))
        d.gates = [
            YardGate(name: "in the big pipe", pos: V3(-34, 0.95, 52.06), shape: .pipe(0.52, out: V3(-34.95, 3.6, 49.7), heading: V3(-1, 0, 0))),
            YardGate(name: "through the loop", pos: V3(-44.6, 1.75, 55.8), shape: .hoop(0.75, axis: 2), look: .loop),
            YardGate(name: "pop the balloon", pos: V3(-49.6, 3.1, 52.5), shape: .balloon(0.6)),
        ]
        d.targets = [
            YardTarget(kind: .weathercock, name: "Weathercock", verb: "spin the weathercock", pos: V3(-46, 6.6, 46), radius: 0.65),
            YardTarget(kind: .gong, name: "Gong", verb: "bang the gong", pos: V3(-42.6, 3.35, 49.8), radius: 0.62),
            YardTarget(kind: .frog, name: "Frog", verb: "feed the frog", pos: V3(-53.2, 0.8, 48.6), radius: 0.7),
            YardTarget(kind: .golfBall, name: "Golf ball", verb: "tee off the golf ball", pos: V3(-30.8, 1.5, 48.2), radius: 0.56),
            YardTarget(kind: .gopher, name: "Gopher", verb: "bop the gopher", pos: V3(-39.6, 0.3, 50.6), radius: 0.5, motion: .glide(V3(0, 0.75, 0), 1.1)),
        ]
    }

    // MARK: The docks

    private static func docks(_ d: inout Dressing) {
        let b = d.b, rubber = RGB(0x2A2D33)
        d.lo = V3(92, -1, 76.6); d.hi = V3(100.4, 3, 83.4); d.start = V3(95.5, 0, 79.5); d.centre = V3(113, 1.9, 79); d.yaw = -.pi / 2
        d.bench = V3(101.6, 0, 82.7); d.benchStep = V3(0.9, 0, 0)
        // Rubber fenders at the far end send anything straight back
        b.block(127.2, 0, 79.4, 0.5, 3.7, 7.2, RGB(0x8A623F), .planks)
        for i in 0..<6 { b.post(126.75, 0.1, 76.6 + Float(i) * 1.12, r: 0.5, h: 3.4, i % 2 == 0 ? rubber : RGB(0xE4B02E), .gloss, surface: .fabric) }
        b.solid(V3(126.25, 0.1, 76.1), V3(126.8, 3.5, 82.7), .fabric)
        d.named("the rubber fenders", V3(126.1, 0, 75.8), V3(127.5, 3.8, 83.1), springy: true)
        d.named("the tall stack", V3(100.6, 0, 68.4), V3(103.8, 8.2, 75.6)); d.named("the teal container", V3(108.4, 0, 70.6), V3(115.6, 2.8, 73.4))
        d.named("the pink stack", V3(120.6, 0, 69.4), V3(123.4, 5.5, 76.6)); d.named("the green stack", V3(106.6, 0, 81.4), V3(109.4, 5.5, 88.6))
        d.named("the open container", V3(114.6, 0, 82.4), V3(117.4, 2.8, 89.6)); d.named("the hanging container", V3(104.4, 6.7, 77.6), V3(111.6, 9.6, 80.4))
        d.named("the blue container", V3(92.4, 0, 84.6), V3(99.6, 2.8, 87.4)); d.named("the orange container", V3(92.6, 0, 68.4), V3(95.4, 2.8, 75.6))
        d.named("the far containers", V3(124.4, 0, 84.6), V3(131.6, 5.5, 87.4)); d.named("the crane", V3(88, 0, 75.5), V3(138, 14.4, 82.5))
        d.named("the ground", V3(86, -0.4, 60), V3(142, 0.3, 98), dull: true)
        // Crane volume covers the air between its legs, so the ground has to be asked first
        d.surfaces.swapAt(d.surfaces.count - 1, d.surfaces.count - 2)
        // Stands
        b.post(119.4, 0, 81.4, r: 0.09, h: 1.7, RGB(0x8A623F), .gloss, .planks, solid: false); b.post(119.4, 0, 81.4, r: 0.3, h: 0.14, RGB(0x8A623F), .gloss, solid: false)
        b.post(114.6, 2.7, 72.3, r: 0.07, h: 0.75, RGB(0x2F4858), .metal, solid: false); b.post(114.6, 2.7, 72.3, r: 0.24, h: 0.14, RGB(0x2F4858), .metal, solid: false)
        b.deco(.box, V3(115.6, 10, 79), V3(0.05, 6.2, 0.05), RGB(0x2F3640), .metal)
        for (x, z) in [(118.6, 77.2), (104.9, 76)] as [(Float, Float)] { b.crate(x, z, 1.05) }
        d.surfaces.insert(YardSurface(name: "the crates", lo: V3(118, 0, 76.6), hi: V3(119.2, 1.15, 77.8)), at: 0)
        d.surfaces.insert(YardSurface(name: "the crates", lo: V3(104.3, 0, 75.4), hi: V3(105.5, 1.15, 76.6)), at: 0)
        d.gates = [
            YardGate(name: "through the swinging tyre", pos: V3(106.4, 1.95, 79), shape: .hoop(0.62, axis: 0), look: .tyre, motion: .swing(4.85, 0.28, 1.25, V3(0, 0, 1))),
            YardGate(name: "pop the balloon", pos: V3(111, 3.3, 80.6), shape: .balloon(0.6)),
        ]
        d.targets = [
            YardTarget(kind: .fish, name: "Fish", verb: "slap the fish", pos: V3(115.6, 2.7, 79), radius: 0.62, motion: .swing(4.2, 0.36, 1.35, V3(0, 0, 1))),
            YardTarget(kind: .wheel, name: "Ship's wheel", verb: "spin the ship's wheel", pos: V3(119.2, 1.75, 81.4), radius: 0.62),
            YardTarget(kind: .lamp, name: "Lamp", verb: "light the lamp", pos: V3(114.6, 3.75, 72.3), radius: 0.5),
            YardTarget(kind: .gull, name: "Wooden gull", verb: "topple the wooden gull", pos: V3(108, 5.85, 82.4), radius: 0.5),
            YardTarget(kind: .cans, name: "Paint tins", verb: "knock over the paint tins", pos: V3(118, 0.68, 73.4), radius: 0.55),
            YardTarget(kind: .crab, name: "Crab", verb: "tickle the crab", pos: V3(111.6, 0.36, 79), radius: 0.5, motion: .glide(V3(0, 0, 1.7), 0.9)),
        ]
    }

    // MARK: Old Town square

    private static func square(_ d: inout Dressing) {
        let b = d.b
        d.lo = V3(-4.5, -1, 8.2); d.hi = V3(10.6, 3, 15); d.start = V3(3.6, 0, 12); d.centre = V3(0.5, 1.9, -7); d.yaw = 0
        d.bench = V3(-10, 0, 2.2); d.benchStep = V3(0, 0, 1.1)
        // Bandstand backdrop across the street
        b.block(-0.7, 0, -14.4, 17, 0.7, 3, RGB(0xD8CDBB), .planks); b.block(-0.7, 0.7, -15.7, 16.4, 4.4, 0.3, navy, .plain, .gloss, surface: .wood, bevel: 0.1)
        for x in [-8.9, 7.5] as [Float] { b.post(x, 0, -15.6, r: 0.2, h: 5.9, sun, .gloss); b.deco(.sphere, V3(x, 6, -15.6), V3(repeating: 0.6), red, .gloss) }
        for i in 0..<5 { b.deco(.box, V3(-6.9 + Float(i) * 3.1, 2.9, -15.5), V3(2.3, 3.1, 0.06), [red, sun, teal, pink, white][i], .gloss) }
        d.named("the stage", V3(-9.4, 0, -16.1), V3(8, 6.2, -12.8))
        // Photo booth
        b.block(-9.4, 0, -9.1, 2, 2.6, 3, red, .plain, .gloss, surface: .plastic, bevel: 0.12); b.block(-8.38, 0.5, -8.7, 0.05, 1.9, 1.3, navy, .stripes, solid: false); b.block(-9.4, 2.6, -9.1, 1.5, 0.35, 2.4, white, .plain, .glow, solid: false)
        d.named("the photo booth", V3(-10.5, 0, -10.7), V3(-8.3, 2.75, -7.5))
        // Ice cream van down the right, puppet theatre on the left: long sides to bank off
        b.block(10.4, 0.35, -1.2, 2, 2.2, 4.6, RGB(0xFFF1DC), .plain, .gloss, surface: .metal, bevel: 0.18); b.block(10.4, 0.45, -1.2, 2.06, 0.5, 4.66, pink, .plain, .gloss, solid: false, bevel: 0.12)
        b.block(9.37, 1.35, -1.4, 0.06, 0.85, 2, navy, .plain, .gloss, solid: false); b.deco(.ramp, V3(9.05, 2.38, -1.4), V3(0.7, 0.3, 2.3), pink, .matte, .stripes)
        b.block(10.4, 1.3, 1.11, 1.6, 0.85, 0.06, RGB(0x1D2733), .plain, .gloss, solid: false, bevel: 0.02); for x in [9.75, 11.05] as [Float] { b.deco(.sphere, V3(x, 0.95, 1.14), V3(0.26, 0.26, 0.1), RGB(0xFFF3C4), .glow) }
        b.solid(V3(9.4, 0, -3.5), V3(11.4, 0.4, 1.1), .metal)
        for z in [-2.7, 0.3] as [Float] { for x in [9.42, 11.38] as [Float] { b.deco(.sphere, V3(x, 0.36, z), V3(0.24, 0.72, 0.72), RGB(0x24262B)); b.deco(.sphere, V3(x + (x < 10 ? -0.06 : 0.06), 0.36, z), V3(0.2, 0.36, 0.36), white, .metal) } }
        b.deco(.cone, V3(10.4, 2.95, -2.3), V3(0.5, -0.8, 0.5), RGB(0xD9A05B)); b.deco(.sphere, V3(10.4, 3.35, -2.3), V3(repeating: 0.62), pink, .gloss)
        d.named("the ice cream van", V3(9.2, 0, -3.7), V3(11.6, 2.75, 1.3))
        b.block(-8.6, 0, -2.4, 1.3, 3, 3.6, red, .stripes, surface: .wood); b.block(-8.6, 3, -2.4, 1.8, 0.22, 4.1, sun, .plain, .gloss); b.block(-7.93, 1.3, -2.4, 0.06, 1.1, 2.2, navy, .plain, .gloss, solid: false)
        d.named("the puppet theatre", V3(-9.4, 0, -4.4), V3(-7.7, 3.3, -0.4))
        d.trampoline(-0.9, 0, -8.2, axis: 3)
        b.m.world.add(Collider(kind: .cylinder, lo: V3(-1.3, 1.9, -1.3), hi: V3(1.3, 2.1, 1.3), surface: .stone)); b.m.world.add(Collider(kind: .cylinder, lo: V3(-0.42, 2.1, -0.42), hi: V3(0.42, 3, 0.42), surface: .stone))
        d.named("the fountain", V3(-3.5, 0, -3.5), V3(3.5, 3.1, 3.5)); d.named("the toy shop", V3(-25.4, 0, -25.4), V3(-12.6, 5.4, -14.6)); d.named("the bakery", V3(11.1, 0, -25.4), V3(24.9, 6, -14.6))
        for (x, z) in [(7, -12), (14.5, 2.5), (-6.5, 12.5)] as [(Float, Float)] { d.named("a market stall", V3(x - 1.4, 0, z - 0.7), V3(x + 1.4, 1.15, z + 0.7)) }
        for (x, z) in [(-12, -11), (12, -11), (-12, 11), (12, 11)] as [(Float, Float)] { d.named("a tree", V3(x - 0.3, 0, z - 0.3), V3(x + 0.3, 2.7, z + 0.3)) }
        d.named("the shops behind you", V3(-25.4, 0, 15.6), V3(26, 5.4, 26.4))
        d.named("the ground", V3(-34, -0.4, -32), V3(34, 0.5, 34), dull: true)
        // Rope across the plaza, with bunting
        for x in [-11, 12.6] as [Float] { b.post(x, 0, -6.4, r: 0.1, h: 5.8, white, .gloss, solid: false); b.deco(.sphere, V3(x, 5.9, -6.4), V3(repeating: 0.34), sun, .gloss) }
        b.deco(.box, V3(0.8, 5.55, -6.4), V3(23.6, 0.04, 0.04), RGB(0xD8C9A3))
        for i in 0..<28 { let x = -10.1 + Float(i) * 0.8; b.deco(.box, V3(x, 5.36, -6.4), V3(0.34, 0.34, 0.03), [red, sun, teal, pink][i % 4], .gloss) }
        b.deco(.box, V3(5.6, 4.45, -6.4), V3(0.05, 2.2, 0.05), RGB(0xD8C9A3))
        // Stands
        b.post(8.7, 0, -13.4, r: 0.12, h: 3.8, RGB(0x2F4858), .metal, solid: false); b.post(8.7, 0, -13.4, r: 0.36, h: 0.4, RGB(0x2F4858), .metal, solid: false)
        b.post(2.6, 0, -10, r: 0.45, h: 0.5, white, .gloss, solid: false)
        b.post(-5.2, 0, -9.6, r: 0.42, h: 0.5, RGB(0xE8DFCB), .matte, .concrete, solid: false)
        d.gates = [
            YardGate(name: "through the doughnut", pos: V3(5.6, 2.5, -6.4), shape: .hoop(0.68, axis: 2), look: .doughnut),
            YardGate(name: "pop the balloon", pos: V3(0.6, 3.6, -5), shape: .balloon(0.6)),
        ]
        d.targets = [
            YardTarget(kind: .clock, name: "Clock", verb: "stop the clock", pos: V3(8.7, 4.3, -13.4), radius: 0.66),
            YardTarget(kind: .iceCream, name: "Ice cream", verb: "knock the scoop off", pos: V3(2.6, 2.3, -10), radius: 0.56),
            YardTarget(kind: .hat, name: "Top hat", verb: "knock the hat off", pos: V3(-5.2, 2.5, -9.6), radius: 0.44),
            YardTarget(kind: .pinata, name: "Piñata", verb: "whack the piñata", pos: V3(-3.4, 2.95, -6.4), radius: 0.62, motion: .swing(2.5, 0.55, 1.6, V3(1, 0, 0))),
            YardTarget(kind: .train, name: "Little train", verb: "bump the little train", pos: V3(0, 0.36, 0), radius: 0.52, motion: .orbit(4.7, 0.5)),
        ]
    }
}
