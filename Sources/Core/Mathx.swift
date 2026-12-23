import Foundation
import simd

typealias V2 = SIMD2<Float>
typealias V3 = SIMD3<Float>

/// Small deterministic generator (SplitMix64) so matches can be replayed from a seed.
struct RNG: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state = state &+ 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func f(_ a: Float = 0, _ b: Float = 1) -> Float {
        a + (b - a) * Float(next() >> 40) / Float(1 << 24)
    }
    mutating func int(_ n: Int) -> Int { n <= 0 ? 0 : Int(next() % UInt64(n)) }
    mutating func chance(_ p: Float) -> Bool { f() < p }
    mutating func pick<T>(_ a: [T]) -> T { a[int(a.count)] }
}

@inline(__always) func clampf(_ v: Float, _ a: Float, _ b: Float) -> Float { min(max(v, a), b) }
@inline(__always) func lerpf(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
@inline(__always) func lerp3(_ a: V3, _ b: V3, _ t: Float) -> V3 { a + (b - a) * t }
@inline(__always) func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = clampf((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)
}
func wrapAngle(_ a: Float) -> Float {
    var r = a.truncatingRemainder(dividingBy: 2 * .pi)
    if r > .pi { r -= 2 * .pi }
    if r < -.pi { r += 2 * .pi }
    return r
}
@inline(__always) func safeNormalize(_ v: V3, _ fallback: V3 = V3(0, 0, -1)) -> V3 {
    let l = simd_length(v)
    return l > 1e-5 ? v / l : fallback
}
/// Yaw 0 faces -z; positive yaw turns left, matching SceneKit's euler angles.
func direction(yaw: Float, pitch: Float) -> V3 {
    V3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))
}
func yawPitch(_ d: V3) -> (yaw: Float, pitch: Float) {
    (atan2(-d.x, -d.z), atan2(d.y, max(1e-5, sqrt(d.x * d.x + d.z * d.z))))
}
func rightOf(yaw: Float) -> V3 { V3(cos(yaw), 0, -sin(yaw)) }
func flat(_ v: V3) -> V3 { V3(v.x, 0, v.z) }
func flatDistance(_ a: V3, _ b: V3) -> Float { simd_length(flat(a - b)) }

/// Closest approach between segment p0-p1 and segment q0-q1: distance and the parameter along p.
func segmentDistance(_ p0: V3, _ p1: V3, _ q0: V3, _ q1: V3) -> (dist: Float, t: Float) {
    let d1 = p1 - p0, d2 = q1 - q0, r = p0 - q0
    let a = simd_dot(d1, d1), e = simd_dot(d2, d2), f = simd_dot(d2, r)
    var s: Float = 0, t: Float = 0
    if a <= 1e-8 && e <= 1e-8 { return (simd_length(r), 0) }
    if a <= 1e-8 {
        t = clampf(f / e, 0, 1)
    } else {
        let c = simd_dot(d1, r)
        if e <= 1e-8 {
            s = clampf(-c / a, 0, 1)
        } else {
            let b = simd_dot(d1, d2), den = a * e - b * b
            s = den > 1e-8 ? clampf((b * f - c * e) / den, 0, 1) : 0
            t = (b * s + f) / e
            if t < 0 { t = 0; s = clampf(-c / a, 0, 1) }
            else if t > 1 { t = 1; s = clampf((b - c) / a, 0, 1) }
        }
    }
    return (simd_length((p0 + d1 * s) - (q0 + d2 * t)), s)
}
