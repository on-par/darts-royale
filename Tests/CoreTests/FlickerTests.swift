import XCTest
import simd
@testable import DartsCore

/// Two faces on the same plane, facing the same way, in different colours: the picture flips between them as you move.
final class FlickerTests: XCTestCase {
    private struct Clash { var a: Prim, b: Prim, at: V3, axis: Int, area: Float }

    private func clashes(_ m: WorldMap) -> [Clash] {
        let boxes = m.prims.filter { $0.kind == .box && abs($0.yaw) < 1e-4 }
        var cells: [SIMD2<Int32>: [Int]] = [:]
        func span(_ p: Prim) -> (lo: SIMD2<Int32>, hi: SIMD2<Int32>) {
            func c(_ v: Float) -> Int32 { Int32((v / 4).rounded(.down)) }
            return (SIMD2(c(p.pos.x - p.size.x / 2), c(p.pos.z - p.size.z / 2)), SIMD2(c(p.pos.x + p.size.x / 2), c(p.pos.z + p.size.z / 2)))
        }
        var out: [Clash] = [], seen = Set<SIMD2<Int32>>()
        for (i, p) in boxes.enumerated() {
            let s = span(p)
            for x in s.lo.x...s.hi.x { for z in s.lo.y...s.hi.y {
                for j in cells[SIMD2(x, z)] ?? [] where seen.insert(SIMD2(Int32(i), Int32(j))).inserted {
                    let q = boxes[j]
                    if simd_length(V3(p.color.r - q.color.r, p.color.g - q.color.g, p.color.b - q.color.b)) < 0.05 && p.pattern == q.pattern { continue }
                    for axis in 0..<3 { for side in [-1, 1] as [Float] {
                        let fp = p.pos[axis] + side * p.size[axis] / 2, fq = q.pos[axis] + side * q.size[axis] / 2
                        if abs(fp - fq) > 0.002 { continue }
                        let u = (axis + 1) % 3, v = (axis + 2) % 3
                        func overlap(_ k: Int) -> (Float, Float) { (max(p.pos[k] - p.size[k] / 2, q.pos[k] - q.size[k] / 2), min(p.pos[k] + p.size[k] / 2, q.pos[k] + q.size[k] / 2)) }
                        let a = overlap(u), b = overlap(v)
                        guard a.1 - a.0 > 0.03, b.1 - b.0 > 0.03 else { continue }
                        var at = V3.zero; at[axis] = fp; at[u] = (a.0 + a.1) / 2; at[v] = (b.0 + b.1) / 2
                        // Buried inside something else, or facing the ground: nobody sees it
                        var out1 = at; out1[axis] += side * 0.03
                        if out1.y < m.ground(at.x, at.z) + (axis == 1 && side < 0 ? 0.3 : 0) { continue }
                        if boxes.contains(where: { o in (0..<3).allSatisfy { abs(out1[$0] - o.pos[$0]) < o.size[$0] / 2 } }) { continue }
                        out.append(Clash(a: p, b: q, at: at, axis: axis, area: (a.1 - a.0) * (b.1 - b.0)))
                    } }
                }
            } }
            for x in s.lo.x...s.hi.x { for z in s.lo.y...s.hi.y { cells[SIMD2(x, z), default: []].append(i) } }
        }
        return out
    }

    func testNoTwoColoursShareAPlane() {
        for m in [WorldTests.marlow, Maps.range()] {
            let c = clashes(m).filter { $0.area > 0.1 }        // slivers in corners are too small to notice
            for k in c.sorted(by: { $0.area > $1.area }).prefix(40) { print("clash \(m.name) axis \(k.axis) at \(k.at) area \(k.area) sizes \(k.a.size) \(k.b.size)") }
            XCTAssertEqual(c.count, 0, "\(m.name): \(c.count) pairs of faces will flicker")
        }
    }
}
