import Foundation
import simd

/// sRGB colour, 0...1.
struct RGB { var r: Float, g: Float, b: Float
    init(_ hex: Int) { r = Float((hex >> 16) & 255) / 255; g = Float((hex >> 8) & 255) / 255; b = Float(hex & 255) / 255 }
    init(_ r: Float, _ g: Float, _ b: Float) { self.r = r; self.g = g; self.b = b }
    func scaled(_ s: Float) -> RGB { RGB(min(1, r * s), min(1, g * s), min(1, b * s)) }
}

/// Procedural surface pattern, evaluated in the world shader.
enum Pattern: Int { case plain, siding, brick, planks, shingle, tile, concrete, corrugated, stripes, windows, leaves, checker, paving, bark, gravel, stone, grip, ribs }
enum Finish: Int, CaseIterable { case matte, gloss, metal, glow, foliage, glass }

/// A renderer-neutral visual primitive. `pos` is the centre.
struct Prim {
    /// `frustum`: a cylinder `size.x` across at the foot and `size.z` at the top; `axis` 1 hollows the top. `torus`: a ring `size.x` across, its tube `size.y` thick.
    /// `car`: see `Mesh.car`.
    enum Kind { case box, cylinder, cone, sphere, gableX, gableZ, ramp, blob, grass, frustum, torus, car }
    var kind: Kind
    var pos: V3, size: V3
    var yaw: Float = 0
    var color: RGB
    var pattern: Pattern = .plain
    var finish: Finish = .matte
    var bevel: Float = 0.03
    var axis: UInt8 = 0
    /// Turned about x, then about z, before `yaw`. Only boxes, cylinders, frustums and rings lean.
    var pitch: Float = 0, roll: Float = 0
}

struct LootSpot { var pos: V3; var quality: Int; var indoor: Bool }
struct Place { var name: String; var pos: V3; var radius: Float }

enum StationKind { case drill, tier, bots, dodge, mods, tutorial }
struct Station { var kind: StationKind; var pos: V3; var label: String }

struct RangeTarget {
    var pos: V3
    var radius: Float = 0.55
    var rail = V3.zero          // full travel vector
    var speed: Float = 0
    var phase: Float = 0
    var downFor: Float = 0
    var popup = false           // only active in a drill
    var active = true
    var label = ""
    func at(_ t: Float) -> V3 {
        speed == 0 ? pos : pos + rail * (0.5 * sin(phase + t * speed * 2 / max(0.1, simd_length(rail))))
    }
}

/// What to paint on the ground texture.
enum GroundPaint {
    case road([V2], width: Float)
    case path([V2], width: Float, RGB)
    case rect(V2, V2, RGB)
    case disc(V2, Float, RGB)
    case line([V2], width: Float, RGB)
}

final class WorldMap {
    let name: String
    let extent: Float
    let world: CollisionWorld
    var prims: [Prim] = []
    var paint: [GroundPaint] = []
    var loot: [LootSpot] = []
    var chests: [V3] = []
    var vending: [V3] = []
    var places: [Place] = []
    /// Where mist pools: x and z of its middle, the height of the ground under it, and how far out it reaches.
    var mist: SIMD4<Float>?
    /// A pond flat enough to mirror: x and z of its middle, the height of its surface, and half its width.
    var pond: SIMD4<Float>?
    static let seaLevel: Float = -0.95
    /// Only maps this large have the sea round them.
    var hasSea: Bool { extent > 100 }
    /// The one stretch of water that is drawn as a mirror for a camera at `p`: its height, and 1 for the sea, 2 for the pond, 0 for none.
    /// One mirror a frame is all the budget allows, and the pond is the one you are looking at when you stand near it.
    func mirror(from p: V3) -> SIMD2<Float> {
        if let w = pond, simd_length(V2(p.x - w.x, p.z - w.z)) < w.w + 70, p.y > w.y { return SIMD2(w.y, 2) }
        return hasSea && p.y > Self.seaLevel ? SIMD2(Self.seaLevel, 1) : .zero
    }
    var trampolines: [V3] = []
    var cannons: [(pos: V3, vel: V3)] = []
    var stations: [Station] = []
    var targets: [RangeTarget] = []
    var blasterWall: [V3] = []
    var spawn = V3(0, 0, 0)
    var ferris: V3?
    var lamp: V3?
    lazy var nav = NavGrid(self)

    init(name: String, extent: Float, terrain: HeightField) {
        self.name = name; self.extent = extent
        world = CollisionWorld(terrain: terrain, extent: extent)
    }
    func place(at p: V3) -> Place? {
        places.filter { flatDistance($0.pos, p) < $0.radius }.min { flatDistance($0.pos, p) < flatDistance($1.pos, p) }
    }
    func ground(_ x: Float, _ z: Float) -> Float { world.terrain.height(x, z) }
}

struct Opening { var c: Float, w: Float, y0: Float, y1: Float
    static func door(_ c: Float, _ w: Float = 1.9) -> Opening { Opening(c: c, w: w, y0: 0, y1: 2.4) }
    static func window(_ c: Float, _ w: Float = 1.6) -> Opening { Opening(c: c, w: w, y0: 1.0, y1: 2.2) }
}

/// Emits matching colliders and visuals so what you see is what a foam ball bounces off.
final class MapBuilder {
    let m: WorldMap
    var rng: RNG
    init(_ m: WorldMap, seed: UInt64) { self.m = m; rng = RNG(seed) }

    func solid(_ lo: V3, _ hi: V3, _ s: Surface) { m.world.add(Collider(lo: lo, hi: hi, surface: s)) }

    /// Box standing on y.
    func block(_ x: Float, _ y: Float, _ z: Float, _ w: Float, _ h: Float, _ d: Float, _ c: RGB,
               _ p: Pattern = .plain, _ f: Finish = .matte, solid isSolid: Bool = true, surface: Surface = .wood, bevel: Float = 0.03, yaw: Float = 0) {
        m.prims.append(Prim(kind: .box, pos: V3(x, y + h / 2, z), size: V3(w, h, d), yaw: yaw, color: c, pattern: p, finish: f, bevel: bevel))
        if isSolid { solid(V3(x - w / 2, y, z - d / 2), V3(x + w / 2, y + h, z + d / 2), surface) }
    }
    func post(_ x: Float, _ y: Float, _ z: Float, r: Float, h: Float, _ c: RGB, _ f: Finish = .matte, _ p: Pattern = .plain, solid isSolid: Bool = true, surface: Surface = .wood) {
        m.prims.append(Prim(kind: .cylinder, pos: V3(x, y + h / 2, z), size: V3(r * 2, h, r * 2), color: c, pattern: p, finish: f))
        if isSolid { m.world.add(Collider(kind: .cylinder, lo: V3(x - r, y, z - r), hi: V3(x + r, y + h, z + r), surface: surface)) }
    }
    func deco(_ k: Prim.Kind, _ p: V3, _ s: V3, _ c: RGB, _ f: Finish = .matte, _ pat: Pattern = .plain, yaw: Float = 0) {
        m.prims.append(Prim(kind: k, pos: p, size: s, yaw: yaw, color: c, pattern: pat, finish: f))
    }

    // MARK: Dressing. None of it has a collider, and none of it rolls the dice: a detail must never move loot or stop a dart.

    /// A box you can see and nothing else.
    func trim(_ p: V3, _ s: V3, _ c: RGB, _ pat: Pattern = .plain, _ f: Finish = .matte, bevel: Float = 0, yaw: Float = 0, pitch: Float = 0, roll: Float = 0) {
        m.prims.append(Prim(kind: .box, pos: p, size: s, yaw: yaw, color: c, pattern: pat, finish: f, bevel: bevel, pitch: pitch, roll: roll))
    }
    /// A round bar from a to b, `r` thick at a and `r1` at b.
    func bar(_ a: V3, _ b: V3, r: Float, r1: Float? = nil, _ c: RGB, _ f: Finish = .matte, _ pat: Pattern = .plain) {
        let d = b - a, l = simd_length(d); guard l > 1e-4 else { return }
        m.prims.append(Prim(kind: .frustum, pos: (a + b) / 2, size: V3(r * 2, l, (r1 ?? r) * 2), yaw: atan2(d.x, d.z), color: c, pattern: pat, finish: f, bevel: 0, pitch: acos(clampf(d.y / l, -1, 1))))
    }
    /// Upright and round: `r0` at the foot, `r1` at the top. `hollow` 1 scoops a bowl out of the top, 2 a straight-sided basin.
    func turned(_ x: Float, _ y: Float, _ z: Float, r0: Float, r1: Float, h: Float, _ c: RGB, _ f: Finish = .matte, _ pat: Pattern = .plain, hollow: UInt8 = 0, bevel: Float = 0.02) {
        m.prims.append(Prim(kind: .frustum, pos: V3(x, y + h / 2, z), size: V3(r0 * 2, h, r1 * 2), color: c, pattern: pat, finish: f, bevel: bevel, axis: hollow))
    }
    /// A ring lying flat at height y, `r` to its outer edge, `t` thick.
    func ring(_ x: Float, _ y: Float, _ z: Float, r: Float, t: Float, _ c: RGB, _ f: Finish = .matte, _ pat: Pattern = .plain, pitch: Float = 0, roll: Float = 0) {
        m.prims.append(Prim(kind: .torus, pos: V3(x, y, z), size: V3(r * 2, t, r * 2), color: c, pattern: pat, finish: f, pitch: pitch, roll: roll))
    }
    /// The same every time for the same place, 0..<1: variety without the dice.
    func hash(_ x: Float, _ z: Float, _ k: Float = 0) -> Float { let v = sin(x * 12.9898 + z * 78.233 + k * 37.719) * 43758.547; return v - v.rounded(.down) }

    /// Wall along x (alongX) or z between a and b, with trimmed openings. `plinth` adds a course of stone along the foot.
    func wall(alongX: Bool, at k: Float, from a: Float, to b: Float, y: Float, h: Float, t: Float = 0.24, _ c: RGB, _ p: Pattern, trim: RGB, _ s: Surface = .wood, _ openings: [Opening] = [], plinth: RGB? = nil) {
        let ph: Float = 0.42
        func foot(_ u0: Float, _ u1: Float, _ top: Float) { if let k = plinth, top >= ph { piece(u0, u1, 0.004, ph, k, .stone, thick: t + 0.08, solid: false) } }
        func piece(_ u0: Float, _ u1: Float, _ v0: Float, _ v1: Float, _ col: RGB, _ pat: Pattern, thick: Float, solid sol: Bool) {
            guard u1 - u0 > 0.02, v1 - v0 > 0.02 else { return }
            let c0 = (u0 + u1) / 2
            if alongX { block(c0, y + v0, k, u1 - u0, v1 - v0, thick, col, pat, solid: sol, surface: s, bevel: 0) }
            else { block(k, y + v0, c0, thick, v1 - v0, u1 - u0, col, pat, solid: sol, surface: s, bevel: 0) }
        }
        var u = a
        for o in openings.sorted(by: { $0.c < $1.c }) {
            let l = o.c - o.w / 2, r = o.c + o.w / 2
            piece(u, l, 0, h, c, p, thick: t, solid: true); foot(u, l, h)
            piece(l, r, 0, o.y0, c, p, thick: t, solid: true); foot(l, r, o.y0 - 0.12)
            piece(l, r, o.y1, h, c, p, thick: t, solid: true)
            // The trim stands a little proud of the opening on every side. Flush with the wall's cut ends, the two colours would share a plane and flicker.
            let tt = t + 0.1, f: Float = 0.11, lip: Float = 0.02
            piece(l - f, l + lip, o.y0, o.y1 - lip, trim, .plain, thick: tt, solid: false)
            piece(r - lip, r + f, o.y0, o.y1 - lip, trim, .plain, thick: tt, solid: false)
            piece(l - f, r + f, o.y1 - lip, o.y1 + f, trim, .plain, thick: tt, solid: false)
            if o.y0 > 0 { piece(l - f, r + f, o.y0 - f, o.y0 + lip, trim, .plain, thick: tt + 0.12, solid: false) }
            // A drip cap over the head, an apron under the sill, and a worn stone threshold in a doorway
            if o.y1 + f + 0.06 < h { piece(l - f - 0.05, r + f + 0.05, o.y1 + f, o.y1 + f + 0.05, trim, .plain, thick: tt + 0.1, solid: false) }
            if o.y0 > 0.3 { piece(l - f + 0.05, r + f - 0.05, o.y0 - f - 0.07, o.y0 - f, trim.scaled(0.9), .plain, thick: tt + 0.04, solid: false) }
            if o.y0 <= 0 { piece(l + lip, r - lip, 0, 0.03, RGB(0x9C968A), .stone, thick: t + 0.16, solid: false) }
            u = r
        }
        piece(u, b, 0, h, c, p, thick: t, solid: true); foot(u, b, h)
    }

    func ramp(_ lo: V3, _ hi: V3, axis: UInt8, _ c: RGB, _ p: Pattern = .planks, stairs: Bool = false, surface: Surface = .wood) {
        m.world.add(Collider(kind: .ramp, lo: lo, hi: hi, axis: axis, surface: surface))
        if stairs {
            let n = max(2, Int((hi.y - lo.y) / 0.24))
            for i in 0..<n {
                let f0 = Float(i) / Float(n), f1 = Float(i + 1) / Float(n), top = lo.y + (hi.y - lo.y) * f1
                var a = lo, b = hi
                b.y = top
                switch axis {
                case 0: a.x = lo.x + (hi.x - lo.x) * f0
                case 1: b.x = hi.x - (hi.x - lo.x) * f0
                case 2: a.z = lo.z + (hi.z - lo.z) * f0
                default: b.z = hi.z - (hi.z - lo.z) * f0
                }
                a.y = max(lo.y, top - 0.6)
                // Steps overlap, in two shades. Every other one is a touch smaller, so their sides never share a plane and flicker.
                if i % 2 == 1 {
                    a.y += 0.015
                    if axis < 2 { a.z += 0.015; b.z -= 0.015 } else { a.x += 0.015; b.x -= 0.015 }
                    switch axis { case 0: b.x -= 0.015; case 1: a.x += 0.015; case 2: b.z -= 0.015; default: a.z += 0.015 }
                }
                m.prims.append(Prim(kind: .box, pos: (a + b) / 2, size: b - a, color: i % 2 == 0 ? c : c.scaled(0.93), pattern: p, bevel: 0.02))
            }
        } else {
            m.prims.append(Prim(kind: .ramp, pos: (lo + hi) / 2, size: hi - lo, color: c, pattern: p, axis: axis))
        }
    }

    func loot(_ x: Float, _ y: Float, _ z: Float, _ q: Int = 0, indoor: Bool = true) { m.loot.append(LootSpot(pos: V3(x, y, z), quality: q, indoor: indoor)) }

    // MARK: Prefabs

    func gableRoof(_ x: Float, _ y: Float, _ z: Float, _ w: Float, _ d: Float, h: Float, ridgeAlongX: Bool, _ c: RGB, edge: RGB = RGB(0xF7F3EA)) {
        let o: Float = 0.5
        let W = w + o * 2, D = d + o * 2
        // Gutters along the eaves, bargeboards up the gable ends, and a cap on the ridge
        let run = ridgeAlongX ? D / 2 : W / 2, len = ridgeAlongX ? W : D, slope = (run * run + h * h).squareRoot(), tilt = atan2(h, run)
        for s in [-1, 1] as [Float] {
            if ridgeAlongX {
                trim(V3(x, y + 0.005, z + s * (D / 2 + 0.035)), V3(len + 0.1, 0.13, 0.13), edge, bevel: 0.03)
                for e in [-1, 1] as [Float] { trim(V3(x + e * (W / 2 + 0.02), y + h / 2 + 0.035, z + s * run / 2), V3(0.06, 0.2, slope + 0.12), edge, pitch: s * tilt) }
            } else {
                trim(V3(x + s * (W / 2 + 0.035), y + 0.005, z), V3(0.13, 0.13, len + 0.1), edge, bevel: 0.03)
                for e in [-1, 1] as [Float] { trim(V3(x + s * run / 2, y + h / 2 + 0.035, z + e * (D / 2 + 0.02)), V3(slope + 0.12, 0.2, 0.06), edge, roll: -s * tilt) }
            }
        }
        trim(V3(x, y + h + 0.01, z), ridgeAlongX ? V3(len + 0.08, 0.09, 0.26) : V3(0.26, 0.09, len + 0.08), c.scaled(0.78), bevel: 0.03)
        m.prims.append(Prim(kind: ridgeAlongX ? .gableX : .gableZ, pos: V3(x, y + h / 2, z), size: V3(W, h, D), color: c, pattern: .shingle))
        let lo = V3(x - W / 2, y, z - D / 2), hi = V3(x + W / 2, y + h, z + D / 2)
        if ridgeAlongX {
            m.world.add(Collider(kind: .ramp, lo: lo, hi: V3(hi.x, hi.y, z), axis: 2, surface: .wood))
            m.world.add(Collider(kind: .ramp, lo: V3(lo.x, lo.y, z), hi: hi, axis: 3, surface: .wood))
        } else {
            m.world.add(Collider(kind: .ramp, lo: lo, hi: V3(x, hi.y, hi.z), axis: 0, surface: .wood))
            m.world.add(Collider(kind: .ramp, lo: V3(x, lo.y, lo.z), hi: hi, axis: 1, surface: .wood))
        }
    }

    func house(_ x: Float, _ z: Float, w: Float = 13, d: Float = 9, color: RGB, roof: RGB, doorSouth: Bool) {
        let y = m.ground(x, z), h: Float = 3.1, white = RGB(0xF7F3EA)
        let x0 = x - w / 2, x1 = x + w / 2, z0 = z - d / 2, z1 = z + d / 2
        block(x, y - 0.4, z, w + 0.3, 0.52, d + 0.3, RGB(0xB4AA9A), .stone, surface: .wood, bevel: 0.02)
        let fy = y + 0.12
        let front: [Opening] = [.window(x - w * 0.32, 1.9), .door(x), .window(x + w * 0.32, 1.9)]
        let back: [Opening] = [.window(x - w * 0.3), .door(x + w * 0.22)]
        wall(alongX: true, at: doorSouth ? z1 : z0, from: x0, to: x1, y: fy, h: h, color, .siding, trim: white, .wood, front)
        wall(alongX: true, at: doorSouth ? z0 : z1, from: x0, to: x1, y: fy, h: h, color, .siding, trim: white, .wood, back)
        wall(alongX: false, at: x0, from: z0, to: z1, y: fy, h: h, color, .siding, trim: white, .wood, [.window(z)])
        wall(alongX: false, at: x1, from: z0, to: z1, y: fy, h: h, color, .siding, trim: white, .wood, [.window(z)])
        let ix = x + w * 0.08
        wall(alongX: false, at: ix, from: z0, to: z1, y: fy, h: h, t: 0.16, RGB(0xEFE3CF), .plain, trim: white, .wood, [.door(z + (doorSouth ? -1 : 1) * d * 0.22, 1.8)])
        block(x, fy + h, z, w, 0.14, d, RGB(0xEDE6D8), surface: .wood)
        gableRoof(x, fy + h + 0.14, z, w, d, h: 2.7, ridgeAlongX: true, roof)
        block(x + w * 0.3, fy + h + 0.6, z - 1.4, 0.9, 3.0, 0.9, RGB(0xA6553F), .brick, surface: .stone)
        // Chimney cap and pot
        trim(V3(x + w * 0.3, fy + h + 3.65, z - 1.4), V3(1.08, 0.12, 1.08), RGB(0xB9B2A4), .stone, bevel: 0.02)
        turned(x + w * 0.3, fy + h + 3.71, z - 1.4, r0: 0.2, r1: 0.15, h: 0.42, RGB(0xB8623F), hollow: 1)
        // Corner boards, a frieze under the eaves, and a vent in each gable
        for cx in [x0, x1] { for cz in [z0, z1] { trim(V3(cx, fy + (h + 0.14) / 2, cz), V3(0.34, h + 0.14, 0.34), white, bevel: 0.02) } }
        for cz in [z0, z1] { trim(V3(x, fy + h - 0.1, cz), V3(w - 0.3, 0.18, 0.3), white) }
        for e in [-1, 1] as [Float] {
            trim(V3(x + e * (w / 2 + 0.5), fy + h + 1.05, z), V3(0.07, 0.62, 0.62), white, bevel: 0.02)
            for k in 0..<4 { trim(V3(x + e * (w / 2 + 0.53), fy + h + 0.87 + Float(k) * 0.12, z), V3(0.05, 0.05, 0.48), RGB(0x5B5F66)) }
        }
        // Shutters in the roof's colour beside every window, and flower boxes under the two at the front
        let zf = doorSouth ? z1 : z0, zb = doorSouth ? z0 : z1, out: Float = doorSouth ? 1 : -1
        func shutters(alongX: Bool, at k: Float, _ c: Float, _ ww: Float, _ side: Float) {
            for e in [-1, 1] as [Float] {
                let u = c + e * (ww / 2 + 0.36), v = k + side * 0.15
                trim(alongX ? V3(u, fy + 1.6, v) : V3(v, fy + 1.6, u), alongX ? V3(0.42, 1.26, 0.045) : V3(0.045, 1.26, 0.42), roof.scaled(1.15), bevel: 0.012)
                for q in [-0.32, 0.32] as [Float] { trim(alongX ? V3(u, fy + 1.6 + q, v + side * 0.028) : V3(v + side * 0.028, fy + 1.6 + q, u), alongX ? V3(0.36, 0.07, 0.02) : V3(0.02, 0.07, 0.36), roof.scaled(0.95)) }
            }
        }
        for cx in [x - w * 0.32, x + w * 0.32] {
            shutters(alongX: true, at: zf, cx, 1.9, out)
            trim(V3(cx, fy + 0.7, zf + out * 0.36), V3(1.7, 0.2, 0.24), white, bevel: 0.03)
            trim(V3(cx, fy + 0.8, zf + out * 0.36), V3(1.6, 0.06, 0.16), RGB(0x4E8B3F))
            for i in 0..<5 { deco(.sphere, V3(cx - 0.64 + Float(i) * 0.32, fy + 0.87 + 0.04 * hash(cx, Float(i)), zf + out * 0.36), V3(repeating: 0.15), [RGB(0xF25F5C), RGB(0xF7D046), RGB(0xF4F1EA), RGB(0xC77DDB)][Int(hash(cx, z, Float(i)) * 3.99)]) }
        }
        shutters(alongX: true, at: zb, x - w * 0.3, 1.6, -out)
        shutters(alongX: false, at: x0, z, 1.6, -1); shutters(alongX: false, at: x1, z, 1.6, 1)
        // Porch
        let pz = doorSouth ? z1 + 1.1 : z0 - 1.1, s: Float = doorSouth ? 1 : -1
        block(x, y - 0.32, pz, 5, 0.42, 2.2, RGB(0xC9B28E), .planks)      // a hair below the floor it runs into
        for sx in [-2.3, 2.3] as [Float] {
            post(x + sx, fy, pz + s * 0.9, r: 0.09, h: 2.6, white)
            trim(V3(x + sx, fy + 0.07, pz + s * 0.9), V3(0.3, 0.18, 0.3), white, bevel: 0.03); trim(V3(x + sx, fy + 2.5, pz + s * 0.9), V3(0.28, 0.12, 0.28), white, bevel: 0.03)
            trim(V3(x + sx, fy + 2.5, pz - s * 0.1), V3(0.12, 0.16, 1.9), white)
            bar(V3(x + sx - (sx > 0 ? 0.5 : -0.5), fy + 2.44, pz + s * 0.9), V3(x + sx, fy + 2.0, pz + s * 0.9), r: 0.035, white)
        }
        trim(V3(x, fy + 2.5, pz + s * 0.9), V3(4.5, 0.16, 0.12), white)
        block(x, fy + 2.6, pz, 5.4, 0.16, 2.5, roof, .shingle)
        for (dx, dz, ww, dd) in [(0, s * 1.27, 5.48, 0.05), (-2.72, 0, 0.05, 2.5), (2.72, 0, 0.05, 2.5)] as [(Float, Float, Float, Float)] { trim(V3(x + dx, fy + 2.66, pz + dz), V3(ww, 0.13, dd), white) }
        // A lamp over the door
        trim(V3(x, fy + 2.55, zf + out * 0.85), V3(0.04, 0.1, 0.04), RGB(0x2F3640), .plain, .metal); deco(.sphere, V3(x, fy + 2.42, zf + out * 0.85), V3(0.2, 0.22, 0.2), RGB(0xFFF1C9), .glow)
        // Furniture
        let sofa = rng.pick([RGB(0x3E7CB1), RGB(0xD96C4A), RGB(0x6A8F5B)])
        block(x0 + 1.9, fy, z, 0.95, 0.45, 2.3, sofa, .plain, surface: .fabric, bevel: 0.12)
        block(x0 + 1.4, fy, z, 0.3, 0.95, 2.3, sofa.scaled(0.9), .plain, surface: .fabric, bevel: 0.1)
        block(x1 - 0.7, fy, z + 1.2, 0.8, 0.95, 3, white, .plain, .gloss, surface: .stone)
        deco(.cylinder, V3(x0 + 3.6, fy + 0.02, z), V3(3, 0.03, 3), rng.pick([RGB(0xE8B04B), RGB(0x7FB7BE), RGB(0xD98C8C)]))
        loot(x - w * 0.22, fy, z + 1.6); loot(x + w * 0.3, fy, z - 1.6); loot(x + w * 0.2, fy, z + 2.2, 1)
        // Mailbox and shrubs
        post(x - 4, y, pz + s * 2.6, r: 0.05, h: 1, white)
        block(x - 4, y + 1, pz + s * 2.6, 0.26, 0.17, 0.5, RGB(0x2F6DB5), .plain, .gloss, solid: false, bevel: 0.01)
        m.prims.append(Prim(kind: .cylinder, pos: V3(x - 4, y + 1.16, pz + s * 2.6), size: V3(0.26, 0.5, 0.26), color: RGB(0x2F6DB5), finish: .gloss, pitch: .pi / 2))
        trim(V3(x - 3.855, y + 1.24, pz + s * 2.5), V3(0.02, 0.16, 0.07), RGB(0xE5383B), .plain, .gloss); trim(V3(x - 4, y + 0.98, pz + s * 2.6), V3(0.1, 0.05, 0.3), white)
        for sx in [-w * 0.42, w * 0.42] as [Float] { bush(x + sx, doorSouth ? z1 + 0.8 : z0 - 0.8) }
    }

    func shop(_ x: Float, _ z: Float, w: Float, d: Float, h: Float = 4, color: RGB, awning: RGB, face: Float, pattern: Pattern = .brick, stairs: Bool = true) {
        // face +1: front looks south, -1: north
        let y = m.ground(x, z) + 0.1, white = RGB(0xFBF6EC)
        let x0 = x - w / 2, x1 = x + w / 2, zf = z + face * d / 2, zb = z - face * d / 2
        block(x, y - 0.5, z, w, 0.5, d, RGB(0xCFC3AE), .tile, surface: .stone)
        let foot = RGB(0xB9B1A2), iron = RGB(0x2F3640)
        wall(alongX: true, at: zf, from: x0, to: x1, y: y, h: h, color, pattern, trim: white, .stone,
             [Opening(c: x - w * 0.28, w: w * 0.3, y0: 0.7, y1: 2.6), .door(x + w * 0.06, 2), Opening(c: x + w * 0.33, w: w * 0.2, y0: 0.7, y1: 2.6)], plinth: foot)
        wall(alongX: true, at: zb, from: x0, to: x1, y: y, h: h, color, pattern, trim: white, .stone, [.door(x - w * 0.25)], plinth: foot)
        wall(alongX: false, at: x0, from: min(zf, zb), to: max(zf, zb), y: y, h: h, color, pattern, trim: white, .stone, [.window(z)], plinth: foot)
        wall(alongX: false, at: x1, from: min(zf, zb), to: max(zf, zb), y: y, h: h, color, pattern, trim: white, .stone, [.window(z)], plinth: foot)
        // Pilasters on the front corners, boards on the back ones
        for cx in [x0, x1] {
            trim(V3(cx, y + (h + 0.24) / 2, zf), V3(0.5, h + 0.24, 0.5), white, bevel: 0.02)
            trim(V3(cx, y + 0.27, zf), V3(0.6, 0.54, 0.6), foot, .stone, bevel: 0.03); trim(V3(cx, y + h - 0.1, zf), V3(0.6, 0.16, 0.6), white, bevel: 0.03)
            trim(V3(cx, y + (h - 0.06) / 2, zb), V3(0.36, h - 0.06, 0.36), white, bevel: 0.02)
        }
        // Cornice with dentils under the roof slab, and a step at the door
        trim(V3(x, y + h - 0.21, zf + face * 0.15), V3(w - 0.52, 0.08, 0.1), white)
        let teeth = Int((w - 0.9) / 0.42)
        for i in 0..<teeth { trim(V3(x + (Float(i) - Float(teeth - 1) / 2) * 0.42, y + h - 0.1, zf + face * 0.17), V3(0.2, 0.14, 0.12), white) }
        for cx in [x0, x1] { trim(V3(cx + (cx < x ? -0.15 : 0.15), y + h - 0.12, z), V3(0.1, 0.2, d - 0.52), white) }
        trim(V3(x + w * 0.06, y - 0.065, zf + face * 0.42), V3(2.5, 0.07, 0.6), foot, .stone, bevel: 0.02)
        // Gravel on the roof, with two vents tucked into the front corners
        trim(V3(x, y + h + 0.26, z - face * 0.03), V3(w - 0.34, 0.02, d - 0.22), RGB(0x9D988C), .gravel)
        for cx in [x0 + 0.55, x1 - 0.55] { turned(cx, y + h + 0.25, zf - face * 0.55, r0: 0.09, r1: 0.09, h: 0.5, RGB(0xC4CBD3), .metal); deco(.cone, V3(cx, y + h + 0.82, zf - face * 0.55), V3(0.34, 0.16, 0.34), RGB(0xC4CBD3), .metal) }
        // A downpipe at each side, behind the pilaster
        for cx in [x0 - 0.2, x1 + 0.2] {
            let pz = zf - face * 0.62
            bar(V3(cx, y - 0.02, pz), V3(cx, y + h + 0.05, pz), r: 0.05, iron, .metal)
            trim(V3(cx, y + h + 0.1, pz), V3(0.2, 0.2, 0.2), iron, .plain, .metal, bevel: 0.02)
            for k in [0.6, h - 0.7] as [Float] { trim(V3(cx - (cx < x ? -0.06 : 0.06), y + k, pz), V3(0.16, 0.05, 0.14), iron, .plain, .metal) }
        }
        // A meter box and a louvre on the east wall
        trim(V3(x1 + 0.17, y + 1.35, zf - face * 1.7), V3(0.12, 0.5, 0.4), RGB(0xAEB6BF), .plain, .metal, bevel: 0.02)
        trim(V3(x1 + 0.14, y + h - 0.75, zb + face * 1.4), V3(0.06, 0.4, 0.55), white, bevel: 0.01)
        for k in 0..<3 { trim(V3(x1 + 0.17, y + h - 0.86 + Float(k) * 0.11, zb + face * 1.4), V3(0.04, 0.05, 0.45), RGB(0x5B5F66)) }
        block(x, y + h, z, w + 0.3, 0.25, d + 0.3, RGB(0xA8A297), .concrete, surface: .stone)
        // Parapet, cornice, sign, awning
        for (px, pz, pw, pd) in [(x, zf, w + 0.5, Float(0.3)), (x0, z, Float(0.3), d + 0.4), (x1, z, Float(0.3), d + 0.4)] {
            block(px, y + h + 0.25, pz, pw, 0.8, pd, color.scaled(1.05), pattern, surface: .stone)
            block(px, y + h + 1.05, pz, pw + 0.16, 0.12, pd + 0.16, white, solid: false)
        }
        block(x, y + 3.05, zf + face * 0.2, w * 0.62, 0.7, 0.18, awning, .plain, .gloss, solid: false, bevel: 0.08)
        block(x, y + 3.2, zf + face * 0.31, w * 0.5, 0.36, 0.05, white, .plain, .glow, solid: false, bevel: 0.05)
        m.prims.append(Prim(kind: .ramp, pos: V3(x, y + 2.72, zf + face * 0.95), size: V3(w * 0.92, 0.45, 1.6), color: awning, pattern: .stripes, axis: face > 0 ? 3 : 2))
        // The awning's valance and stays, rails round the sign, and two lamps bent over it
        trim(V3(x, y + 2.4, zf + face * 1.745), V3(w * 0.92, 0.22, 0.03), awning, .stripes)
        for e in [-1, 1] as [Float] { bar(V3(x + e * w * 0.445, y + 2.0, zf + face * 0.14), V3(x + e * w * 0.445, y + 2.5, zf + face * 1.62), r: 0.025, iron, .metal) }
        trim(V3(x, y + 3.02, zf + face * 0.21), V3(w * 0.62 + 0.1, 0.06, 0.24), white, bevel: 0.015)
        for e in [-1, 1] as [Float] {
            let lx = x + e * w * 0.19, top = y + h + 0.9
            bar(V3(lx, top - 0.25, zf + face * 0.15), V3(lx, top, zf + face * 0.5), r: 0.02, iron, .metal); bar(V3(lx, top, zf + face * 0.5), V3(lx, top - 0.22, zf + face * 0.7), r: 0.02, iron, .metal)
            turned(lx, top - 0.36, zf + face * 0.7, r0: 0.14, r1: 0.03, h: 0.14, iron, .metal, bevel: 0)
        }
        // Counter and shelves
        block(x + w * 0.2, y, z - face * d * 0.12, 0.9, 1.0, d * 0.45, RGB(0x8C5E3C), .planks, bevel: 0.05)
        block(x0 + 0.5, y, z - face * 0.5, 0.6, 2.0, d * 0.4, RGB(0xC79A63), .planks)
        for i in 0..<5 { block(x0 + 0.62, y + 0.5 + Float(i % 2) * 0.75, z - face * 0.5 + (Float(i) - 2) * d * 0.075, 0.34, 0.3, 0.34, rng.pick([RGB(0xE4572E), RGB(0x17BEBB), RGB(0xFFC914), RGB(0x76B041)]), .plain, .gloss, solid: false, bevel: 0.06) }
        loot(x - w * 0.12, y, z, 1); loot(x + w * 0.38, y, z - face * 1.5); loot(x - w * 0.3, y, z + face * 1.8)
        if stairs {
            // Exterior stairs up the back to the roof
            let len: Float = 7, sw: Float = 1.7, zz = zb - face * (sw / 2 + 0.12)
            ramp(V3(x1 - 1 - len, y - 0.2, zz - sw / 2), V3(x1 - 1, y + h + 0.25, zz + sw / 2), axis: 0, RGB(0x8E8A84), .concrete, stairs: true, surface: .stone)
            block(x1 - 0.2, y + h - 0.02, zz, 1.7, 0.25, sw, RGB(0x8E8A84), .concrete, surface: .stone)
            loot(x, y + h + 0.25, z, 2, indoor: false)
        }
    }

    func tree(_ x: Float, _ z: Float, s: Float = 1, pine: Bool = false) {
        let y = m.ground(x, z)
        if pine {
            trunk(x, y - 0.3, z, r: 0.2 * s, h: 2.2 * s, RGB(0x6E4A30), top: 0.6)
            let g = rng.pick([RGB(0x2F6B45), RGB(0x3A7A4C), RGB(0x27603F)])
            for i in 0..<4 {
                let f = Float(i)
                deco(.cone, V3(x, y + (2.0 + f * 1.25) * s, z), V3((3.6 - f * 0.75) * s, 2.3 * s, (3.6 - f * 0.75) * s), g.scaled(1 + f * 0.07), .foliage, .leaves, yaw: rng.f(0, 3))
            }
        } else {
            let bark = RGB(0x7A5638)
            trunk(x, y - 0.3, z, r: 0.22 * s, h: 3.0 * s, bark, top: 0.72)
            let g = rng.pick([RGB(0x5C8A40), RGB(0x6C9444), RGB(0x4E7D40), RGB(0x8A9E46)])
            for i in 0..<5 {
                let a = Float(i) * 1.26 + rng.f(0, 0.6), r: Float = i == 0 ? 0 : 1.05 * s
                let at = V3(x + cos(a) * r, y + (i == 0 ? 4.6 : rng.f(3.2, 4.1)) * s, z + sin(a) * r)
                deco(.blob, at, V3(repeating: (i == 0 ? 2.9 : rng.f(2.0, 2.6)) * s), g.scaled(rng.f(0.92, 1.1)), .foliage, .leaves, yaw: rng.f(0, 6))
                // A bough into each clump of leaves
                let from = V3(x, y + (i == 0 ? 2.5 : 1.75 + 0.2 * Float(i)) * s, z)
                bar(from, from + (at - from) * (i == 0 ? 0.75 : 0.82), r: (i == 0 ? 0.15 : 0.1) * s, r1: 0.045 * s, bark.scaled(0.96), .matte, .bark)
            }
        }
    }
    /// A trunk that swells into the ground and narrows upward. The collider is the plain post it always was.
    func trunk(_ x: Float, _ y: Float, _ z: Float, r: Float, h: Float, _ c: RGB, top: Float) {
        m.world.add(Collider(kind: .cylinder, lo: V3(x - r, y, z - r), hi: V3(x + r, y + h, z + r), surface: .wood))
        turned(x, y, z, r0: r * 1.18, r1: r * top, h: h, c, .matte, .bark, bevel: 0)
        turned(x, y + 0.12, z, r0: r * 1.9, r1: r * 1.12, h: 0.28 + r, c.scaled(0.93), .matte, .bark, bevel: 0)
    }
    func palm(_ x: Float, _ z: Float) {
        let y = m.ground(x, z), h = rng.f(5, 6.8)
        m.world.add(Collider(kind: .cylinder, lo: V3(x - 0.17, y - 0.3, z - 0.17), hi: V3(x + 0.17, y - 0.3 + h, z + 0.17), surface: .wood))
        turned(x, y - 0.3, z, r0: 0.24, r1: 0.13, h: h, RGB(0xA0805A), .matte, .bark, bevel: 0)
        for k in 1..<Int(h / 0.7) { let f = Float(k) * 0.7 / h; ring(x, y - 0.3 + Float(k) * 0.7, z, r: lerpf(0.24, 0.13, f) + 0.035, t: 0.07, RGB(0x8C6E4C), .matte, .bark) }
        for i in 0..<9 {
            let a = Float(i) / 9 * 2 * .pi
            for k in 0..<3 {
                let f = Float(k), r = 0.5 + f * 0.8
                deco(.blob, V3(x + cos(a) * r, y + h - 0.32 + 0.35 - f * f * 0.24, z + sin(a) * r), V3(0.34 - f * 0.05, 0.1, 1.15), RGB(0x5E9C42).scaled(1 - f * 0.06), .foliage, .leaves, yaw: .pi / 2 - a)
            }
        }
        for a in [0, 2, 4] as [Float] { deco(.sphere, V3(x + cos(a) * 0.22, y + h - 0.45, z + sin(a) * 0.22), V3(repeating: 0.26), RGB(0x8A5A34)) }
    }
    func bush(_ x: Float, _ z: Float, s: Float = 1) {
        let y = m.ground(x, z)
        deco(.blob, V3(x, y + 0.4 * s, z), V3(1.5, 1.15, 1.5) * s, RGB(0x4E8B3F).scaled(rng.f(0.9, 1.15)), .foliage, .leaves, yaw: rng.f(0, 6))
        deco(.blob, V3(x + 0.55 * s, y + 0.3 * s, z + 0.3 * s), V3(1, 0.85, 1) * s, RGB(0x5C9A48), .foliage, .leaves, yaw: rng.f(0, 6))
        let fl = rng.pick([RGB(0xF7D046), RGB(0xF25F5C), RGB(0xF4F1EA), RGB(0xC77DDB)])
        for _ in 0..<4 { let a = rng.f(0, 6.28); deco(.sphere, V3(x + cos(a) * 0.62 * s, y + rng.f(0.4, 0.8) * s, z + sin(a) * 0.62 * s), V3(repeating: 0.14), fl) }
    }
    func grass(_ x: Float, _ z: Float) {
        deco(.grass, V3(x, m.ground(x, z), z), V3(1.1, rng.f(0.3, 0.55), 1.1), RGB(0x86B049).scaled(rng.f(0.85, 1.15)), .foliage, .plain, yaw: rng.f(0, 6))
    }
    func fence(_ x0: Float, _ z0: Float, _ x1: Float, _ z1: Float, _ c: RGB = RGB(0xF4EFE4)) {
        let alongX = abs(x1 - x0) > abs(z1 - z0), len = alongX ? abs(x1 - x0) : abs(z1 - z0)
        let n = Int(len / 0.42), y = m.ground((x0 + x1) / 2, (z0 + z1) / 2)
        for i in 0...n {
            let t = Float(i) / Float(max(1, n)), px = lerpf(x0, x1, t), pz = lerpf(z0, z1, t)
            if i % 6 == 0 || i == n {      // a square post with a cap, then five pickets
                trim(V3(px, m.ground(px, pz) + 0.6, pz), V3(0.15, 1.2, 0.15), c, bevel: 0.015); trim(V3(px, m.ground(px, pz) + 1.23, pz), V3(0.21, 0.06, 0.21), c, bevel: 0.02)
            } else { deco(.box, V3(px, m.ground(px, pz) + 0.52, pz), alongX ? V3(0.2, 1.04, 0.05) : V3(0.05, 1.04, 0.2), c) }
        }
        for ry in [0.32, 0.78] as [Float] {
            deco(.box, V3((x0 + x1) / 2, y + ry, (z0 + z1) / 2), alongX ? V3(len, 0.09, 0.08) : V3(0.08, 0.09, len), c.scaled(0.94))
        }
        solid(V3(min(x0, x1) - 0.06, y - 0.5, min(z0, z1) - 0.06), V3(max(x0, x1) + 0.06, y + 1.04, max(z0, z1) + 0.06), .wood)
    }
    func container(_ x: Float, _ y: Float, _ z: Float, alongX: Bool, _ c: RGB, open: Bool = false) {
        let L: Float = 7, W: Float = 2.7, H: Float = 2.7
        let w = alongX ? L : W, d = alongX ? W : L
        if open {
            let t: Float = 0.14
            block(x, y, z, alongX ? w - 0.02 : w - 0.04, 0.12, alongX ? d - 0.04 : d - 0.02, c.scaled(0.7), .planks, surface: .metal)      // just inside the walls, or the two flicker
            block(x, y + H - t, z, w, t, d, c, .corrugated, .gloss, surface: .metal)
            if alongX { for s in [-1, 1] as [Float] { block(x, y, z + s * (W / 2 - t / 2), L, H, t, c, .corrugated, .gloss, surface: .metal) } }
            else { for s in [-1, 1] as [Float] { block(x + s * (W / 2 - t / 2), y, z, t, H, L, c, .corrugated, .gloss, surface: .metal) } }
            loot(x, y + 0.12, z, 1)
        } else {
            block(x, y, z, w, H, d, c, .corrugated, .gloss, surface: .metal, bevel: 0.04)
        }
        for sx in [-1, 1] as [Float] { for sz in [-1, 1] as [Float] {
            deco(.box, V3(x + sx * (w / 2 - 0.05), y + H / 2, z + sz * (d / 2 - 0.05)), V3(0.16, H + 0.04, 0.16), c.scaled(0.75), .gloss)
        } }
        // Rails along the top and bottom of the long sides, and at one end the doors: a seam, four lock rods and their handles
        for s in [-1, 1] as [Float] { for k in [0.07, H - 0.07] as [Float] {
            trim(alongX ? V3(x, y + k, z + s * (W / 2 + 0.012)) : V3(x + s * (W / 2 + 0.012), y + k, z), alongX ? V3(L - 0.3, 0.14, 0.05) : V3(0.05, 0.14, L - 0.3), c.scaled(0.75), .plain, .gloss)
        } }
        if !open {
            let e = L / 2 + 0.012, steel = RGB(0xC4CBD3)
            func at(_ u: Float, _ v: Float, _ out: Float = 0) -> V3 { alongX ? V3(x + e + out, y + v, z + u) : V3(x + u, y + v, z + e + out) }
            trim(at(0, H / 2), alongX ? V3(0.03, H - 0.3, 0.05) : V3(0.05, H - 0.3, 0.03), c.scaled(0.6), .plain, .gloss)
            for u in [-0.95, -0.35, 0.35, 0.95] as [Float] { bar(at(u, 0.16, 0.03), at(u, H - 0.16, 0.03), r: 0.025, steel, .metal); trim(at(u + (u < 0 ? 0.09 : -0.09), 1.15, 0.05), alongX ? V3(0.03, 0.04, 0.22) : V3(0.22, 0.04, 0.03), steel, .plain, .metal) }
        }
    }
    func crate(_ x: Float, _ z: Float, _ s: Float = 1.1, y: Float? = nil) {
        let gy = y ?? m.ground(x, z)
        block(x, gy, z, s, s, s, RGB(0xC08F55), .planks, bevel: 0.03)
        let dark = RGB(0x9A6D3C), k = s / 2 + 0.013, run = (s - 0.3) * 1.36
        for e in [-1, 1] as [Float] { deco(.box, V3(x, gy + s / 2 + e * (s / 2 - 0.07), z), V3(s + 0.05, 0.13, s + 0.05), dark) }
        // Battens up the corners and a brace across each side
        for ex in [-1, 1] as [Float] { for ez in [-1, 1] as [Float] { trim(V3(x + ex * (s / 2 - 0.05), gy + s / 2, z + ez * (s / 2 - 0.05)), V3(0.15, s - 0.27, 0.15), dark.scaled(1.06), bevel: 0.01) } }
        for e in [-1, 1] as [Float] {
            trim(V3(x + e * k, gy + s / 2, z), V3(0.03, 0.12, run), dark, pitch: e * .pi / 4)
            trim(V3(x, gy + s / 2, z + e * k), V3(run, 0.12, 0.03), dark, roll: e * .pi / 4)
        }
    }
    func lampPost(_ x: Float, _ z: Float) {
        let y = m.ground(x, z)
        let iron = RGB(0x2F4858)
        m.world.add(Collider(kind: .cylinder, lo: V3(x - 0.08, y, z - 0.08), hi: V3(x + 0.08, y + 3.6, z + 0.08), surface: .metal))
        // A stepped foot, a fluted base, a shaft that narrows, and a globe in a cup under a little roof
        turned(x, y - 0.05, z, r0: 0.25, r1: 0.23, h: 0.17, iron, .metal)
        turned(x, y + 0.12, z, r0: 0.17, r1: 0.1, h: 0.62, iron, .metal, bevel: 0)
        ring(x, y + 0.74, z, r: 0.125, t: 0.07, iron, .metal)
        turned(x, y + 0.74, z, r0: 0.075, r1: 0.05, h: 2.72, iron, .metal, bevel: 0)
        ring(x, y + 3.42, z, r: 0.09, t: 0.06, iron, .metal)
        turned(x, y + 3.44, z, r0: 0.05, r1: 0.17, h: 0.16, iron, .metal, hollow: 1, bevel: 0)
        deco(.sphere, V3(x, y + 3.8, z), V3(repeating: 0.5), RGB(0xFFF1C9), .glow)
        turned(x, y + 4.02, z, r0: 0.2, r1: 0.04, h: 0.13, iron, .metal, bevel: 0); deco(.sphere, V3(x, y + 4.18, z), V3(repeating: 0.08), iron, .metal)
    }
    func bench(_ x: Float, _ z: Float, alongX: Bool) {
        let y = m.ground(x, z)
        solid(V3(x - (alongX ? 0.9 : 0.275), y, z - (alongX ? 0.275 : 0.9)), V3(x + (alongX ? 0.9 : 0.275), y + 0.45, z + (alongX ? 0.275 : 0.9)), .wood)
        // Slats on two iron ends. u runs along the seat, v from back to front
        let wood = RGB(0xB5713F), iron = RGB(0x2F3640)
        func at(_ u: Float, _ h: Float, _ v: Float) -> V3 { alongX ? V3(x + u, y + h, z + v) : V3(x + v, y + h, z + u) }
        func size(_ u: Float, _ h: Float, _ v: Float) -> V3 { alongX ? V3(u, h, v) : V3(v, h, u) }
        for (i, v) in ([-0.17, -0.05, 0.07, 0.19] as [Float]).enumerated() { trim(at(0, 0.43, v), size(1.8, 0.04, 0.105), wood.scaled(0.94 + 0.12 * hash(x + Float(i), z)), bevel: 0.012) }
        for (i, h) in ([0.6, 0.74, 0.88] as [Float]).enumerated() { trim(at(0, h, -0.27 - 0.03 * Float(i)), size(1.8, 0.11, 0.035), wood.scaled(0.94 + 0.12 * hash(x, z + Float(i))), bevel: 0.012, pitch: alongX ? -0.2 : 0, roll: alongX ? 0 : 0.2) }
        for u in [-0.8, 0.8] as [Float] {
            trim(at(u, 0.205, 0.2), size(0.05, 0.41, 0.06), iron, .plain, .metal); trim(at(u, 0.39, -0.01), size(0.05, 0.04, 0.48), iron, .plain, .metal)
            bar(at(u, 0, -0.2), at(u, 0.97, -0.35), r: 0.03, iron, .metal)
            trim(at(u, 0.66, -0.03), size(0.06, 0.035, 0.52), iron, .plain, .metal, bevel: 0.012); trim(at(u, 0.54, 0.2), size(0.04, 0.24, 0.04), iron, .plain, .metal)
        }
    }
    func umbrella(_ x: Float, _ z: Float, _ c: RGB) {
        let y = m.world.ground(x, z, maxY: 2).y
        post(x, y, z, r: 0.05, h: 2.3, RGB(0xF4EFE4), solid: false)
        deco(.cone, V3(x, y + 2.35, z), V3(2.9, 0.75, 2.9), c, .matte, .stripes)
        turned(x, y - 0.02, z, r0: 0.26, r1: 0.2, h: 0.1, RGB(0xD9DEE4)); deco(.sphere, V3(x, y + 2.76, z), V3(repeating: 0.12), RGB(0xF4EFE4))
    }
    func trampoline(_ x: Float, _ z: Float) {
        let y = m.ground(x, z)
        m.world.add(Collider(kind: .cylinder, lo: V3(x - 1.5, y, z - 1.5), hi: V3(x + 1.5, y + 0.45, z + 1.5), surface: .fabric, bouncy: true))
        // A padded ring round the mat, on bent steel legs
        ring(x, y + 0.38, z, r: 1.62, t: 0.2, RGB(0x2D6CDF), .gloss)
        deco(.cylinder, V3(x, y + 0.4, z), V3(2.9, 0.05, 2.9), RGB(0x22262E))
        ring(x, y + 0.3, z, r: 1.5, t: 0.06, RGB(0xD9DEE4), .metal)
        for i in 0..<6 { let a = Float(i) * .pi / 3, o = V3(cos(a), 0, sin(a)); bar(V3(x, y + 0.3, z) + o * 1.44, V3(x, y, z) + o * 1.56, r: 0.035, RGB(0xD9DEE4), .metal) }
        m.trampolines.append(V3(x, y + 0.45, z))
    }
    func cannonPad(_ x: Float, _ z: Float, toward: V2) {
        let y = m.ground(x, z), d = simd_normalize(toward)
        deco(.cylinder, V3(x, y + 0.08, z), V3(2.6, 0.16, 2.6), RGB(0xF2A541), .gloss)
        deco(.cylinder, V3(x, y + 0.14, z), V3(1.9, 0.12, 1.9), RGB(0x24C8DB), .glow)
        for i in 0..<3 {
            let f = Float(i) * 0.5 - 0.5
            deco(.box, V3(x + d.x * f, y + 0.22, z + d.y * f), V3(0.9, 0.04, 0.16), RGB(0xFFFFFF), .glow, yaw: atan2(-d.x, -d.y))
        }
        m.cannons.append((V3(x, y, z), V3(d.x * 17, 16, d.y * 17)))
    }
    func cabin(_ x: Float, _ z: Float, face: Float) {
        let y = m.ground(x, z) + 0.12, w: Float = 7.5, d: Float = 6, h: Float = 2.8, c = RGB(0x9B6A43), t = RGB(0x4E7A51)
        block(x, y - 0.8, z, w + 0.2, 0.8, d + 2, RGB(0x8A623F), .planks)
        let zf = z + face * d / 2, zb = z - face * d / 2
        wall(alongX: true, at: zf, from: x - w / 2, to: x + w / 2, y: y, h: h, c, .planks, trim: t, .wood, [.door(x - 1), .window(x + 2)])
        wall(alongX: true, at: zb, from: x - w / 2, to: x + w / 2, y: y, h: h, c, .planks, trim: t, .wood, [.window(x + 1.6), .door(x - 2)])
        for s in [-1, 1] as [Float] { wall(alongX: false, at: x + s * w / 2, from: z - d / 2, to: z + d / 2, y: y, h: h, c, .planks, trim: t, .wood, [.window(z)]) }
        block(x, y + h, z, w, 0.12, d, RGB(0x8A623F), .planks)
        gableRoof(x, y + h + 0.12, z, w, d, h: 2.2, ridgeAlongX: false, RGB(0x3F6B53), edge: t)
        // Log posts at the corners, a stone stack through the roof and a lantern by the door
        for cx in [x - w / 2, x + w / 2] { for cz in [zf, zb] { turned(cx, y - 0.02, cz, r0: 0.2, r1: 0.18, h: h + 0.1, RGB(0x7A5236), .matte, .bark, bevel: 0) } }
        trim(V3(x + 2.2, y + h + 1.5, z - face * 1.3), V3(0.8, 2.0, 0.8), RGB(0x9A948A), .stone, bevel: 0.04); trim(V3(x + 2.2, y + h + 2.54, z - face * 1.3), V3(0.96, 0.1, 0.96), RGB(0x86817A), .stone, bevel: 0.02)
        trim(V3(x - 2.3, y + 2.2, zf + face * 0.2), V3(0.06, 0.06, 0.2), RGB(0x2F3640), .plain, .metal); deco(.sphere, V3(x - 2.3, y + 2.05, zf + face * 0.3), V3(0.18, 0.24, 0.18), RGB(0xFFE2A8), .glow)
        block(x + 2.6, y, z - face * 1.2, 1.2, 0.5, 2.2, RGB(0xC94F4F), surface: .fabric, bevel: 0.08)
        loot(x, y, z); loot(x + 1.2, y, z + 1.4 * face, 1)
    }
}

// MARK: - Navigation

/// Ground-level walkability grid with weighted A*. Upper floors are for players who like the view.
final class NavGrid {
    let n: Int, extent: Float
    private(set) var open: [Bool]
    private(set) var h: [Float]
    private var near: [Float]
    private var g: [Float], from: [Int32], stamp: [Int32], closed: [Int32]
    private var gen: Int32 = 0
    private var heap: [(Float, Int32)] = []

    init(_ m: WorldMap) {
        extent = m.extent; n = Int(m.extent * 2)
        let c = n * n
        open = .init(repeating: false, count: c); h = .init(repeating: 0, count: c); near = .init(repeating: 0, count: c)
        g = .init(repeating: 0, count: c); from = .init(repeating: 0, count: c)
        stamp = .init(repeating: 0, count: c); closed = .init(repeating: 0, count: c)
        for j in 2..<(n - 2) { for i in 2..<(n - 2) {
            let x = Float(i) + 0.5 - extent, z = Float(j) + 0.5 - extent
            let t = m.ground(x, z), gy = m.world.ground(x, z, maxY: max(t, -0.2) + 0.7, pad: 0).y
            var ok = gy > -0.45
            m.world.query(x - 0.45, z - 0.45, x + 0.45, z + 0.45) { cl in
                if ok, cl.lo.y < gy + 1.7, cl.contains(x, z, pad: 0.42), cl.top(x, z) > gy + 0.52 { ok = false }
            }
            open[j * n + i] = ok; h[j * n + i] = gy
        } }
        for j in 2..<(n - 2) { for i in 2..<(n - 2) where open[j * n + i] {
            var k: Float = 0
            for (a, b) in [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, -1), (1, -1), (-1, 1)] where !open[(j + b) * n + i + a] { k += 0.35 }
            near[j * n + i] = k
        } }
        keepMainland()
    }
    /// Keep only the largest connected region so nobody is sent to an unreachable courtyard.
    private func keepMainland() {
        var label = [Int32](repeating: 0, count: n * n), best: Int32 = 0, bestCount = 0, next: Int32 = 1
        for s in 0..<(n * n) where open[s] && label[s] == 0 {
            var stack = [s], count = 0
            label[s] = next
            while let c = stack.popLast() {
                count += 1
                for d in [1, -1, n, -n] {
                    let k = c + d
                    if k >= 0, k < n * n, open[k], label[k] == 0, abs(h[k] - h[c]) < 0.62 { label[k] = next; stack.append(k) }
                }
            }
            if count > bestCount { bestCount = count; best = next }
            next += 1
        }
        for i in 0..<(n * n) where label[i] != best { open[i] = false }
    }
    func cell(_ p: V3) -> Int {
        let i = max(0, min(n - 1, Int(p.x + extent))), j = max(0, min(n - 1, Int(p.z + extent)))
        return j * n + i
    }
    func point(_ c: Int) -> V3 { V3(Float(c % n) + 0.5 - extent, h[c], Float(c / n) + 0.5 - extent) }
    func nearestOpen(_ p: V3, within r: Int = 14) -> Int? {
        let c = cell(p)
        if open[c] { return c }
        let ci = c % n, cj = c / n
        var best: Int?, bd = Float.infinity
        for k in 1...r {
            for j in max(0, cj - k)...min(n - 1, cj + k) { for i in max(0, ci - k)...min(n - 1, ci + k) where max(abs(i - ci), abs(j - cj)) == k && open[j * n + i] {
                let d = Float((i - ci) * (i - ci) + (j - cj) * (j - cj))
                if d < bd { bd = d; best = j * n + i }
            } }
            if best != nil { return best }
        }
        return best
    }
    /// Straight walk check on the grid.
    func walkable(_ a: V3, _ b: V3) -> Bool {
        let d = b - a, steps = max(1, Int(flatDistance(a, b) / 0.45))
        var last = h[cell(a)]
        for k in 0...steps {
            let c = cell(a + d * (Float(k) / Float(steps)))
            if !open[c] || h[c] - last > 0.62 || near[c] > 1.0 { return false }
            last = h[c]
        }
        return true
    }
    func path(from a: V3, to b: V3, limit: Int = 9000) -> [V3] {
        guard let s = nearestOpen(a), let e = nearestOpen(b), s != e else { return [] }
        gen += 1
        heap.removeAll(keepingCapacity: true)
        let ei = e % n, ej = e / n
        func est(_ c: Int) -> Float { let dx = Float(abs(c % n - ei)), dz = Float(abs(c / n - ej)); return (max(dx, dz) + 0.414 * min(dx, dz)) * 1.35 }
        g[s] = 0; from[s] = -1; stamp[s] = gen
        push((est(s), Int32(s)))
        var bestC = s, bestE = est(s), count = 0
        while let (_, c32) = pop() {
            let c = Int(c32)
            if closed[c] == gen { continue }
            closed[c] = gen
            if c == e { bestC = c; break }
            let ec = est(c)
            if ec < bestE { bestE = ec; bestC = c }
            count += 1
            if count > limit { break }
            for (dx, dz) in [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1)] {
                let k = c + dz * n + dx
                guard k >= 0, k < n * n, open[k], closed[k] != gen, h[k] - h[c] < 0.62 else { continue }
                if dx != 0 && dz != 0 && (!open[c + dx] || !open[c + dz * n]) { continue }
                let ng = g[c] + (dx != 0 && dz != 0 ? 1.414 : 1) + near[k]
                if stamp[k] != gen || ng < g[k] {
                    g[k] = ng; from[k] = c32; stamp[k] = gen
                    push((ng + est(k), Int32(k)))
                }
            }
        }
        var out: [V3] = [], c = Int32(bestC)
        while c >= 0 { out.append(point(Int(c))); c = from[Int(c)] }
        return out.reversed()
    }
    private func push(_ e: (Float, Int32)) {
        heap.append(e)
        var i = heap.count - 1
        while i > 0 { let p = (i - 1) / 2; if heap[p].0 <= heap[i].0 { break }; heap.swapAt(p, i); i = p }
    }
    private func pop() -> (Float, Int32)? {
        guard let top = heap.first else { return nil }
        let last = heap.removeLast()
        if !heap.isEmpty {
            heap[0] = last
            var i = 0
            while true {
                let l = 2 * i + 1, r = l + 1
                var m = i
                if l < heap.count && heap[l].0 < heap[m].0 { m = l }
                if r < heap.count && heap[r].0 < heap[m].0 { m = r }
                if m == i { break }
                heap.swapAt(m, i); i = m
            }
        }
        return top
    }
}
