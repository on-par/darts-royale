import UIKit
import GameController
import CoreMotion
import simd

/// Reads whichever controller is connected. Works with any extended gamepad iOS supports over Bluetooth or USB-C.
final class PadReader: ObservableObject {
    static let shared = PadReader()
    @Published private(set) var name: String?
    @Published private(set) var controller: GCController?
    /// Test hook: ignore real hardware.
    var ignoreAll = false { didSet { if ignoreAll { controller = nil; name = nil } } }
    var onDisconnect: (() -> Void)?
    var onMenu: ((MenuInput) -> Void)?
    enum MenuInput { case up, down, left, right, select, back, start, tabLeft, tabRight }
    private var lastMenu = PadState(), repeatAt: Double = 0
    private var link: CADisplayLink?

    func start() {
        let c = NotificationCenter.default
        c.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] n in if let g = n.object as? GCController { self?.adopt(g) } }
        c.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] n in
            guard let self, let g = n.object as? GCController, g === self.controller else { return }
            self.controller = nil; self.name = nil
            if let other = GCController.controllers().first(where: { $0.extendedGamepad != nil }) { self.adopt(other) } else { self.onDisconnect?() }
        }
        c.addObserver(forName: .GCControllerDidBecomeCurrent, object: nil, queue: .main) { [weak self] n in if let g = n.object as? GCController { self?.adopt(g) } }
        if let g = GCController.controllers().first(where: { $0.extendedGamepad != nil }) { adopt(g) }
        link = CADisplayLink(target: self, selector: #selector(tick)); link?.add(to: .main, forMode: .common)
    }
    func adopt(_ g: GCController, force: Bool = false) {
        guard force || !ignoreAll, let e = g.extendedGamepad else { return }
        // Claim the system gestures so Menu and Options reach the game
        e.buttonMenu.preferredSystemGestureState = .disabled; e.buttonOptions?.preferredSystemGestureState = .disabled
        controller = g; name = g.vendorName ?? "Controller"
        g.light?.color = GCColor(red: 0.14, green: 0.78, blue: 0.86)
        Haptics.shared.attach(g)
    }
    /// Safe to call from the render thread.
    func state() -> PadState? {
        guard let e = controller?.extendedGamepad else { return nil }
        var p = PadState()
        p.left = V2(e.leftThumbstick.xAxis.value, e.leftThumbstick.yAxis.value); p.right = V2(e.rightThumbstick.xAxis.value, e.rightThumbstick.yAxis.value)
        p.a = e.buttonA.isPressed; p.b = e.buttonB.isPressed; p.x = e.buttonX.isPressed; p.y = e.buttonY.isPressed
        p.lb = e.leftShoulder.isPressed; p.rb = e.rightShoulder.isPressed; p.lt = e.leftTrigger.value; p.rt = e.rightTrigger.value
        p.l3 = e.leftThumbstickButton?.isPressed ?? false; p.r3 = e.rightThumbstickButton?.isPressed ?? false
        p.up = e.dpad.up.isPressed; p.down = e.dpad.down.isPressed; p.leftPad = e.dpad.left.isPressed; p.rightPad = e.dpad.right.isPressed
        p.menu = e.buttonMenu.isPressed; p.options = e.buttonOptions?.isPressed ?? false
        return p
    }
    /// Menu navigation with auto-repeat. Only delivers while a menu is listening.
    @objc private func tick() {
        guard let h = onMenu, let p = state() else { lastMenu = state() ?? PadState(); return }
        let now = CACurrentMediaTime(), o = lastMenu
        func dir(_ s: PadState) -> MenuInput? {
            if s.up || s.left.y > 0.6 { return .up }; if s.down || s.left.y < -0.6 { return .down }
            if s.leftPad || s.left.x < -0.6 { return .left }; if s.rightPad || s.left.x > 0.6 { return .right }
            return nil
        }
        let d = dir(p), od = dir(o)
        lastMenu = p
        if let d, od != d { repeatAt = now + 0.38; h(d) } else if let d, now > repeatAt { repeatAt = now + 0.11; h(d) }
        if p.a && !o.a { h(.select) }
        if p.b && !o.b { h(.back) }
        if p.menu && !o.menu { h(.start) }
        if p.lb && !o.lb { h(.tabLeft) }
        if p.rb && !o.rb { h(.tabRight) }
    }
    /// The glyph printed on the player's own controller.
    func glyph(_ b: KeyPath<GCExtendedGamepad, GCControllerButtonInput>) -> String { controller?.extendedGamepad?[keyPath: b].sfSymbolsName ?? "circle" }
}

import CoreHaptics
final class Haptics {
    static let shared = Haptics()
    private let light = UIImpactFeedbackGenerator(style: .light), heavy = UIImpactFeedbackGenerator(style: .heavy), rigid = UIImpactFeedbackGenerator(style: .rigid)
    private var pad: CHHapticEngine?
    var enabled = true
    func attach(_ c: GCController) {
        pad = c.haptics?.createEngine(withLocality: .default)
        pad?.resetHandler = { [weak self] in try? self?.pad?.start() }
        pad?.isAutoShutdownEnabled = true
        try? pad?.start()
    }
    enum Kind { case shot, hit, hurt, tag, tick }
    func play(_ k: Kind) {
        guard enabled else { return }
        DispatchQueue.main.async { [self] in
            if let e = pad, PadReader.shared.controller != nil {
                let (i, s, d): (Float, Float, Double) = { switch k { case .shot: return (0.45, 0.7, 0.05); case .hit: return (0.4, 1, 0.04); case .hurt: return (0.9, 0.3, 0.16); case .tag: return (1, 0.5, 0.28); case .tick: return (0.25, 1, 0.02) } }()
                let ev = CHHapticEvent(eventType: .hapticContinuous, parameters: [.init(parameterID: .hapticIntensity, value: i), .init(parameterID: .hapticSharpness, value: s)], relativeTime: 0, duration: d)
                if let p = try? CHHapticPattern(events: [ev], parameters: []), let pl = try? e.makePlayer(with: p) { try? e.start(); try? pl.start(atTime: 0) }
            } else {
                switch k { case .shot: light.impactOccurred(intensity: 0.7); case .hit: rigid.impactOccurred(intensity: 0.8); case .hurt: heavy.impactOccurred(); case .tag: heavy.impactOccurred(); rigid.impactOccurred(); case .tick: light.impactOccurred(intensity: 0.4) }
            }
        }
    }
}

final class Gyro {
    private let m = CMMotionManager()
    var available: Bool { m.isDeviceMotionAvailable }
    func set(_ on: Bool) { if on, available { m.deviceMotionUpdateInterval = 1 / 100; m.startDeviceMotionUpdates() } else { m.stopDeviceMotionUpdates() } }
    /// Radians this frame, in landscape.
    func delta(_ dt: Float, flipped: Bool) -> V2 {
        guard let r = m.deviceMotion?.rotationRate else { return .zero }
        let s: Float = flipped ? -1 : 1
        return V2(-Float(r.x) * s, -Float(r.y) * s) * dt
    }
}

/// Shared between the UIKit touch layer (main thread) and the simulation (render thread).
final class TouchState {
    private let lock = NSLock()
    private var move = V2.zero, sprint = false, look = V2.zero
    private var held: Set<TouchButton> = [], tapped: Set<TouchButton> = []
    /// Main thread: which controls make sense right now.
    var onPhase: ((_ life: Life, _ canThrow: Bool) -> Void)?
    /// Main thread: modes that only need a few buttons name them; nil means the usual rules.
    var onButtons: ((Set<TouchButton>?) -> Void)?
    func setMove(_ v: V2, sprint s: Bool) { lock.lock(); move = v; sprint = s; lock.unlock() }
    func addLook(_ v: V2) { lock.lock(); look += v; lock.unlock() }
    func press(_ b: TouchButton) { lock.lock(); held.insert(b); tapped.insert(b); lock.unlock() }
    func release(_ b: TouchButton) { lock.lock(); held.remove(b); lock.unlock() }
    func clear() { lock.lock(); held = []; tapped = []; move = .zero; look = .zero; sprint = false; lock.unlock() }
    /// Taps shorter than a frame still count: they are latched until read.
    func read() -> (move: V2, sprint: Bool, look: V2, down: Set<TouchButton>) {
        lock.lock(); defer { lock.unlock() }
        let r = (move, sprint, look, held.union(tapped)); look = .zero; tapped = []
        return r
    }
}

enum TouchButton: Int, CaseIterable {
    case fire, fireLeft, aim, jump, crouch, roll, reload, swap, gadget, snack, melee, camera, pause, use
    var symbol: String {
        switch self {
        case .fire, .fireLeft: return "target"; case .aim: return "scope"; case .jump: return "arrow.up"; case .crouch: return "arrow.down.to.line"; case .roll: return "arrow.triangle.2.circlepath"
        case .reload: return "arrow.clockwise"; case .swap: return "arrow.left.arrow.right"; case .gadget: return "burst.fill"; case .snack: return "takeoutbag.and.cup.and.straw.fill"
        case .melee: return "figure.fencing"; case .camera: return "camera.fill"; case .pause: return "pause.fill"; case .use: return "hand.tap.fill"
        }
    }
    var label: String { switch self { case .fire, .fireLeft: return "Fire"; case .aim: return "Aim"; case .jump: return "Jump"; case .crouch: return "Crouch or slide"; case .roll: return "Dodge roll"; case .reload: return "Reload"; case .swap: return "Swap blaster"; case .gadget: return "Use gadget"; case .snack: return "Eat snack"; case .melee: return "Pool noodle"; case .camera: return "Switch camera"; case .pause: return "Pause"; case .use: return "Use" } }
}

/// Multi-touch play surface: floating move stick on one side, drag-to-look on the other, buttons on top.
final class TouchLayer: UIView {
    let state: TouchState
    var settings = Settings() { didSet { setNeedsLayout() } }
    var onPause: (() -> Void)?, onCamera: (() -> Void)?
    var useVisible = false { didSet { if useVisible != oldValue { showButtons() } } }
    private var life: Life?, canThrow = false, only: Set<TouchButton>?
    private func setPhase(_ l: Life, _ t: Bool) {
        guard l != life || t != canThrow else { return }
        let moved = l != life
        life = l; canThrow = t; showButtons()
        if moved { setNeedsLayout() }
    }
    /// Aboard the barge there is one big Launch button; on the glider only the stick. Everything else waits for the ground.
    private func showButtons() {
        for (b, v) in buttons {
            if let only { v.isHidden = !only.contains(b); continue }
            switch life {
            case nil: v.isHidden = b != .pause
            case .aboard: v.isHidden = !(b == .pause || b == .use || b == .swap && canThrow)
            case .gliding: v.isHidden = b != .pause
            default: v.isHidden = b == .use && !useVisible
            }
        }
        let up = life == .aboard
        for (b, text) in [(TouchButton.use, "LAUNCH"), (.swap, "THROW BACK")] {
            guard let v = buttons[b], let i = v.viewWithTag(1) as? UIImageView, let l = v.viewWithTag(2) as? UILabel else { continue }
            l.text = text; l.isHidden = !up
            i.image = UIImage(systemName: !up ? b.symbol : b == .use ? "paperplane.fill" : "arrow.uturn.backward", withConfiguration: UIImage.SymbolConfiguration(weight: .bold))
            v.backgroundColor = up ? (b == .use ? RGB(0xF0562B) : RGB(0x12A5B5)).ui.withAlphaComponent(0.95) : b == .use ? RGB(0x2A9D8F).ui.withAlphaComponent(0.85) : UIColor(red: 0.08, green: 0.13, blue: 0.2, alpha: 0.42)
            v.layer.borderWidth = up ? (b == .use ? 5 : 3) : 1.5; v.layer.borderColor = UIColor.white.withAlphaComponent(up ? 1 : 0.7).cgColor
            v.accessibilityLabel = up ? (b == .use ? "Launch" : "Throw your ball back") : b.label
        }
    }
    var aimToggled = false { didSet { buttons[.aim]?.layer.borderWidth = aimToggled ? 3 : 1.5 } }
    private var buttons: [TouchButton: UIView] = [:]
    private var owner: [UITouch: TouchButton] = [:]
    private var moveTouch: UITouch?, moveOrigin = CGPoint.zero, lookTouches: Set<UITouch> = []
    private let base = UIView(), knob = UIView()

    init(_ s: TouchState) {
        state = s
        super.init(frame: .zero)
        isMultipleTouchEnabled = true; backgroundColor = .clear
        for v in [base, knob] { v.isUserInteractionEnabled = false; addSubview(v) }
        base.backgroundColor = UIColor.black.withAlphaComponent(0.16); base.layer.borderColor = UIColor.white.withAlphaComponent(0.55).cgColor; base.layer.borderWidth = 2
        knob.backgroundColor = UIColor.white.withAlphaComponent(0.75)
        for b in TouchButton.allCases {
            let v = UIView(); v.isUserInteractionEnabled = false
            let i = UIImageView(image: UIImage(systemName: b.symbol, withConfiguration: UIImage.SymbolConfiguration(weight: .bold))); i.tintColor = .white; i.contentMode = .scaleAspectFit; i.tag = 1
            v.addSubview(i); addSubview(v)
            if b == .use || b == .swap { let l = UILabel(); l.tag = 2; l.textColor = .white; l.textAlignment = .center; l.adjustsFontSizeToFitWidth = true; l.minimumScaleFactor = 0.5; l.isHidden = true; v.addSubview(l) }
            v.backgroundColor = (b == .fire || b == .fireLeft ? RGB(0xE4572E).ui : b == .use ? RGB(0x2A9D8F).ui : UIColor(red: 0.08, green: 0.13, blue: 0.2, alpha: 1)).withAlphaComponent(b == .fire ? 0.72 : b == .use ? 0.85 : 0.42)
            v.layer.borderColor = UIColor.white.withAlphaComponent(0.7).cgColor; v.layer.borderWidth = 1.5
            v.isAccessibilityElement = true; v.accessibilityLabel = b.label; v.accessibilityTraits = .button
            buttons[b] = v
        }
        showButtons()
        s.onPhase = { [weak self] in self?.setPhase($0, $1) }
        s.onButtons = { [weak self] in guard let self, $0 != self.only else { return }; self.only = $0; self.showButtons() }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let i = safeAreaInsets, w = bounds.width, h = bounds.height, k = CGFloat(settings.buttonScale) * (h > 500 ? 1.25 : h < 390 ? 0.92 : 1)
        let R = w - max(i.right, 10), L = max(i.left, 10), B = h - max(i.bottom, 8)
        // Distances from the bottom-right corner, so every size of phone and iPad gets the same thumb arc
        let spots: [(TouchButton, CGFloat, CGFloat, CGFloat)] = [
            (.fire, 104, 104, 76), (.aim, 40, 172, 54), (.jump, 34, 104, 54), (.crouch, 46, 36, 50), (.roll, 108, 34, 50),
            (.reload, 168, 44, 46), (.swap, 178, 108, 46), (.gadget, 108, 178, 46), (.snack, 164, 166, 42),
        ]
        for (b, x, y, s) in spots { put(b, CGPoint(x: R - x * k, y: B - y * k), s * k) }
        put(.fireLeft, CGPoint(x: L + 40 * k, y: B - 190 * k), 50 * k)
        put(.melee, CGPoint(x: L + 98 * k, y: B - 196 * k), 38 * k)
        put(.use, CGPoint(x: w * 0.5 + 118 * k, y: h * 0.62), 50 * k)
        if life == .aboard {
            put(.use, CGPoint(x: R - 74 * k, y: B - 76 * k), 128 * k); put(.swap, CGPoint(x: R - 74 * k, y: B - 188 * k), 78 * k)
            for b in [TouchButton.use, .swap] {
                guard let v = buttons[b], let l = v.viewWithTag(2) as? UILabel else { continue }
                let s = v.bounds.width, f = UIFont.systemFont(ofSize: s * (b == .use ? 0.17 : 0.13), weight: .black)
                l.font = f.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 0) } ?? f
                v.viewWithTag(1)?.frame = CGRect(x: s * 0.3, y: s * 0.17, width: s * 0.4, height: s * 0.38); l.frame = CGRect(x: s * 0.09, y: s * 0.57, width: s * 0.82, height: s * 0.22)
            }
        }
        put(.pause, CGPoint(x: w * 0.5 + 92, y: max(i.top, 6) + 18), 34); put(.camera, CGPoint(x: w * 0.5 + 132, y: max(i.top, 6) + 18), 34)
        if settings.leftHanded { for (b, v) in buttons where b != .pause && b != .camera && (b != .use || life == .aboard) { v.center.x = w - v.center.x } }
        for (v, s) in [(base, 112 * k), (knob, 48 * k)] { v.bounds = CGRect(x: 0, y: 0, width: s, height: s); v.layer.cornerRadius = s / 2 }
        if moveTouch == nil { restStick() }
    }
    private func put(_ b: TouchButton, _ c: CGPoint, _ s: CGFloat) {
        guard let v = buttons[b] else { return }
        v.bounds = CGRect(x: 0, y: 0, width: s, height: s); v.center = c; v.layer.cornerRadius = s / 2
        v.viewWithTag(1)?.frame = v.bounds.insetBy(dx: s * 0.27, dy: s * 0.27)
    }
    private func restStick() {
        let k = base.bounds.width / 112, x = max(safeAreaInsets.left, 10) + 88 * k
        base.center = CGPoint(x: settings.leftHanded ? bounds.width - x : x, y: bounds.height - max(safeAreaInsets.bottom, 8) - 82 * k); knob.center = base.center; base.alpha = 0.55; knob.alpha = 0.55
    }
    private func button(at p: CGPoint) -> TouchButton? {
        buttons.filter { !$0.value.isHidden }.map { ($0.key, hypot($0.value.center.x - p.x, $0.value.center.y - p.y) - $0.value.bounds.width / 2) }.filter { $0.1 < 9 }.min { $0.1 < $1.1 }?.0
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            let p = t.location(in: self)
            if let b = button(at: p) {
                if b == .pause { onPause?(); continue }
                if b == .camera { onCamera?(); continue }
                owner[t] = b; state.press(b == .fireLeft ? .fire : b)
                buttons[b]?.transform = CGAffineTransform(scaleX: 0.9, y: 0.9)
                if b == .fire || b == .aim { lookTouches.insert(t) }     // drag while firing keeps aiming
            } else if moveTouch == nil && (settings.leftHanded ? p.x > bounds.width * 0.55 : p.x < bounds.width * 0.45) {
                moveTouch = t; moveOrigin = p; base.center = p; knob.center = p; base.alpha = 1; knob.alpha = 1
            } else { lookTouches.insert(t) }
        }
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            if t === moveTouch {
                let p = t.location(in: self), r = base.bounds.width / 2
                var d = CGPoint(x: p.x - moveOrigin.x, y: p.y - moveOrigin.y); let l = hypot(d.x, d.y)
                if l > r * 1.35 { let e = l - r * 1.35; moveOrigin.x += d.x / l * e; moveOrigin.y += d.y / l * e; base.center = moveOrigin }
                let c = min(l, r); if l > 0 { d.x *= c / l; d.y *= c / l }
                knob.center = CGPoint(x: moveOrigin.x + d.x, y: moveOrigin.y + d.y)
                var v = V2(Float(d.x / r), Float(-d.y / r)); if simd_length(v) < 0.12 { v = .zero }
                state.setMove(v * 1.1, sprint: l > r * 1.12 && v.y > 0.55)
            } else if lookTouches.contains(t) {
                var d = V2.zero
                for c in event?.coalescedTouches(for: t) ?? [t] { let a = c.preciseLocation(in: self), b = c.precisePreviousLocation(in: self); d += V2(Float(a.x - b.x), Float(b.y - a.y)) }
                let l = simd_length(d)
                state.addLook(d * (1 + min(0.9, l * 0.03)))   // slight acceleration for quick turns
            }
        }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            if t === moveTouch { moveTouch = nil; state.setMove(.zero, sprint: false); restStick() }
            lookTouches.remove(t)
            if let b = owner.removeValue(forKey: t) {
                buttons[b]?.transform = .identity
                if !owner.values.contains(where: { ($0 == .fireLeft ? .fire : $0) == (b == .fireLeft ? .fire : b) }) { state.release(b == .fireLeft ? .fire : b) }
            }
        }
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { touchesEnded(touches, with: event) }
    func reset() { owner.removeAll(); lookTouches.removeAll(); moveTouch = nil; state.clear(); buttons.values.forEach { $0.transform = .identity }; restStick() }
}
