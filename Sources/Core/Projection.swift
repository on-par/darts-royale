import simd

/// The projection given to SceneKit. With reverse Z on, it turns our depth d into 1 - d, so d has to run 0 to 1 as Metal's does, not -1 to 1 as OpenGL's.
/// Post.metal turns depth back into metres with `n * f / (depth * (f - n) + n)`.
func projection(p00: Float, p11: Float, near n: Float, far f: Float) -> float4x4 {
    float4x4(SIMD4(p00, 0, 0, 0), SIMD4(0, p11, 0, 0), SIMD4(0, 0, -f / (f - n), -1), SIMD4(0, 0, -f * n / (f - n), 0))
}

#if !arch(wasm32)      // the browser draws its own mirror image in gl.js
/// `p` with its near plane laid along `plane` (a, b, c, d in view space, positive on the side to keep), so nothing behind that plane is drawn.
/// A mirror image needs this: the mirrored camera sits under the water, and whatever is under the water with it must not block the view.
func projection(_ p: float4x4, cutAt plane: SIMD4<Float>) -> float4x4 {
    let corner = p.inverse * SIMD4(plane.x < 0 ? -1 : 1, plane.y < 0 ? -1 : 1, 1, 1), row = SIMD4(p[0][3], p[1][3], p[2][3], p[3][3])
    let c = plane * (simd_dot(row, corner) / simd_dot(plane, corner)); var m = p
    m[0][2] = c.x; m[1][2] = c.y; m[2][2] = c.z; m[3][2] = c.w; return m
}

/// The camera's place and facing (columns: right, up, back, position) as a mirror lying flat at `height` would show it.
/// It stays an ordinary camera, so the picture it takes is the mirror image upside down.
func mirrored(_ camera: float4x4, height: Float) -> float4x4 {
    let f = SIMD4<Float>(1, -1, 1, 1); var p = camera.columns.3; p.y = 2 * height - p.y
    return float4x4(camera.columns.0 * f, -(camera.columns.1 * f), camera.columns.2 * f, p)
}
#endif
