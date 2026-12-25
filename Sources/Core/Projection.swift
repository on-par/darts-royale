import simd

/// The projection given to SceneKit. With reverse Z on, it turns our depth d into 1 - d, so d has to run 0 to 1 as Metal's does, not -1 to 1 as OpenGL's.
/// Post.metal turns depth back into metres with `n * f / (depth * (f - n) + n)`.
func projection(p00: Float, p11: Float, near n: Float, far f: Float) -> float4x4 {
    float4x4(SIMD4(p00, 0, 0, 0), SIMD4(0, p11, 0, 0), SIMD4(0, 0, -f / (f - n), -1), SIMD4(0, 0, -f * n / (f - n), 0))
}
