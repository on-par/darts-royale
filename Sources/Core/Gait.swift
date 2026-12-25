import simd

/// The shape of a stride, apart from any skeleton. `t` is where a limb is in its cycle, 0 to 1.
enum Gait {
    /// A foot, planted for the first `stance` of the cycle. `along` runs from 0.5 (ahead) to -0.5 (behind), `tip` is heel up when negative.
    static func foot(_ t: Float, stance: Float, run: Float) -> (along: Float, lift: Float, tip: Float) {
        let off = 0.75 + 0.55 * run
        if t < stance {
            let u = t / stance
            return (0.5 - u, 0, u < 0.18 ? 0.30 * (1 - u / 0.18) : u > 0.6 ? -(u - 0.6) / 0.4 * off : 0)
        }
        let u = (t - stance) / (1 - stance)
        return (smooth(0, 1, u) - 0.5, sin(.pi * pow(u, 0.75)) * (0.07 + 0.13 * run) + run * 0.24 * sin(.pi * min(1, u * 1.35)),
                u < 0.55 ? lerpf(-off, -0.2, u / 0.55) : lerpf(-0.2, 0.30, (u - 0.55) / 0.45))
    }
    /// Hips are lowest over each planted foot and highest between them: one unbroken wave, -0.5 to 0.5, two to a stride.
    static func bob(_ phase: Float, stance: Float) -> Float { -0.5 * cos((phase - stance / 2) * 4 * .pi) }

    /// Metres one crawl cycle covers, and the share of it a hand or knee stays down.
    static let crawlStride: Float = 0.7, crawlStance: Float = 0.55
    /// A hand or knee while crawling: metres ahead of its rest, and off the ground.
    static func crawl(_ t: Float) -> (along: Float, lift: Float) {
        let reach = crawlStride * crawlStance
        if t < crawlStance { return (reach * (0.5 - t / crawlStance), 0) }
        let u = (t - crawlStance) / (1 - crawlStance)
        return (reach * (smooth(0, 1, u) - 0.5), 0.07 * sin(.pi * u))
    }
}

/// The projection given to SceneKit. With reverse Z on, it turns our depth d into 1 - d, so d has to run 0 to 1 as Metal's does, not -1 to 1 as OpenGL's.
/// Post.metal turns depth back into metres with `n * f / (depth * (f - n) + n)`.
func projection(p00: Float, p11: Float, near n: Float, far f: Float) -> float4x4 {
    float4x4(SIMD4(p00, 0, 0, 0), SIMD4(0, p11, 0, 0), SIMD4(0, 0, -f / (f - n), -1), SIMD4(0, 0, -f * n / (f - n), 0))
}
