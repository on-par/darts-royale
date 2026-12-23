import Foundation

// Two devices play together by running the same match and swapping only their inputs, so every number has to come out
// the same on both. +, -, *, / and square root always do. The system's sin, exp and friends may round differently from one
// iOS version to the next, so these take their place for every Float in the game.

func sin(_ x: Float) -> Float { Float(Exact.sinCos(Double(x)).s) }
func cos(_ x: Float) -> Float { Float(Exact.sinCos(Double(x)).c) }
func atan2(_ y: Float, _ x: Float) -> Float { Float(Exact.atan2(Double(y), Double(x))) }
func acos(_ x: Float) -> Float { let v = Double(x); return Float(Exact.atan2((1 - v * v).squareRoot(), v)) }
func exp(_ x: Float) -> Float { Float(Exact.exp(Double(x))) }
func log(_ x: Float) -> Float { Float(Exact.log(Double(x))) }

enum Exact {
    static func sinCos(_ x: Double) -> (s: Double, c: Double) {
        guard abs(x) < 1e9 else { return (.nan, .nan) }
        let k = (x * (2 / Double.pi)).rounded(), r = x - k * (Double.pi / 2), q = r * r
        let s = r * (1 - q / 6 * (1 - q / 20 * (1 - q / 42 * (1 - q / 72 * (1 - q / 110 * (1 - q / 156))))))
        let c = 1 - q / 2 * (1 - q / 12 * (1 - q / 30 * (1 - q / 56 * (1 - q / 90 * (1 - q / 132 * (1 - q / 182))))))
        switch Int(k) & 3 { case 0: return (s, c); case 1: return (c, -s); case 2: return (-s, -c); default: return (-c, s) }
    }
    /// For 0 and up.
    private static func atan(_ v: Double) -> Double {
        if v > 1 { return Double.pi / 2 - atan(1 / v) }
        if v > 0.42 { return Double.pi / 4 + series((v - 1) / (v + 1)) }
        return series(v)
    }
    private static func series(_ t: Double) -> Double {
        let q = t * t
        var a = 0.0
        for n in stride(from: 23.0, through: 1, by: -2) { a = 1 / n - q * a }
        return t * a
    }
    static func atan2(_ y: Double, _ x: Double) -> Double {
        guard y.isFinite, x.isFinite else { return .nan }
        let a: Double
        if y == 0 { a = x.sign == .minus ? Double.pi : 0 }
        else if x == 0 { a = Double.pi / 2 }
        else { let b = atan(abs(y / x)); a = x < 0 ? Double.pi - b : b }
        return y.sign == .minus ? -a : a
    }
    static func exp(_ x: Double) -> Double {
        if x.isNaN { return x }; if x < -700 { return 0 }; if x > 700 { return .infinity }
        let k = (x / 0.693147180559945309).rounded(), r = x - k * 0.693147180559945309
        var s = 1.0
        for n in stride(from: 11.0, through: 1, by: -1) { s = 1 + r / n * s }
        return s * Double(sign: .plus, exponent: Int(k), significand: 1)
    }
    static func log(_ x: Double) -> Double {
        guard x > 0, x.isFinite else { return x == 0 ? -.infinity : x > 0 ? x : .nan }
        var m = x.significand, e = Double(x.exponent)
        if m > 1.41421356 { m /= 2; e += 1 }
        let t = (m - 1) / (m + 1), q = t * t
        var s = 0.0
        for n in stride(from: 15.0, through: 1, by: -2) { s = 1 / n + q * s }
        return 2 * t * s + e * 0.693147180559945309
    }
}
