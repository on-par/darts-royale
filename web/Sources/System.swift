import Foundation

// Stand-ins for the bits of UIKit, AVFoundation, GameController, Combine and Foundation the shared game code touches.

// MARK: Foundation

typealias CGFloat = Double
struct CGPoint { var x: CGFloat, y: CGFloat; static let zero = CGPoint(x: 0, y: 0) }
struct CGSize {
    var width: CGFloat, height: CGFloat
    init(width: CGFloat, height: CGFloat) { self.width = width; self.height = height }
    init(width: Int, height: Int) { self.init(width: CGFloat(width), height: CGFloat(height)) }
    static let zero = CGSize(width: 0.0, height: 0.0)
}
struct CGRect { var origin: CGPoint, size: CGSize; init(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) { origin = CGPoint(x: x, y: y); size = CGSize(width: width, height: height) }
    init(x: Int, y: Int, width: Int, height: Int) { self.init(x: CGFloat(x), y: CGFloat(y), width: CGFloat(width), height: CGFloat(height)) } }
class NSObject { init() {} }
/// One thread, so nothing to lock.
final class NSLock { func lock() {}; func unlock() {} }
struct NSNumber { let value: Float; init(value: Float) { self.value = value } }
struct NSValue { let offset: V3; init(scnMatrix4 m: SCNMatrix4) { offset = m.offset } }
struct DispatchQueue {
    static let main = DispatchQueue()
    func async(_ f: () -> Void) { f() }
    static func concurrentPerform(iterations n: Int, _ f: (Int) -> Void) { for i in 0..<n { f(i) } }
}
/// Files are put in place by files.js before the game starts.
struct Bundle { static let main = Bundle(); func url(forResource n: String, withExtension: String?) -> URL? { URL(filePath: "/" + n) } }
enum CharacterSet { case whitespaces }
extension String {
    func replacingOccurrences(of a: String, with b: String) -> String { split(separator: a, omittingEmptySubsequences: false).joined(separator: b) }
    func trimmingCharacters(in: CharacterSet) -> String { var t = Substring(self); while t.first?.isWhitespace == true { t.removeFirst() }; while t.last?.isWhitespace == true { t.removeLast() }; return String(t) }
    init(format f: String, _ a: CVarArg...) {
        var b = [CChar](repeating: 0, count: 256)
        _ = withVaList(a) { vsnprintf(&b, 256, f, $0) }
        self = String(decoding: b.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}
/// Kept in the browser's local storage: nothing leaves the device.
final class UserDefaults {
    static let standard = UserDefaults()
    func data(forKey k: String) -> Data? {
        let n = Int(k.web { js_load($0, $1) }); guard n > 0 else { return nil }
        var d = [UInt8](repeating: 0, count: n); d.withUnsafeMutableBytes { js_loaded(Int32(Int(bitPattern: $0.baseAddress!))) }
        return Data(d)
    }
    func set(_ d: Data, forKey k: String) { String(decoding: d, as: UTF8.self).web { p, n in k.web { js_save($0, $1, p, n) } } }
}

// MARK: Combine

protocol ObservableObject: AnyObject {}
@propertyWrapper struct Published<T> { var wrappedValue: T; init(wrappedValue: T) { self.wrappedValue = wrappedValue } }

// MARK: UIKit drawing, recorded and replayed on a canvas

struct CGPath { let rect: CGRect, corner: CGFloat }
struct UIBezierPath { let cgPath: CGPath; init(roundedRect r: CGRect, cornerRadius c: CGFloat) { cgPath = CGPath(rect: r, corner: c) } }
struct UIColor {
    var r: Float, g: Float, b: Float, a: Float
    init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) { r = Float(red); g = Float(green); b = Float(blue); a = Float(alpha) }
    init(white: CGFloat, alpha: CGFloat) { self.init(red: white, green: white, blue: white, alpha: alpha) }
    static let white = UIColor(white: 1, alpha: 1), black = UIColor(white: 0, alpha: 1)
    func withAlphaComponent(_ x: CGFloat) -> UIColor { var c = self; c.a = Float(x); return c }
    var cgColor: UIColor { self }
    func setFill() { CGContext.current?.op(1, r, g, b, a) }
}
final class CGContext {
    nonisolated(unsafe) static var current: CGContext?
    enum Cap { case round, butt }; enum Join { case round }
    private(set) var ops: [Float] = []
    private var path: CGPath?
    func op(_ k: Float, _ v: Float...) { ops.append(k); ops += v }
    private func rect(_ k: Float, _ r: CGRect) { op(k, Float(r.origin.x), Float(r.origin.y), Float(r.size.width), Float(r.size.height)) }
    func fill(_ r: CGRect) { rect(2, r) }
    func fillEllipse(in r: CGRect) { rect(3, r) }
    func setStrokeColor(_ c: UIColor) { op(4, c.r, c.g, c.b, c.a) }
    func setLineWidth(_ w: CGFloat) { op(5, Float(w)) }
    func setLineCap(_ c: Cap) { op(6, c == .round ? 0 : 1) }
    func setLineJoin(_ j: Join) {}
    func setLineDash(phase: CGFloat, lengths l: [CGFloat]) { op(7, Float(l.count)); ops += l.map { Float($0) } }
    func beginPath() { op(8) }
    func move(to p: CGPoint) { op(9, Float(p.x), Float(p.y)) }
    func addLine(to p: CGPoint) { op(10, Float(p.x), Float(p.y)) }
    func strokePath() { op(11) }
    func addPath(_ p: CGPath) { path = p }
    func fillPath() { if let p = path { rect(12, p.rect); ops.append(Float(p.corner)); path = nil } }
    func scaleBy(x: CGFloat, y: CGFloat) { op(13, Float(x), Float(y)) }
    func translateBy(x: CGFloat, y: CGFloat) { op(14, Float(x), Float(y)) }
}
/// Either a file by name or a picture we drew.
final class UIImage {
    nonisolated(unsafe) private static var count: Int32 = 0
    let file: String?, canvas: Int32
    init?(contentsOfFile p: String) { file = p.split(separator: "/").last.map(String.init); canvas = -1 }
    init(size: Int, _ ops: [Float]) { file = nil; Self.count += 1; canvas = Self.count; ops.withUnsafeBufferPointer { js_canvas(canvas, Int32(size), Int32(Int(bitPattern: $0.baseAddress!)), Int32($0.count)) } }
}
final class UIGraphicsImageRendererFormat { enum Range { case standard }; var scale: CGFloat = 1, opaque = false, preferredRange = Range.standard }
struct UIGraphicsImageRenderer {
    struct Context { let cgContext: CGContext }
    let size: CGSize; init(size: CGSize, format: UIGraphicsImageRendererFormat) { self.size = size }
    func image(_ f: (Context) -> Void) -> UIImage { let c = CGContext(); CGContext.current = c; f(Context(cgContext: c)); CGContext.current = nil; return UIImage(size: Int(size.width), c.ops) }
}
struct UIFont {
    struct Descriptor { enum Design { case rounded }; func withDesign(_ d: Design) -> Descriptor? { self } }
    enum Weight { case black }
    let pointSize: CGFloat, fontDescriptor = Descriptor()
    static func systemFont(ofSize s: CGFloat, weight: Weight) -> UIFont { UIFont(pointSize: s) }
    private init(pointSize: CGFloat) { self.pointSize = pointSize }
    init(descriptor: Descriptor, size: CGFloat) { pointSize = size }
}

// MARK: Speech

final class AVSpeechUtterance { let string: String; var pitchMultiplier: Float = 1, rate: Float = 0.5; init(string: String) { self.string = string } }
final class AVSpeechSynthesizer {
    enum Boundary { case immediate }
    func stopSpeaking(at: Boundary) { js_hush() }
    func speak(_ u: AVSpeechUtterance) { u.string.web { js_say($0, $1, u.pitchMultiplier) } }
}

// MARK: Keyboard, mouse and controllers

/// Everything the page knows about what is being pressed. Set by the exports in Game.swift.
enum Input {
    nonisolated(unsafe) static var keys: UInt32 = 0, mouse: UInt32 = 0, pad: PadState?, padName = false
}
enum GCKeyCode: Int { case keyD, keyA, keyW, keyS, leftShift, spacebar, keyC, keyQ, keyR, keyE, keyG, keyH, keyV, keyF, returnOrEnter, one, two, three, leftArrow, rightArrow, upArrow, downArrow }
struct GCButton { let isPressed: Bool }
struct GCKeyboard {
    static var coalesced: GCKeyboard? { GCKeyboard() }
    var keyboardInput: GCKeyboard? { self }
    func button(forKeyCode k: GCKeyCode) -> GCButton? { GCButton(isPressed: Input.keys & (1 << UInt32(k.rawValue)) != 0) }
}
struct GCMouse {
    static var current: GCMouse? { GCMouse() }
    var mouseInput: GCMouse? { self }
    var leftButton: GCButton { GCButton(isPressed: Input.mouse & 1 != 0) }
    var rightButton: GCButton? { GCButton(isPressed: Input.mouse & 2 != 0) }
}
final class PadReader { static let shared = PadReader(); func state() -> PadState? { Input.pad } }
final class Haptics {
    static let shared = Haptics(); var enabled = true
    enum Kind: Int32 { case shot, hit, hurt, tag, tick }
    func play(_ k: Kind) { if enabled { js_haptic(k.rawValue) } }
}
final class Gyro { func set(_ on: Bool) {}; func delta(_ dt: Float, flipped: Bool) -> V2 { .zero } }
enum DebugLaunch { static func has(_ k: String) -> Bool { false } }

// MARK: Light and sound that live in the page

/// The sky and the surface maps are made by forge.js.
final class Forge {
    static let shared = Forge(), sunTurn = simd_quatf(angle: 0.75, axis: V3(0, 1, 0)) * simd_quatf(angle: -0.83, axis: V3(1, 0, 0)), arguments = "", sink = "", depthTable = ""
    let cube = 0, detail = 0
    static func dress(_ m: SCNMaterial, layer: Float, strength: Float = 1) { m.setValue(layer, forKey: "grain"); m.setValue(strength, forKey: "relief") }
}
final class AudioEngine {
    static let shared = AudioEngine()
    var volume: Float = 0.9 { didSet { js_volume(volume, music) } }
    var music: Float = 0.6 { didSet { js_volume(volume, music) } }
    private var listener = V3.zero, spoke: [Int: Double] = [:]
    func setMusic(_ on: Bool) { js_music(on ? 1 : 0) }
    func play(_ s: Sound, _ gain: Float = 1) { s.rawValue.web { js_play($0, $1, gain, 0, 0, 0, 0) } }
    func play(_ s: Sound, at p: V3, _ gain: Float = 1) { at(s.rawValue, p, gain) }
    private func at(_ k: String, _ p: V3, _ g: Float) { if simd_length(p - listener) < 75 { k.web { js_play($0, $1, g, 1, p.x, p.y, p.z) } } }
    func cry(_ c: Cry, who: Int, person: Int, at p: V3?, _ gain: Float = 1) {
        let now = Game.clock; if c != .beaten, now - (spoke[who] ?? -9) < (c == .hurt ? 0.65 : 1.2) { return }
        spoke[who] = now; let k = "\(c.rawValue)\(person)"
        if let p { at(k, p, gain) } else { k.web { js_play($0, $1, gain, 0, 0, 0, 0) } }
    }
    func listen(pos: V3, yaw: Float, whine: Float, others: [(V3, Float)], soak: Float, sea: Float) {
        listener = pos
        var v: [Float] = [pos.x, pos.y, pos.z, yaw, whine, soak, sea, Float(others.count)]
        for (p, w) in others { v += [p.x, p.y, p.z, w] }
        v.withUnsafeBufferPointer { js_listen(Int32(Int(bitPattern: $0.baseAddress!))) }
    }
}
