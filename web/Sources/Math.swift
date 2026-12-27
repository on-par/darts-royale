// The parts of Apple's simd module the game uses, for WebAssembly. Same names, same conventions: columns first, quaternions as (x, y, z, w).

@inline(__always) func simd_dot(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { a.x * b.x + a.y * b.y }
@inline(__always) func simd_dot(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { a.x * b.x + a.y * b.y + a.z * b.z }
@inline(__always) func simd_dot(_ a: SIMD4<Float>, _ b: SIMD4<Float>) -> Float { a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w }
@inline(__always) func simd_length_squared(_ a: SIMD2<Float>) -> Float { simd_dot(a, a) }
@inline(__always) func simd_length_squared(_ a: SIMD3<Float>) -> Float { simd_dot(a, a) }
@inline(__always) func simd_length(_ a: SIMD2<Float>) -> Float { simd_dot(a, a).squareRoot() }
@inline(__always) func simd_length(_ a: SIMD3<Float>) -> Float { simd_dot(a, a).squareRoot() }
@inline(__always) func simd_length(_ a: SIMD4<Float>) -> Float { simd_dot(a, a).squareRoot() }
@inline(__always) func simd_normalize(_ a: SIMD2<Float>) -> SIMD2<Float> { a / simd_length(a) }
@inline(__always) func simd_normalize(_ a: SIMD3<Float>) -> SIMD3<Float> { a / simd_length(a) }
@inline(__always) func simd_normalize(_ q: simd_quatf) -> simd_quatf { simd_quatf(vector: q.vector / simd_length(q.vector)) }
@inline(__always) func simd_cross(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> { SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) }
@inline(__always) func simd_reduce_max(_ a: SIMD3<Float>) -> Float { max(a.x, a.y, a.z) }
@inline(__always) func simd_min(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> { SIMD3(min(a.x, b.x), min(a.y, b.y), min(a.z, b.z)) }
@inline(__always) func simd_mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: SIMD3<Float>) -> SIMD3<Float> { a + (b - a) * t }

@inline(__always) func sqrt(_ x: Float) -> Float { x.squareRoot() }

struct simd_quatf: Equatable {
    var vector: SIMD4<Float>
    init() { vector = SIMD4(0, 0, 0, 1) }
    init(vector v: SIMD4<Float>) { vector = v }
    init(ix: Float, iy: Float, iz: Float, r: Float) { vector = SIMD4(ix, iy, iz, r) }
    init(angle: Float, axis: SIMD3<Float>) { let s = sin(angle / 2); vector = SIMD4(axis.x * s, axis.y * s, axis.z * s, cos(angle / 2)) }
    /// The shortest turn from one unit vector to another.
    init(from a: SIMD3<Float>, to b: SIMD3<Float>) {
        let d = simd_dot(a, b)
        if d < -0.99999 {
            let side = abs(a.x) < 0.8 ? SIMD3<Float>(1, 0, 0) : SIMD3<Float>(0, 1, 0), n = simd_normalize(simd_cross(a, side))
            vector = SIMD4(n.x, n.y, n.z, 0); return
        }
        let c = simd_cross(a, b), v = SIMD4(c.x, c.y, c.z, 1 + d)
        vector = v / simd_length(v)
    }
    init(_ m: simd_float3x3) {
        let a = m.columns.0, b = m.columns.1, c = m.columns.2, t = a.x + b.y + c.z
        if t > 0 { let s = (t + 1).squareRoot() * 2; vector = SIMD4((b.z - c.y) / s, (c.x - a.z) / s, (a.y - b.x) / s, s / 4) }
        else if a.x > b.y && a.x > c.z { let s = (1 + a.x - b.y - c.z).squareRoot() * 2; vector = SIMD4(s / 4, (b.x + a.y) / s, (c.x + a.z) / s, (b.z - c.y) / s) }
        else if b.y > c.z { let s = (1 + b.y - a.x - c.z).squareRoot() * 2; vector = SIMD4((b.x + a.y) / s, s / 4, (c.y + b.z) / s, (c.x - a.z) / s) }
        else { let s = (1 + c.z - a.x - b.y).squareRoot() * 2; vector = SIMD4((c.x + a.z) / s, (c.y + b.z) / s, s / 4, (a.y - b.x) / s) }
    }
    var imag: SIMD3<Float> { SIMD3(vector.x, vector.y, vector.z) }
    var real: Float { vector.w }
    var angle: Float { 2 * atan2(simd_length(imag), vector.w) }
    var axis: SIMD3<Float> { let l = simd_length(imag); return l > 1e-9 ? imag / l : SIMD3(1, 0, 0) }
    var inverse: simd_quatf { simd_quatf(vector: SIMD4(-vector.x, -vector.y, -vector.z, vector.w) / simd_dot(vector, vector)) }
    @inline(__always) func act(_ v: SIMD3<Float>) -> SIMD3<Float> { let u = imag, t = simd_cross(u, v) * 2; return v + t * vector.w + simd_cross(u, t) }
    static func * (a: simd_quatf, b: simd_quatf) -> simd_quatf {
        let p = a.vector, q = b.vector
        return simd_quatf(ix: p.w * q.x + p.x * q.w + p.y * q.z - p.z * q.y, iy: p.w * q.y - p.x * q.z + p.y * q.w + p.z * q.x,
                          iz: p.w * q.z + p.x * q.y - p.y * q.x + p.z * q.w, r: p.w * q.w - p.x * q.x - p.y * q.y - p.z * q.z)
    }
    static func *= (a: inout simd_quatf, b: simd_quatf) { a = a * b }
}
func simd_act(_ q: simd_quatf, _ v: SIMD3<Float>) -> SIMD3<Float> { q.act(v) }
func simd_slerp(_ a: simd_quatf, _ b: simd_quatf, _ t: Float) -> simd_quatf {
    var q = b.vector, d = simd_dot(a.vector, b.vector)
    if d < 0 { q = -q; d = -d }
    if d > 0.9995 { let v = a.vector + (q - a.vector) * t; return simd_quatf(vector: v / simd_length(v)) }
    let w = acos(d), s = sin(w)
    return simd_quatf(vector: a.vector * (sin((1 - t) * w) / s) + q * (sin(t * w) / s))
}

struct simd_float3x3 {
    var columns: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)
    init(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ c: SIMD3<Float>) { columns = (a, b, c) }
    var transpose: simd_float3x3 { let (a, b, c) = columns; return simd_float3x3(SIMD3(a.x, b.x, c.x), SIMD3(a.y, b.y, c.y), SIMD3(a.z, b.z, c.z)) }
    static func * (m: simd_float3x3, v: SIMD3<Float>) -> SIMD3<Float> { m.columns.0 * v.x + m.columns.1 * v.y + m.columns.2 * v.z }
    static func * (a: simd_float3x3, b: simd_float3x3) -> simd_float3x3 { simd_float3x3(a * b.columns.0, a * b.columns.1, a * b.columns.2) }
}

struct float4x4 {
    var columns: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
    init(_ a: SIMD4<Float>, _ b: SIMD4<Float>, _ c: SIMD4<Float>, _ d: SIMD4<Float>) { columns = (a, b, c, d) }
    init(diagonal d: SIMD4<Float>) { columns = (SIMD4(d.x, 0, 0, 0), SIMD4(0, d.y, 0, 0), SIMD4(0, 0, d.z, 0), SIMD4(0, 0, 0, d.w)) }
    init(_ q: simd_quatf) { self.init(place: .zero, q, SIMD3(1, 1, 1)) }
    /// Scale, then turn, then move.
    init(place p: SIMD3<Float>, _ q: simd_quatf, _ s: SIMD3<Float>) {
        let v = q.vector, xx = v.x * v.x, yy = v.y * v.y, zz = v.z * v.z, xy = v.x * v.y, xz = v.x * v.z, yz = v.y * v.z, wx = v.w * v.x, wy = v.w * v.y, wz = v.w * v.z
        columns = (SIMD4(1 - 2 * (yy + zz), 2 * (xy + wz), 2 * (xz - wy), 0) * s.x, SIMD4(2 * (xy - wz), 1 - 2 * (xx + zz), 2 * (yz + wx), 0) * s.y,
                   SIMD4(2 * (xz + wy), 2 * (yz - wx), 1 - 2 * (xx + yy), 0) * s.z, SIMD4(p.x, p.y, p.z, 1))
    }
    @inline(__always) static func * (m: float4x4, v: SIMD4<Float>) -> SIMD4<Float> { m.columns.0 * v.x + m.columns.1 * v.y + m.columns.2 * v.z + m.columns.3 * v.w }
    @inline(__always) static func * (a: float4x4, b: float4x4) -> float4x4 { float4x4(a * b.columns.0, a * b.columns.1, a * b.columns.2, a * b.columns.3) }
    func point(_ p: SIMD3<Float>) -> SIMD3<Float> { let q = self * SIMD4(p.x, p.y, p.z, 1); return SIMD3(q.x, q.y, q.z) }
}
typealias simd_float4x4 = float4x4
let matrix_identity_float4x4 = float4x4(diagonal: SIMD4(1, 1, 1, 1))
