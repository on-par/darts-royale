import Foundation
import simd

enum Maps {
    // MARK: Marlow Point
    static func marlowPoint() -> WorldMap {
        let ext: Float = 160
        let terrain = HeightField(extent: ext, step: 2) { x, z in
            var y: Float = 0
            // Lighthouse Hills
            let r = simd_length(V2(x - 112, z + 112))
            y += 13 * (1 - smooth(8, 62, r))
            // Rolling edge of the map to the north and west
            y += 5 * smooth(136, 160, -x) + 7 * smooth(140, 160, -z) + 4 * smooth(142, 160, x) * (1 - smooth(60, 110, z))
            y += 0.35 * sin(x * 0.11) * cos(z * 0.09) * smooth(20, 60, simd_length(V2(x - 40, z + 60))) * smooth(-60, -90, z)
            // Camp lake
            y -= 2.6 * (1 - smooth(9, 19, simd_length(V2(x + 34, z + 128))))
            // Beach and sea
            y -= 4.2 * smooth(122, 152, z)
            return y
        }
        let m = WorldMap(name: "Marlow Point", extent: ext, terrain: terrain)
        let b = MapBuilder(m, seed: 20)
        let asphaltW: Float = 7

        // Roads
        m.paint += [
            .road([V2(-150, 0), V2(150, 0)], width: asphaltW),
            .road([V2(0, -96), V2(0, 92)], width: asphaltW),
            .road([V2(-78, 0), V2(-78, -56), V2(-92, -74)], width: 6),
            .road([V2(78, 0), V2(78, 78), V2(128, 78)], width: 6),
            .road([V2(78, 0), V2(84, -60), V2(104, -88)], width: 5),
            .disc(V2(-96, -80), 13, RGB(0x5B5F66)), .disc(V2(-96, -80), 5, RGB(0x6FA247)),
            .rect(V2(-30, -30), V2(30, 30), RGB(0xD8C6A4)), .disc(V2(0, 0), 15, RGB(0xC7AE86)),
            .rect(V2(-70, 92), V2(70, 100), RGB(0xD9CBAE)),
            .rect(V2(88, 56), V2(140, 112), RGB(0x9EA1A3)),
            .rect(V2(82, -46), V2(136, -10), RGB(0xA7A9A6)),
            .rect(V2(-142, 26), V2(-76, 78), RGB(0xE6D6B8)),
            .path([V2(0, -96), V2(-10, -112), V2(24, -120)], width: 3, RGB(0xCDAE7C)),
            .path([V2(104, -88), V2(124, -96), V2(112, -112)], width: 3, RGB(0xCDAE7C)),
            .path([V2(-46, 4), V2(-46, 40)], width: 3, RGB(0xE0CFA8)),
        ]

        oldTown(b); boardwalk(b); culDeSac(b); resort(b); toyWorks(b); harbor(b); camp(b); hills(b); miniGolf(b); school(b)

        // Street furniture
        for i in stride(from: Float(-140), through: 140, by: 28) where abs(i) > 32 { b.lampPost(i, 4.6); b.lampPost(i + 14, -4.6) }
        for z in stride(from: Float(-84), through: 84, by: 28) where abs(z) > 32 { b.lampPost(4.6, z) }

        // Greenery where nothing else is
        var placed = 0, tries = 0
        while placed < 150 && tries < 4000 {
            tries += 1
            let x = b.rng.f(-154, 154), z = b.rng.f(-154, 116)
            guard free(m, x, z, 3.2), !paved(m, x, z) else { continue }
            let campish = z < -84 && x < 70
            b.tree(x, z, s: b.rng.f(0.85, 1.35), pine: campish ? b.rng.chance(0.85) : b.rng.chance(0.18))
            placed += 1
        }
        for _ in 0..<130 { let x = b.rng.f(-150, 150), z = b.rng.f(-150, 116); if free(m, x, z, 1.4), !paved(m, x, z) { b.bush(x, z, s: b.rng.f(0.8, 1.3)) } }
        for _ in 0..<2600 { let x = b.rng.f(-150, 150), z = b.rng.f(-150, 116); if free(m, x, z, 0.6), !paved(m, x, z), m.ground(x, z) > -0.5 { b.grass(x, z) } }
        for _ in 0..<22 { let x = b.rng.f(-120, 120), z = b.rng.f(108, 119); if abs(x) > 54, free(m, x, z, 2) { b.palm(x, z) } }
        for _ in 0..<26 {
            let x = b.rng.f(-130, 130), z = b.rng.f(116, 125)
            if abs(x) > 12, free(m, x, z, 2.5) {
                let c = b.rng.pick([RGB(0xE4572E), RGB(0x17BEBB), RGB(0xFFC914), RGB(0xF28482), RGB(0x2D7DD2)])
                b.umbrella(x, z, c)
                b.block(x + 1, m.ground(x, z), z + 0.4, 0.8, 0.28, 2.0, c, .stripes, surface: .fabric, bevel: 0.05)
            }
        }
        // Open-field loot
        for _ in 0..<46 { let x = b.rng.f(-140, 140), z = b.rng.f(-140, 118); if free(m, x, z, 1.5), m.ground(x, z) > -0.3 { b.loot(x, m.ground(x, z), z, 0, indoor: false) } }

        // A stand of trees west of the camp lake, close enough for their crowns to meet, with a way through the middle. Mist pools here and over the water.
        // Its own dice, and placed last, so nothing planted before it moves.
        let dice = b.rng; b.rng = RNG(4801)
        for j in 0..<8 { for i in 0..<7 {
            let x = -78 + Float(i) * 4.5 + (j % 2 == 0 ? 0 : 2.25) + b.rng.f(-0.9, 0.9), z = -148 + Float(j) * 4.7 + b.rng.f(-0.9, 0.9), d = V2((x + 64) / 12.5, (z + 131) / 15.5)
            guard simd_length(d) < 1, abs((x + 64) - (z + 131) * 0.35) > 1.3, free(m, x, z, 1.0), !paved(m, x, z) else { continue }
            b.tree(x, z, s: b.rng.f(1.35, 1.8))      // broadleaf only: a pine's skirt would hang at head height
        } }
        b.rng = dice
        m.mist = SIMD4(-64, 0, -131, 21)

        m.places = [
            Place(name: "Old Town", pos: V3(0, 0, 0), radius: 44), Place(name: "The Boardwalk", pos: V3(0, 0, 110), radius: 60),
            Place(name: "Cul-de-Sac", pos: V3(-96, 0, -80), radius: 42), Place(name: "Grand Marlow Resort", pos: V3(-108, 0, 50), radius: 44),
            Place(name: "Toy Works", pos: V3(108, 0, -28), radius: 36), Place(name: "Harbor Yard", pos: V3(112, 0, 84), radius: 40),
            Place(name: "Pinecrest Camp", pos: V3(-6, 0, -118), radius: 46), Place(name: "Lighthouse Hills", pos: V3(112, 0, -112), radius: 46),
            Place(name: "Mini-Golf", pos: V3(-46, 0, 56), radius: 24), Place(name: "Marlow High", pos: V3(46, 0, -58), radius: 28),
        ]
        m.spawn = V3(0, 0.1, 20)
        return m
    }

    static func free(_ m: WorldMap, _ x: Float, _ z: Float, _ r: Float) -> Bool {
        let g = m.ground(x, z)
        var ok = true
        m.world.query(x - r, z - r, x + r, z + r) { c in
            if ok, c.contains(x, z, pad: r), c.hi.y > g - 0.2, c.lo.y < g + 5 { ok = false }
        }
        return ok
    }
    static func paved(_ m: WorldMap, _ x: Float, _ z: Float) -> Bool {
        let p = V2(x, z)
        func seg(_ pts: [V2], _ w: Float) -> Bool {
            for i in 1..<pts.count {
                let a = pts[i - 1], d = pts[i] - a, t = clampf(simd_dot(p - a, d) / simd_dot(d, d), 0, 1)
                if simd_length(p - a - d * t) < w / 2 + 1.6 { return true }
            }
            return false
        }
        for g in m.paint {
            switch g {
            case .road(let pts, let w): if seg(pts, w + 2) { return true }
            case .path(let pts, let w, _): if seg(pts, w) { return true }
            case .rect(let a, let b, _): if x > a.x, x < b.x, z > a.y, z < b.y { return true }
            case .disc(let c, let r, _): if simd_length(p - c) < r + 1 { return true }
            default: break
            }
        }
        return false
    }

    private static func oldTown(_ b: MapBuilder) {
        let m = b.m
        b.shop(-19, -20, w: 12, d: 10, color: RGB(0xC46A4A), awning: RGB(0x2A9D8F), face: 1)
        b.shop(18, -20, w: 13, d: 10, h: 4.6, color: RGB(0xE9C46A), awning: RGB(0xE76F51), face: 1, pattern: .siding)
        b.shop(-19, 21, w: 12, d: 10, color: RGB(0x7FB3C8), awning: RGB(0xF4A261), face: -1, pattern: .siding)
        b.shop(19, 21, w: 13, d: 10, color: RGB(0xB5574A), awning: RGB(0x264653), face: -1)
        b.shop(-40, -13, w: 11, d: 9, color: RGB(0xD9A48F), awning: RGB(0x457B9D), face: 1, pattern: .siding)
        b.shop(42, 14, w: 12, d: 9, color: RGB(0x9CB38B), awning: RGB(0xD62839), face: -1, pattern: .siding)
        // Fountain
        let stone = RGB(0xE8DFCB), water = RGB(0x4FB3D9)
        m.world.add(Collider(kind: .cylinder, lo: V3(-3.4, 0, -3.4), hi: V3(3.4, 0.55, 3.4), surface: .stone))
        m.world.add(Collider(kind: .cylinder, lo: V3(-0.5, 0.5, -0.5), hi: V3(0.5, 2.3, 0.5), surface: .stone))
        // A step, a basin with a rolled lip, and a stem carrying two bowls and a ball
        b.turned(0, -0.02, 0, r0: 3.85, r1: 3.8, h: 0.12, stone.scaled(0.9), .matte, .paving)
        b.turned(0, 0.08, 0, r0: 3.34, r1: 3.4, h: 0.44, stone, .matte, .stone, hollow: 2)
        b.ring(0, 0.52, 0, r: 3.46, t: 0.2, stone.scaled(1.04), .matte, .stone)
        b.deco(.cylinder, V3(0, 0.4, 0), V3(6.4, 0.04, 6.4), water, .glass)
        b.turned(0, 0.2, 0, r0: 0.85, r1: 0.6, h: 0.42, stone, .matte, .stone)
        b.ring(0, 0.64, 0, r: 0.62, t: 0.12, stone.scaled(1.04), .matte, .stone)
        b.turned(0, 0.62, 0, r0: 0.44, r1: 0.3, h: 1.3, stone, .matte, .stone, bevel: 0)
        b.ring(0, 1.9, 0, r: 0.36, t: 0.1, stone.scaled(1.04), .matte, .stone)
        b.turned(0, 1.9, 0, r0: 0.34, r1: 1.45, h: 0.42, stone, .matte, .stone, hollow: 1)
        b.deco(.cylinder, V3(0, 2.2, 0), V3(2.3, 0.03, 2.3), water, .glass)
        b.turned(0, 2.1, 0, r0: 0.24, r1: 0.15, h: 0.62, stone, .matte, .stone, bevel: 0)
        b.turned(0, 2.7, 0, r0: 0.14, r1: 0.62, h: 0.2, stone, .matte, .stone, hollow: 1)
        b.deco(.sphere, V3(0, 3.16, 0), V3(repeating: 0.62), RGB(0xF2A541), .gloss)
        for (x, z, ax) in [(-8, 7, true), (8, 7, true), (-8, -7, true), (8, -7, true), (-11, 0, false), (11.5, 3, false)] as [(Float, Float, Bool)] { b.bench(x, z, alongX: ax) }
        for (x, z) in [(-12, 11), (12, 11), (-12, -11), (12, -11)] as [(Float, Float)] { b.tree(x, z, s: 0.95) }
        // Market stalls as mid-plaza cover
        for (x, z, c) in [(-6.5, 12.5, RGB(0xE63946)), (7, -12, RGB(0x2A9D8F)), (14.5, 2.5, RGB(0xF4A261))] as [(Float, Float, RGB)] {
            b.block(x, 0, z, 2.6, 1.05, 1.2, RGB(0xB5713F), .planks)
            for sx in [-1.2, 1.2] as [Float] { b.post(x + sx, 0, z - 0.5, r: 0.05, h: 2.4, RGB(0xF4EFE4), solid: false); b.post(x + sx, 0, z + 0.52, r: 0.05, h: 2.3, RGB(0xF4EFE4), solid: false) }
            m.prims.append(Prim(kind: .ramp, pos: V3(x, 2.5, z), size: V3(3, 0.5, 1.9), color: c, pattern: .stripes, axis: 3))
            // A worktop, a valance, a board with the day's prices and fruit in trays
            b.trim(V3(x, 1.075, z), V3(2.76, 0.05, 1.36), RGB(0xD9B88A), bevel: 0.015)
            b.trim(V3(x, 2.17, z + 0.96), V3(3, 0.2, 0.03), c, .stripes)
            b.trim(V3(x, 1.95, z - 0.5), V3(2.3, 0.05, 0.05), RGB(0xF4EFE4)); b.trim(V3(x, 1.68, z - 0.52), V3(1.1, 0.45, 0.04), RGB(0x2F3640), bevel: 0.01)
            for (i, tx) in ([-0.62, 0.62] as [Float]).enumerated() {
                b.trim(V3(tx + x, 1.14, z), V3(1.14, 0.09, 0.8), RGB(0x8C5E3C), bevel: 0.01)
                for k in 0..<8 { b.deco(.sphere, V3(x + tx - 0.39 + Float(k % 4) * 0.26, 1.27 + 0.02 * b.hash(x, z, Float(k)), z - 0.14 + Float(k / 4) * 0.28), V3(repeating: 0.25), [[RGB(0xF77F00), RGB(0xE85D04)], [RGB(0x80B918), RGB(0xD62828)]][i][(k + k / 4) % 2], .gloss) }
            }
        }
        car(b, 26, -3, RGB(0x3D8BD4)); car(b, -29, 3, RGB(0xF6C945)); car(b, 1.8, 38, RGB(0xE05A47), alongX: false)
        m.vending += [V3(-26.4, 0.1, -13.4), V3(26, 0.1, 14.3)]
        m.chests += [V3(-19, 0.1, -21), V3(19, 0.1, 22), V3(42, 0.1, 15)]
    }

    static func car(_ b: MapBuilder, _ x: Float, _ z: Float, _ c: RGB, alongX: Bool = true) {
        let y = b.m.ground(x, z)
        func v(_ l: Float, _ h: Float, _ w: Float) -> V3 { alongX ? V3(l, h, w) : V3(w, h, l) }
        b.solid(V3(x, y + 0.2, z) - v(2.1, 0, 0.95), V3(x, y + 0.95, z) + v(2.1, 0, 0.95), .metal)
        b.solid(V3(x, y + 0.9, z) - v(1.1, 0, 0.8), V3(x, y + 1.55, z) + v(1.1, 0, 0.8), .glass)
        // One model in four finishes: paint and glass, rubber, bright metal, lamps. Only the first is tall enough to leave a shadow on the ground.
        for (part, f) in [(0, Finish.gloss), (1, .matte), (2, .metal), (3, .glow)] as [(UInt8, Finish)] {
            b.m.prims.append(Prim(kind: .car, pos: V3(x, y + 0.75, z), size: v(4.2, part == 0 ? 1.5 : 0.1, 1.9), color: c, finish: f, axis: part))
        }
    }

    private static func boardwalk(_ b: MapBuilder) {
        let m = b.m, wood = RGB(0xC49A6C)
        b.block(0, -0.4, 107, 104, 0.8, 14, wood, .planks, bevel: 0)               // promenade
        b.block(0, -0.5, 136, 13, 0.9, 44, wood, .planks, bevel: 0)                // pier
        for z in stride(from: Float(120), through: 156, by: 6) { for x in [-6, 6] as [Float] { b.post(x, -5, z, r: 0.22, h: 4.6, RGB(0x7D5C3C), .matte, .planks, solid: false) } }
        for s in [-1, 1] as [Float] {
            b.solid(V3(s * 6.4 - 0.08, 0.4, 115), V3(s * 6.4 + 0.08, 1.4, 157), .wood)
            for z in stride(from: Float(115), through: 157, by: 2) { b.deco(.box, V3(s * 6.4, 0.95, z), V3(0.12, 1.1, 0.12), RGB(0xF4EFE4)) }
            for y in [0.85, 1.4] as [Float] { b.deco(.box, V3(s * 6.4, y, 136), V3(0.09, 0.09, 42), RGB(0xF4EFE4)) }
            // A ball on every post, and a lifebuoy hung on the rail here and there
            for z in stride(from: Float(115), through: 157, by: 2) { b.deco(.sphere, V3(s * 6.4, 1.56, z), V3(repeating: 0.18), RGB(0xF4EFE4)) }
            for z in [122, 134, 150] as [Float] { b.ring(s * 6.28, 1.08, z, r: 0.33, t: 0.13, RGB(0xE5532D), .gloss, roll: .pi / 2); for a in [0.6, 2.2, 3.8, 5.4] as [Float] { b.trim(V3(s * 6.28, 1.08 + sin(a) * 0.265, z + cos(a) * 0.265), V3(0.15, 0.15, 0.1), RGB(0xF7F3EA), .plain, .gloss, bevel: 0.03, pitch: -a) } }
        }
        b.solid(V3(-6.5, 0.4, 157), V3(6.5, 1.4, 157.2), .wood)
        // Arcade halls and stalls facing the sea
        b.shop(-32, 98, w: 16, d: 11, h: 4.4, color: RGB(0x7B4FA6), awning: RGB(0xFFD166), face: 1, pattern: .siding)
        b.shop(-12, 98, w: 10, d: 9, color: RGB(0xF4978E), awning: RGB(0x3DCCC7), face: 1, pattern: .siding, stairs: false)
        b.shop(14, 98, w: 11, d: 9, color: RGB(0x57B8C9), awning: RGB(0xE63946), face: 1, pattern: .siding, stairs: false)
        b.shop(35, 98, w: 15, d: 11, h: 4.4, color: RGB(0xF2C14E), awning: RGB(0x2D6CDF), face: 1, pattern: .siding)
        for (x, c) in [(-42, RGB(0xE63946)), (-22, RGB(0x2A9D8F)), (22, RGB(0xF4A261)), (43, RGB(0x457B9D))] as [(Float, RGB)] {
            b.block(x, 0.4, 109, 2.8, 1.1, 1.6, c, .stripes, .gloss, bevel: 0.08)
            b.block(x, 2.8, 109, 3.4, 0.18, 2.3, c, .stripes)
            for sx in [-1.3, 1.3] as [Float] { for sz in [-0.7, 0.7] as [Float] { b.post(x + sx, 0.4, 109 + sz, r: 0.05, h: 2.5, RGB(0xF4EFE4), solid: false) } }
            b.loot(x, 0.4, 106.6, 1, indoor: false)
        }
        // Carousel on the pier and the wheel at its end
        b.post(0, 0.4, 126, r: 3.2, h: 0.35, RGB(0xF4EFE4), .gloss, .checker)
        b.post(0, 0.7, 126, r: 0.6, h: 3.3, RGB(0xF2A541), .gloss)
        b.deco(.cone, V3(0, 4.6, 126), V3(7, 1.7, 7), RGB(0xE63946), .gloss, .stripes)
        for i in 0..<6 {
            let a = Float(i) * .pi / 3
            b.post(cos(a) * 2.5, 0.7, 126 + sin(a) * 2.5, r: 0.05, h: 3.2, RGB(0xFFD166), .metal, solid: false)
            b.deco(.blob, V3(cos(a) * 2.5, 1.7, 126 + sin(a) * 2.5), V3(0.45, 0.6, 1.1), b.rng.pick([RGB(0xFFFFFF), RGB(0xA2D2FF), RGB(0xFFAFCC)]), .gloss, yaw: -a)
        }
        m.ferris = V3(0, 0.4, 147)
        for s in [-1, 1] as [Float] { b.block(s * 2.2, 0.4, 147, 0.5, 1.2, 5, RGB(0xF4EFE4), .plain, .gloss, surface: .metal) }
        for x in stride(from: Float(-40.25), through: 46, by: 11.5) { b.lampPost(x, 112.6) }
        m.chests += [V3(0, 0.4, 153.5), V3(-32, 0.1, 97), V3(35, 0.1, 97)]
        m.vending += [V3(-3.5, 0.4, 104.5)]
        b.trampoline(-60, 108); b.cannonPad(58, 106, toward: V2(0.3, -1))
        b.loot(0, 0.4, 133, 1, indoor: false); b.loot(3, 0.4, 142, 2, indoor: false)
    }

    private static func culDeSac(_ b: MapBuilder) {
        let m = b.m
        b.house(-122, -92, color: RGB(0xF2D0A4), roof: RGB(0x6D4C41), doorSouth: true)
        b.house(-120, -64, color: RGB(0xA8C5DA), roof: RGB(0x4A5568), doorSouth: true)
        b.house(-96, -106, color: RGB(0xF7F1E3), roof: RGB(0xB5483A), doorSouth: true)
        b.house(-68, -96, color: RGB(0xB8D4A8), roof: RGB(0x5D5048), doorSouth: true)
        b.house(-60, -68, color: RGB(0xF4B6A6), roof: RGB(0x475B6B), doorSouth: true)
        b.house(-104, -46, color: RGB(0xFFE8A3), roof: RGB(0x7A5548), doorSouth: false)
        b.tree(-96, -80, s: 1.5)
        b.fence(-108, -100, -108, -112); b.fence(-83, -100, -83, -112); b.fence(-130, -78, -114, -78); b.fence(-70, -82, -54, -82); b.fence(-76, -112, -60, -112)
        car(b, -84, -84, RGB(0x76B041), alongX: false); car(b, -108, -86, RGB(0xE76F51), alongX: false)
        b.trampoline(-74, -106); b.trampoline(-114, -104)
        // Treehouse
        b.post(-88, -0.3, -56, r: 0.5, h: 6.6, RGB(0x7A5638), .matte, .planks)
        b.block(-88, 3, -56, 4.4, 0.22, 4.4, RGB(0xB98B5A), .planks)
        for (dx, dz, w, d) in [(0, 2.1, 4.4, 0.12), (0, -2.1, 4.4, 0.12), (2.1, 0, 0.12, 4.4)] as [(Float, Float, Float, Float)] { b.block(-88 + dx, 3.2, -56 + dz, w, 0.9, d, RGB(0xC79A63), .planks) }
        b.ramp(V3(-96.2, 0, -57), V3(-90.2, 3.2, -55), axis: 0, RGB(0xB98B5A), stairs: true)
        for i in 0..<4 { let a = Float(i) * 1.57; b.deco(.blob, V3(-88 + cos(a) * 1.6, 7, -56 + sin(a) * 1.6), V3(repeating: 3.4), RGB(0x5D9A3C), .foliage, .leaves, yaw: a) }
        b.loot(-88.9, 3.22, -57, 2)
        m.chests += [V3(-121, 0.12, -91), V3(-61, 0.12, -69)]
        // Paddling pool and garden sheds
        b.post(-52, 0, -98, r: 1.6, h: 0.4, RGB(0x4CC9F0), .gloss, .plain, surface: .plastic)
        b.block(-130, 0, -106, 3, 2.4, 2.6, RGB(0x6A994E), .planks); b.gableRoof(-130, 2.4, -106, 3, 2.6, h: 0.9, ridgeAlongX: true, RGB(0x4A5568))
    }

    private static func resort(_ b: MapBuilder) {
        let m = b.m, c = RGB(0xF3C9B8), white = RGB(0xFFF8EE), teal = RGB(0x3AAFA9)
        let x0: Float = -138, x1: Float = -94, z0: Float = 26, z1: Float = 38, fh: Float = 3.6
        b.block((x0 + x1) / 2, -0.4, 32, x1 - x0, 0.52, 14, RGB(0xE9DCC3), .checker, .gloss, surface: .stone, bevel: 0)
        for f in 0..<3 {
            let y = 0.12 + Float(f) * fh
            var back: [Opening] = [], front: [Opening] = []
            for i in 0..<5 {
                let cx = x0 + 4.4 + Float(i) * 8.8
                back.append(.window(cx, 2.4))
                front.append(i == 2 ? .door(cx, 3) : .door(cx - 1.4))
                if i != 2 { front.append(Opening(c: cx + 2, w: 2, y0: 0.8, y1: 2.3)) }
            }
            b.wall(alongX: true, at: z0, from: x0, to: x1, y: y, h: fh - 0.2, c, .plain, trim: white, .stone, f == 0 ? [.door(x0 + 8), .window(x0 + 16, 2.4), .door(x0 + 26), .window(x0 + 36, 2.4)] : back)
            b.wall(alongX: true, at: z1, from: x0, to: x1, y: y, h: fh - 0.2, c, .plain, trim: white, .stone, front)
            for x in [x0, x1] { b.wall(alongX: false, at: x, from: z0, to: z1, y: y, h: fh - 0.2, c, .plain, trim: white, .stone, [.door(32, 2.2)]) }
            for i in 1..<4 { b.wall(alongX: false, at: x0 + Float(i) * 11, from: z0, to: z1, y: y, h: fh - 0.2, t: 0.18, RGB(0xF6E7D2), .plain, trim: teal, .wood, [.door(i % 2 == 0 ? 29 : 34, 2)]) }
            // Slab above, with the gallery
            b.block((x0 + x1) / 2, y + fh - 0.2, 33, x1 - x0, 0.2, 14, white, .plain, surface: .stone, bevel: 0)
            if f < 2 {
                b.solid(V3(x0, y + fh, 39.9), V3(x1, y + fh + 1, 40), .metal)
                b.deco(.box, V3((x0 + x1) / 2, y + fh + 1, 39.95), V3(x1 - x0, 0.08, 0.1), teal, .gloss)
                for x in stride(from: x0, through: x1, by: 1.1) { b.deco(.box, V3(x, y + fh + 0.5, 39.95), V3(0.05, 1, 0.05), teal, .gloss) }
            }
            for x in stride(from: x0 + 1, through: x1 - 1, by: 10.5) where f < 3 { b.post(x, y, 39.6, r: 0.2, h: fh - 0.2, white, .gloss, surface: .stone) }
            for i in 0..<4 {
                let x = x0 + 5.5 + Float(i) * 11
                b.loot(x, y, 34, f == 2 ? 2 : 1)
                if f > 0 { b.block(x + 2, y, 28.4, 2, 0.55, 2.4, i % 2 == 0 ? teal : RGB(0xF4978E), .plain, surface: .fabric, bevel: 0.1) }
                else { b.block(x + 1.5, y, 30, 2.4, 1.05, 0.8, RGB(0x8C5E3C), .planks, bevel: 0.05) }
            }
        }
        // Roof parapet and sign
        let ry = 0.12 + 3 * fh
        for (x, z, w, d) in [((x0 + x1) / 2, z0 + 0.1, x1 - x0, 0.25), ((x0 + x1) / 2, 39.9, x1 - x0, 0.25)] as [(Float, Float, Float, Float)] { b.block(x, ry, z, w, 0.9, d, c, surface: .stone) }
        b.block(-116, ry + 0.9, 39.7, 18, 2, 0.3, teal, .plain, .gloss, surface: .metal, bevel: 0.15)
        b.block(-116, ry + 1.35, 39.9, 15, 0.9, 0.1, RGB(0xFFF1C9), .plain, .glow, solid: false)
        // Zig-zag stairs at the east end
        for f in 0..<3 {
            let y = 0.12 + Float(f) * fh, up = f % 2 == 0
            let xs = x1 + 0.3 + (up ? 0 : 1.9)
            b.ramp(V3(xs, y - 0.1, 27.4), V3(xs + 1.7, y + fh, 35.4), axis: up ? 2 : 3, RGB(0xD8CDBB), .concrete, stairs: true, surface: .stone)
            b.block(x1 + 2.1, y + fh - 0.2, up ? 36.8 : 26, 3.9, 0.2, 2.8, RGB(0xD8CDBB), .concrete, surface: .stone)
        }
        // Pools
        for (x, z, w, d) in [(-122, 54, 18, 10), (-98, 58, 12, 12)] as [(Float, Float, Float, Float)] {
            for (dx, dz, ww, dd) in [(0, d / 2, w + 0.8, 0.8), (0, -d / 2, w + 0.8, 0.8), (w / 2, 0, 0.8, d), (-w / 2, 0, 0.8, d)] as [(Float, Float, Float, Float)] {
                b.block(x + dx, 0, z + dz, ww, 0.32, dd, white, .tile, surface: .stone)
            }
            b.deco(.box, V3(x, 0.17, z), V3(w, 0.1, d), RGB(0x38BDE8), .glass)
        }
        for i in 0..<7 { b.umbrella(-136 + Float(i) * 7, 46.5, i % 2 == 0 ? RGB(0xF4A261) : RGB(0xFFFFFF)); b.block(-134.4 + Float(i) * 7, 0, 47, 0.8, 0.35, 2, white, .stripes, surface: .fabric) }
        // Water slide tower
        b.block(-86, 0, 66, 3, 4.6, 3, teal, .corrugated, .gloss, surface: .plastic)
        b.ramp(V3(-84.4, 0, 65), V3(-77, 4.6, 67), axis: 1, RGB(0xFFD166), stairs: true, surface: .plastic)
        b.ramp(V3(-98, 0.3, 65.2), V3(-87.5, 4.6, 66.8), axis: 0, RGB(0xF25F5C), .plain, surface: .plastic)
        b.loot(-86, 4.6, 66, 2, indoor: false)
        for x in [-140, -90, -128, -104] as [Float] { b.palm(x, 72) }
        for x in [-112, -84] as [Float] { b.palm(x, 47) }
        m.chests += [V3(-116, 0.12, 33), V3(-128, 0.12 + 2 * fh, 33), V3(-116, ry + 0.05, 33)]
        m.vending += [V3(-90, 0, 44)]
        b.cannonPad(-108, 74, toward: V2(1, -0.5))
    }

    private static func toyWorks(_ b: MapBuilder) {
        let m = b.m, c = RGB(0xD9573F), white = RGB(0xF7F3EA), h: Float = 7
        let x0: Float = 88, x1: Float = 128, z0: Float = -44, z1: Float = -20
        b.block(108, -0.4, -32, 40, 0.5, 24, RGB(0xB7BCC2), .tile, surface: .stone, bevel: 0)
        let big = Opening(c: 108, w: 6, y0: 0, y1: 4)
        b.wall(alongX: true, at: z1, from: x0, to: x1, y: 0.1, h: h, t: 0.4, c, .brick, trim: white, .stone, [.window(93, 4), big, .window(122, 4), Opening(c: 98, w: 5, y0: 4.6, y1: 6), Opening(c: 118, w: 5, y0: 4.6, y1: 6)])
        b.wall(alongX: true, at: z0, from: x0, to: x1, y: 0.1, h: h, t: 0.4, c, .brick, trim: white, .stone, [.door(94, 2.4), .window(104, 4), .door(122, 2.4)])
        b.wall(alongX: false, at: x0, from: z0, to: z1, y: 0.1, h: h, t: 0.4, c, .brick, trim: white, .stone, [.door(-32, 3)])
        b.wall(alongX: false, at: x1, from: z0, to: z1, y: 0.1, h: h, t: 0.4, c, .brick, trim: white, .stone, [.door(-26, 3)])
        for i in 0..<4 { // sawtooth roof
            let x = x0 + 5 + Float(i) * 10
            b.ramp(V3(x - 5, h + 0.1, z0 - 0.3), V3(x + 5, h + 2.6, z1 + 0.3), axis: 0, RGB(0x6C7A89), .corrugated, surface: .metal)
        }
        b.solid(V3(x0, h, z0), V3(x1, h + 0.12, z1), .metal)
        // Conveyors with half-built blasters
        for z in [-38, -28] as [Float] {
            b.block(108, 0.1, z, 24, 0.95, 1.5, RGB(0x39424E), .corrugated, surface: .metal)
            b.deco(.box, V3(108, 1.08, z), V3(24, 0.06, 1.2), RGB(0x1E2228))
            for i in 0..<8 { b.deco(.box, V3(98 + Float(i) * 2.9, 1.24, z), V3(0.7, 0.26, 0.24), [RGB(0xF2A541), RGB(0x24C8DB), RGB(0xE4572E)][i % 3], .gloss, yaw: Float(i)) }
        }
        for (x, z) in [(92, -41), (124, -40), (92, -24), (117, -33), (99, -33)] as [(Float, Float)] { b.crate(x, z, 1.5, y: 0.1) }
        // Mezzanine
        b.block(124, 3.3, -32, 7, 0.22, 23, RGB(0x8E9AA6), .corrugated, surface: .metal)
        b.ramp(V3(113.4, 0.1, -43.4), V3(120.5, 3.52, -41.6), axis: 0, RGB(0x8E9AA6), .corrugated, stairs: true, surface: .metal)
        b.loot(124, 3.52, -36, 2); b.loot(124, 3.52, -27, 2)
        for (x, z) in [(94, -33), (104, -33), (112, -24), (102, -41), (122, -23)] as [(Float, Float)] { b.loot(x, 0.1, z, 2) }
        // Chimneys and silos outside
        b.post(84, 0, -40, r: 1.3, h: 13, RGB(0xC9553D), .matte, .brick, surface: .stone); b.deco(.cylinder, V3(84, 12.4, -40), V3(2.8, 0.7, 2.8), white)
        for (i, z) in ([-40, -33, -26] as [Float]).enumerated() { b.post(133, 0, z, r: 2.1, h: 6, [RGB(0xF2A541), RGB(0x24C8DB), RGB(0x80B918)][i], .gloss, .corrugated, surface: .metal); b.deco(.sphere, V3(133, 6, z), V3(4.2, 2, 4.2), RGB(0xE4E7EB), .gloss) }
        b.block(108, 7.4, -19.6, 16, 1.8, 0.3, RGB(0x24C8DB), .plain, .gloss, solid: false, bevel: 0.2)
        b.block(108, 7.8, -19.4, 13, 0.9, 0.1, RGB(0xFFF1C9), .plain, .glow, solid: false)
        b.container(96, 0, -13, alongX: true, RGB(0xF2A541)); b.container(118, 0, -13, alongX: true, RGB(0x2D6CDF), open: true)
        m.chests += [V3(108, 0.1, -33), V3(125, 3.52, -31)]
        m.vending += [V3(101, 0.1, -21.2)]
    }

    private static func harbor(_ b: MapBuilder) {
        let m = b.m
        let cs = [RGB(0xE4572E), RGB(0x2D7DD2), RGB(0x97CC04), RGB(0xEEB902), RGB(0x4C9F9F), RGB(0xD65DB1)]
        var i = 0
        for (x, z, ax, stack, open) in [
            (96, 62, true, 1, false), (106, 62, true, 0, true), (118, 62, true, 1, false), (130, 64, false, 0, false),
            (94, 72, false, 0, true), (102, 72, false, 2, false), (112, 72, true, 0, false), (122, 73, false, 1, false),
            (96, 86, true, 0, false), (108, 85, false, 1, false), (116, 86, false, 0, true), (128, 86, true, 1, false),
            (98, 97, false, 1, false), (110, 98, true, 0, true), (122, 98, true, 0, false), (132, 98, false, 0, false),
        ] as [(Float, Float, Bool, Int, Bool)] {
            b.container(x, 0, z, alongX: ax, cs[i % 6], open: open); i += 1
            for k in 0..<stack { b.container(x + (k == 1 ? 0.3 : 0), 2.7 * Float(k + 1), z, alongX: ax, cs[i % 6]); i += 1 }
            b.loot(x + (ax ? 0 : 2.4), 0, z + (ax ? 2.4 : 0), i % 3 == 0 ? 1 : 0, indoor: false)
        }
        // Ramps up to the stacks
        b.ramp(V3(99.6, 0, 58.2), V3(105.6, 2.7, 60.2), axis: 1, RGB(0x8E9AA6), .corrugated, surface: .metal)
        b.block(98.2, 2.5, 59.2, 2.8, 0.2, 3, RGB(0x8E9AA6), .corrugated, surface: .metal)
        // Gantry crane
        for x in [90, 136] as [Float] { for z in [76, 82] as [Float] { b.block(x, 0, z, 0.9, 13, 0.9, RGB(0xF2A541), .plain, .gloss, surface: .metal) } }
        b.block(113, 13, 79, 50, 1.3, 2.2, RGB(0xF2A541), .corrugated, .gloss, surface: .metal)
        b.block(108, 9.5, 79, 0.12, 3.5, 0.12, RGB(0x2F3640), solid: false); b.block(108, 11.6, 79, 3, 1.4, 3, RGB(0xE4E7EB), .plain, .gloss, solid: false)
        b.container(108, 6.8, 79, alongX: true, cs[0])
        // Fishing boats on the slip
        for (x, c) in [(84, RGB(0xE63946)), (140, RGB(0x2A9D8F))] as [(Float, RGB)] {
            let y = m.ground(x, 126)
            b.block(x, y, 126, 3, 1.3, 8, c, .planks, .gloss, bevel: 0.4); b.block(x, y + 1.3, 124.5, 2, 1.7, 2.2, RGB(0xF7F3EA), .planks)
            b.post(x, y + 1.3, 127.5, r: 0.07, h: 4, RGB(0x8A623F), solid: false)
        }
        b.block(84, 0, 92, 10, 0.02, 10, RGB(0x8E9AA6), solid: false)
        m.chests += [V3(106, 0.12, 62), V3(110, 0.12, 98)]
        m.vending += [V3(88.6, 0, 68)]
        b.cannonPad(86, 104, toward: V2(-1, -0.6))
    }

    private static func camp(_ b: MapBuilder) {
        let m = b.m
        b.cabin(-22, -104, face: -1); b.cabin(12, -106, face: -1); b.cabin(-8, -134, face: 1); b.cabin(30, -132, face: 1); b.cabin(44, -112, face: 1)
        // Mess hall fire ring
        b.post(10, m.ground(10, -120), -120, r: 1.1, h: 0.4, RGB(0x8E8A84), .matte, .stone, surface: .stone)
        for i in 0..<6 { let a = Float(i) * .pi / 3; b.post(10 + cos(a) * 3.4, m.ground(10, -120) - 0.05, -120 + sin(a) * 3.4, r: 0.35, h: 0.55, RGB(0x8A623F), .matte, .planks) }
        for i in 0..<4 { b.deco(.box, V3(10, 0.55, -120), V3(1.4, 0.18, 0.18), RGB(0x6E4A30), yaw: Float(i) * 0.8) }
        // Dock and canoes
        b.block(-34, -0.35, -114, 2.6, 0.6, 14, RGB(0xB98B5A), .planks)
        for (i, x) in ([-44, -42, -26] as [Float]).enumerated() { b.block(x, m.ground(x, -109), -109, 0.9, 0.5, 4, [RGB(0xE4572E), RGB(0x2D7DD2), RGB(0xEEB902)][i], .plain, .gloss, bevel: 0.2) }
        b.deco(.box, V3(-34, -0.55, -128), V3(38, 0.06, 38), RGB(0x3E9CBF), .glass); m.pond = SIMD4(-34, -0.52, -128, 19)
        // Archery butts
        for i in 0..<4 {
            let x = 58 + Float(i) * 4, y = m.ground(x, -130)
            b.block(x, y, -130, 1.6, 1.8, 0.7, RGB(0xD9B26A), .planks, surface: .fabric)
            for (k, r) in ([1.3, 0.85, 0.4] as [Float]).enumerated() { b.deco(.sphere, V3(x, y + 1, -129.62 + Float(k) * 0.02), V3(r, r, 0.06), [RGB(0x2D7DD2), RGB(0xE63946), RGB(0xFFD166)][k]) }
        }
        // Obstacle course walls
        for (x, w) in [(-60, 4), (-64, 3), (-58, 3)] as [(Float, Float)] { b.block(x, m.ground(x, -128 + x + 60), -128 + (x + 60) * 1.6, w, 1.5, 0.35, RGB(0xB98B5A), .planks) }
        m.chests += [V3(-8, m.ground(-8, -134) + 0.12, -133), V3(-34, 0.25, -119)]
        b.loot(-34, 0.25, -112, 1, indoor: false); b.loot(10, 0, -114, 0, indoor: false)
        b.trampoline(28, -118)
    }

    private static func hills(_ b: MapBuilder) {
        let m = b.m, y = m.ground(112, -112), white = RGB(0xFBF7EF), red = RGB(0xD8432F)
        b.post(112, y - 1, -112, r: 3.6, h: 1.4, RGB(0xCFC3AE), .matte, .stone, surface: .stone)
        for i in 0..<6 {
            let r = 2.7 - Float(i) * 0.17
            b.post(112, y + 0.3 + Float(i) * 2.6, -112, r: r, h: 2.6, i % 2 == 0 ? white : red, .gloss, surface: .stone)
        }
        b.post(112, y + 15.9, -112, r: 2.6, h: 0.25, RGB(0x2F3640), .metal, surface: .metal)
        b.deco(.cylinder, V3(112, y + 17.1, -112), V3(2.4, 2.2, 2.4), RGB(0xBFE9F5), .glass)
        b.deco(.sphere, V3(112, y + 17, -112), V3(repeating: 1), RGB(0xFFF1B8), .glow)
        b.deco(.cone, V3(112, y + 19, -112), V3(3.4, 1.7, 3.4), red, .gloss)
        m.lamp = V3(112, y + 17, -112)
        b.house(128, -122, w: 11, d: 8, color: RGB(0xF7F1E3), roof: red, doorSouth: true)
        // Radio tower
        let ty = m.ground(92, -134)
        for i in 0..<7 { let s = 3 - Float(i) * 0.36; b.deco(.box, V3(92, ty + Float(i) * 2.4 + 1.2, -134), V3(s, 0.12, s), red, .metal) }
        for (dx, dz) in [(-1, -1), (1, -1), (-1, 1), (1, 1)] as [(Float, Float)] { b.post(92 + dx * 1.1, ty, -134 + dz * 1.1, r: 0.09, h: 17, dx > 0 ? red : white, .metal, solid: false) }
        b.solid(V3(90.9, ty, -135.1), V3(93.1, ty + 17, -132.9), .metal)
        for (x, z, s) in [(100, -94, 2.6), (128, -100, 2.0), (92, -112, 3.0), (118, -130, 2.2), (134, -110, 2.4), (106, -128, 1.8), (120, -90, 2.2), (84, -98, 2.0)] as [(Float, Float, Float)] {
            let gy = m.ground(x, z)
            b.deco(.blob, V3(x, gy + s * 0.25, z), V3(s * 1.5, s, s * 1.3), RGB(0x9A9A92), .matte, .stone, yaw: s * 3)
            m.world.add(Collider(kind: .cylinder, lo: V3(x - s * 0.62, gy - 1, z - s * 0.62), hi: V3(x + s * 0.62, gy + s * 0.66, z + s * 0.62), surface: .stone))
        }
        for (x, z) in [(116, -106), (98, -118), (124, -110), (108, -98)] as [(Float, Float)] { b.loot(x, m.ground(x, z), z, 1, indoor: false) }
        m.chests += [V3(112, y + 0.4, -108.6)]
        b.cannonPad(104, -104, toward: V2(-1, 1))
    }

    private static func miniGolf(_ b: MapBuilder) {
        let m = b.m, green = RGB(0x3FA34D)
        for (x, z, w, d) in [(-58, 48, 6, 12), (-46, 48, 6, 12), (-34, 48, 6, 12), (-52, 66, 14, 6), (-34, 66, 10, 6)] as [(Float, Float, Float, Float)] {
            m.paint.append(.rect(V2(x - w / 2, z - d / 2), V2(x + w / 2, z + d / 2), green))
            for (dx, dz, ww, dd) in [(0, d / 2, w + 0.3, 0.3), (-w / 2, 0, 0.3, d), (w / 2, 0, 0.3, d)] as [(Float, Float, Float, Float)] { b.block(x + dx, 0, z + dz, ww, 0.34, dd, RGB(0xE63946), .plain, .gloss) }
            b.post(x, 0, z - d * 0.3, r: 0.04, h: 2.2, RGB(0xF4EFE4), solid: false)
            b.deco(.box, V3(x + 0.4, 1.95, z - d * 0.3), V3(0.8, 0.45, 0.04), RGB(0xFFD166))
        }
        // Giant props: windmill, dinosaur, golf balls
        b.post(-46, 0, 46, r: 1.5, h: 4.2, RGB(0xF7F3EA), .matte, .siding, surface: .plastic); b.deco(.cone, V3(-46, 5, 46), V3(3.8, 1.7, 3.8), RGB(0x2D7DD2), .gloss)
        for i in 0..<4 { let a = Float(i) * .pi / 2 + 0.5; b.m.prims.append(Prim(kind: .box, pos: V3(-46 + cos(a) * 1.6, 3.8 + sin(a) * 1.6, 47.7), size: abs(cos(a)) > abs(sin(a)) ? V3(3, 0.5, 0.08) : V3(0.5, 3, 0.08), color: RGB(0xE63946))) }
        for (x, z, r) in [(-58, 58, 1.3), (-38, 58, 1.0), (-28, 54, 1.5)] as [(Float, Float, Float)] {
            b.deco(.sphere, V3(x, r * 0.85, z), V3(repeating: r * 2), RGB(0xFDFDFB), .gloss)
            m.world.add(Collider(kind: .cylinder, lo: V3(x - r * 0.85, 0, z - r * 0.85), hi: V3(x + r * 0.85, r * 1.7, z + r * 0.85), surface: .plastic))
        }
        let g = RGB(0x7BC950)
        b.deco(.blob, V3(-52, 1.9, 72), V3(4.4, 3, 2.4), g, .gloss); b.deco(.blob, V3(-55, 4, 72), V3(1.5, 3.4, 1.3), g, .gloss); b.deco(.blob, V3(-55.8, 5.5, 72), V3(2.2, 1.2, 1.3), g, .gloss)
        for (dx, dz) in [(-1, -0.7), (1, -0.7), (-1, 0.7), (1, 0.7)] as [(Float, Float)] { b.post(-52 + dx, 0, 72 + dz, r: 0.36, h: 1.6, g, .gloss, surface: .plastic) }
        b.solid(V3(-54, 0.9, 71), V3(-50, 3.1, 73), .plastic)
        for (x, z) in [(-52, 56), (-40, 62), (-46, 43)] as [(Float, Float)] { b.loot(x, 0, z, 1, indoor: false) }
        m.chests += [V3(-46, 0, 60)]
        b.trampoline(-28, 72)
    }

    private static func school(_ b: MapBuilder) {
        let m = b.m, c = RGB(0xC97B5A), white = RGB(0xF7F3EA)
        let x0: Float = 28, x1: Float = 66, z0: Float = -72, z1: Float = -58
        b.block(47, -0.4, -65, 38, 0.52, 14, RGB(0xD9D2C3), .checker, .gloss, surface: .stone, bevel: 0)
        let f: [Opening] = [.window(33, 2.6), .window(38, 2.6), .door(47, 3), .window(56, 2.6), .window(61, 2.6)]
        b.wall(alongX: true, at: z1, from: x0, to: x1, y: 0.12, h: 3.8, c, .brick, trim: white, .stone, f)
        b.wall(alongX: true, at: z0, from: x0, to: x1, y: 0.12, h: 3.8, c, .brick, trim: white, .stone, [.door(36, 2.2), .window(47, 3), .door(58, 2.2)])
        for x in [x0, x1] { b.wall(alongX: false, at: x, from: z0, to: z1, y: 0.12, h: 3.8, c, .brick, trim: white, .stone, [.door(-63.5, 2.4)]) }
        // Corridor
        b.wall(alongX: true, at: -65.6, from: x0, to: x1, y: 0.12, h: 3.8, t: 0.18, RGB(0xEFE3CF), .plain, trim: RGB(0x2D7DD2), .wood, [.door(33, 1.9), .door(47, 1.9), .door(61, 1.9)])
        for x in [41, 53] as [Float] { b.wall(alongX: false, at: x, from: z0, to: -65.6, y: 0.12, h: 3.8, t: 0.18, RGB(0xEFE3CF), .plain, trim: white, .wood, [.door(-68, 1.8)]) }
        for i in 0..<9 { b.block(34 + Float(i) * 0.62 + (i > 4 ? 14 : 0), 0.12, -65.15, 0.58, 1.9, 0.5, i % 2 == 0 ? RGB(0x2D7DD2) : RGB(0x3F8FE0), .plain, .gloss, surface: .metal) }
        b.block(47, 3.92, -65, 38.5, 0.25, 14.5, RGB(0xA8A297), .concrete, surface: .stone)
        b.block(47, 4.17, -58, 12, 1.4, 0.4, c, .brick, surface: .stone); b.block(47, 4.5, -57.75, 9, 0.7, 0.1, RGB(0xFFF1C9), .plain, .glow, solid: false)
        b.ramp(V3(66.2, 0, -72), V3(67.9, 4.17, -64.8), axis: 3, RGB(0x8E8A84), .concrete, stairs: true, surface: .stone)
        b.block(66.6, 3.90, -73, 2.6, 0.25, 2, RGB(0x8E8A84), .concrete, surface: .stone)
        for x in [34, 47, 60] as [Float] { b.loot(x, 0.12, -69, 1); b.loot(x + 3, 0.12, -62) }
        b.loot(47, 4.17, -66, 2, indoor: false)
        m.chests += [V3(47, 0.12, -69.6)]
        // Sports field
        m.paint += [.rect(V2(20, -52), V2(66, -14), RGB(0x6DAA45)), .line([V2(22, -50), V2(64, -50), V2(64, -36), V2(22, -36), V2(22, -50)], width: 0.2, RGB(0xFFFFFF)),
                    .line([V2(43, -50), V2(43, -36)], width: 0.2, RGB(0xFFFFFF))]
        for x in [23, 63] as [Float] {
            for z in [-45.5, -40.5] as [Float] { b.post(x, 0, z, r: 0.07, h: 2.4, RGB(0xFFFFFF), .gloss, surface: .metal) }
            b.block(x, 2.4, -43, 0.14, 0.14, 5.1, RGB(0xFFFFFF), .plain, .gloss, solid: false)
        }
        for i in 0..<4 { b.block(44, 0, -31.5 + Float(i) * 0.85, 16, 0.5 + Float(i) * 0.45, 0.85, RGB(0xC4CBD3), .planks, .metal, surface: .metal) }
        m.vending += [V3(29.5, 0, -56.8)]
    }

    // MARK: Dez's Workshop
    static func range() -> WorldMap {
        let ext: Float = 80
        let m = WorldMap(name: "Dez's Workshop", extent: ext, terrain: HeightField(extent: ext, step: 2) { x, z in
            7 * smooth(62, 80, abs(x)) + 7 * smooth(62, 80, abs(z))
        })
        let b = MapBuilder(m, seed: 7), wood = RGB(0xB98B5A), white = RGB(0xF7F3EA), teal = RGB(0x24C8DB), red = RGB(0xD9573F)
        m.spawn = V3(0, 0.15, 5)
        m.paint += [.rect(V2(-14, -56), V2(14, -2), RGB(0xD9C7A3)), .rect(V2(17, -56), V2(58, 0), RGB(0xCFC4A8)), .rect(V2(-58, -56), V2(-17, 0), RGB(0xD5BE97)),
                    .rect(V2(-58, 18), V2(58, 58), RGB(0x8DB255)), .rect(V2(-22, -2), V2(22, 18), RGB(0xB8B2A6))]
        // Workshop shed: open front onto the lanes
        b.block(0, -0.4, 7, 36, 0.5, 18, wood, .planks, bevel: 0)
        b.wall(alongX: true, at: 16, from: -18, to: 18, y: 0.1, h: 5, t: 0.3, red, .brick, trim: white, .stone, [.door(-10, 3), .door(10, 3), Opening(c: 0, w: 6, y0: 3.3, y1: 4.5)])
        for x in [-18, 18] as [Float] { b.wall(alongX: false, at: x, from: -2, to: 16, y: 0.1, h: 5, t: 0.3, red, .brick, trim: white, .stone, [.door(2, 3), .window(10, 4)]) }
        b.block(0, 5.1, 7, 37, 0.25, 19, RGB(0x6C7A89), .corrugated, surface: .metal)
        for x in stride(from: Float(-18), through: 18, by: 9) { b.block(x, 0.1, -2, 0.35, 5, 0.35, white, .planks); b.block(x, 4.6, 7, 0.25, 0.4, 18, wood, .planks, solid: false) }
        for x in stride(from: Float(-13.5), through: 13.5, by: 9) { for z in [2, 10] as [Float] { b.deco(.box, V3(x, 4.45, z), V3(3, 0.08, 0.3), RGB(0xFFF6DD), .glow) } }
        b.block(0, 5.6, -2.4, 17, 1.7, 0.3, teal, .plain, .gloss, solid: false, bevel: 0.2); b.block(0, 6, -2.6, 14, 0.9, 0.1, RGB(0xFFF1C9), .plain, .glow, solid: false)
        // Firing line counter
        b.block(-9, 0.1, -1.4, 14, 1.0, 0.7, wood, .planks); b.block(9, 0.1, -1.4, 14, 1.0, 0.7, wood, .planks)
        // Blaster wall: pegboards along the back
        for s in [-1, 1] as [Float] { b.block(s * 15.6, 0.1, 10, 0.3, 3.2, 9, RGB(0xE2C08D), .checker, solid: false) }
        for i in 0..<Arsenal.all.count {
            let col = i % 11, row = i / 11
            m.blasterWall.append(V3(-15 + Float(col) * 3, 0.1, 13.6 - Float(row) * 3.2))
        }
        // Lanes
        for (d, x) in [(5, -11), (10, -5.5), (20, 0), (30, 5.5), (50, 11)] as [(Float, Float)] {
            m.targets.append(RangeTarget(pos: V3(x, 1.5, -2 - d), label: "\(Int(d)) m"))
            m.paint.append(.line([V2(-13, -2 - d), V2(13, -2 - d)], width: 0.16, RGB(0xFFFFFF)))
            b.block(x, 0, -2.5 - d, 0.18, 1.1, 0.18, RGB(0x7A5638), solid: false)
        }
        for x in [-13.5, 13.5] as [Float] { b.fence(x, -56, x, -4) }
        b.block(0, 0, -57, 30, 5, 1, RGB(0xD9B26A), .planks, surface: .fabric)
        // Movers
        for (z, s, r, p) in [(-12, 2.2, 7, 0), (-20, 4.6, 9, 1), (-30, 7, 12, 2)] as [(Float, Float, Float, Float)] {
            m.targets.append(RangeTarget(pos: V3(30, 1.5, z), rail: V3(r * 2, 0, 0), speed: s, phase: p, label: ["Walk", "Run", "Slide"][Int(p)]))
            b.block(30, 0, z - 0.4, r * 2 + 1.5, 0.35, 0.3, RGB(0x39424E), .corrugated, .metal, surface: .metal)
        }
        for i in 0..<10 { let a = Float(i); m.targets.append(RangeTarget(pos: V3(-9 + a * 2, 1.2 + (a.truncatingRemainder(dividingBy: 3)) * 0.7, -9 - (a * 7).truncatingRemainder(dividingBy: 23)), radius: 0.5, popup: true, active: false)) }
        // Bounce room: targets behind baffles, reachable only off the side walls
        b.block(-24, 0, -20, 0.4, 4, 18, teal, .tile, .gloss, surface: .stone); b.block(-44, 0, -20, 0.4, 4, 18, teal, .tile, .gloss, surface: .stone)
        b.block(-34, 0, -29, 20, 4, 0.4, RGB(0xF4978E), .tile, .gloss, surface: .stone)
        b.block(-34, 0, -19, 6, 3, 0.5, RGB(0xFFD166), .planks, surface: .wood)
        m.targets.append(RangeTarget(pos: V3(-34, 1.4, -23), radius: 0.8, label: "Bank shot"))
        // Curve alley
        for i in 0..<4 { b.post(-34 + (i % 2 == 0 ? -1.6 : 1.6), 0, -36 - Float(i) * 4, r: 0.7, h: 3, i % 2 == 0 ? red : white, .gloss, surface: .plastic) }
        b.block(-34, 0, -44, 3, 2.8, 0.5, RGB(0xFFD166), .planks)
        m.targets.append(RangeTarget(pos: V3(-34, 1.4, -47), radius: 0.8, label: "Bend it"))
        // Dodge lane
        b.block(44, 0, -48, 5, 3, 1.2, red, .stripes, .gloss, bevel: 0.2)
        b.deco(.cylinder, V3(44, 1.6, -47.2), V3(0.8, 0.8, 0.8), RGB(0x22262E))
        m.paint.append(.rect(V2(38, -44), V2(50, -10), RGB(0xE8D9B5)))
        // Bot yard
        for (x, z, w, d) in [(-24, 32, 5, 1), (-8, 40, 1, 6), (10, 30, 6, 1), (24, 42, 1, 6), (0, 50, 6, 1), (-34, 46, 1, 5), (36, 32, 5, 1)] as [(Float, Float, Float, Float)] { b.block(x, 0, z, w, 1.4, d, RGB(0xE4B363), .planks) }
        for (x, z) in [(-16, 48), (16, 52), (30, 50), (-40, 34)] as [(Float, Float)] { b.crate(x, z, 1.6) }
        b.tree(-50, 40); b.tree(50, 44); b.tree(48, 26, s: 0.9); b.tree(-52, 24, s: 1.1)
        b.trampoline(-12, 26); b.trampoline(40, 40)
        m.stations = [
            Station(kind: .tutorial, pos: V3(4.5, 0.1, 5), label: "Dez's lesson"),
            Station(kind: .drill, pos: V3(-4.5, 0.1, 5), label: "60-second drill"),
            Station(kind: .tier, pos: V3(-11, 0.1, 5), label: "Tier bench"),
            Station(kind: .mods, pos: V3(11, 0.1, 5), label: "Mod bench"),
            Station(kind: .dodge, pos: V3(24, 0, -5), label: "Dodge lane"),
            Station(kind: .bots, pos: V3(0, 0, 20.5), label: "Bot yard"),
        ]
        for s in m.stations { b.post(s.pos.x, s.pos.y, s.pos.z, r: 0.4, h: 0.95, RGB(0x2F4858), .gloss, surface: .plastic); b.deco(.cylinder, s.pos + V3(0, 1.0, 0), V3(0.7, 0.12, 0.7), RGB(0xF2A541), .glow) }
        for i in 0..<40 { let a = Float(i) * 0.157 * 1.0, r: Float = 70; b.tree(cos(a) * r, sin(a) * r, s: b.rng.f(1, 1.5), pine: i % 3 == 0) }
        for _ in 0..<500 { let x = b.rng.f(-62, 62), z = b.rng.f(-62, 62); if free(m, x, z, 0.6), !paved(m, x, z) || z > 19 { b.grass(x, z) } }
        m.places = [Place(name: "Dez's Workshop", pos: V3(0, 0, 0), radius: 200)]
        return m
    }
}
