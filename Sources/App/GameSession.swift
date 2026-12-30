import SceneKit
import AVFoundation
import GameController
import simd

struct HUDPop: Identifiable { let id: Int; var text: String; var color: Int; var born: Double; var big = false }
struct HUDFeed: Identifiable { let id: Int; var a: String, b: String, icon: String, mine: Bool; var born: Double }
struct HUDMarker: Identifiable { let id: Int; var point: CGPoint; var text: String; var symbol: String; var color: Int }
struct HUDBlaster: Equatable { var name: String, tier: Int, mag: Int, size: Int, reserve: Int, family: Int, mods: Int, mech: String }

struct HUDState {
    var life = Life.aboard
    var vest: Float = 100, padding: Float = 0
    var blasters: [HUDBlaster] = [], active = 0
    var snacks = [0, 0, 0], gadget = GadgetKind.burst, gadgetCount = 0, tickets = 0
    var charge: Float = 0, chargeKind = 0          // 1 rev, 2 tank/draw, 3 prime
    var reload: Float = 0, eating: Float = 0, rollReady: Float = 1
    var spread: CGFloat = 10, aiming = false, scoped = false, onEnemy = false
    var alive = 0, tags = 0, scores = [0, 0], clock: Float = 0
    var soakTimer: Float = 0, shrinking = false, soaked = false, soakDistance: Float = 0
    var place = "", prompt: String?, heal: String?, caption: (who: String, text: String)?, notice: String?
    var pops: [HUDPop] = [], feed: [HUDFeed] = [], markers: [HUDMarker] = []
    var hitFlash: Double = 0, hitBeacon = false, tagFlash: Double = 0
    var hurtAngles: [(id: Int, angle: Float, born: Double)] = [], sounds: [(id: Int, angle: Float, born: Double)] = []
    var pos = V2.zero, yaw: Float = 0
    var soakCenter = V2.zero, soakRadius: Float = 0, nextCenter = V2.zero, nextRadius: Float = 0
    var mates: [V2] = [], drops: [V2] = []
    var spectating: String?
    var reviving: Float = 0, downTime: Float = 0
    var lesson = -1, lessonProgress: Float = 0
    var drill: Float = 0, score = 0, combo = 0
    var chrono: String?
    var drop: HUDDrop?
    var now: Double = 0
    var call: HUDCall?
}

final class HUDModel: ObservableObject {
    @Published var s = HUDState()
    @Published var paused = false
    @Published var showMap = false
    @Published var finished = false
    @Published var waiting = false       // the other device has gone quiet
    @Published var drifted = false
}

/// Owns one match: input in, simulation, scene, sound and HUD out. Runs on SceneKit's render thread.
final class GameSession: NSObject, PipelineSource {
    let match: Match
    let scene = SCNScene()
    let hud = HUDModel()
    let touch = TouchState()
    let world: WorldRenderer
    let renderer: MatchRenderer
    let cameraNode = SCNNode()
    var settings: Settings { didSet { applySettings() } }
    var onFinished: (() -> Void)?
    var touchFeedback: ((_ use: Bool, _ aim: Bool) -> Void)?

    private let viewmodel = SCNNode(), vmBlaster = SCNNode()
    private var vmKey = "", vmNode: SCNNode?
    private var mapper = PadMapper(), gyro = Gyro()
    private var yaw: Float = 0, pitch: Float = 0
    private var last: TimeInterval = 0, acc: Float = 0, hudAt: TimeInterval = 0, clock: Double = 0
    private var aimT: Float = 0, kick: Float = 0, shake: Float = 0, camPos = V3.zero, armLen: Float = 3, eyeH: Float = 1.6, bob: Float = 0
    private var firstPerson: Bool
    private var aimToggle = false, crouchToggle = false, crouchPulse: Float = 0, lastDown: Set<TouchButton> = [], pending: Set<TouchButton> = []
    private var assistNudge = V2.zero, friction: Float = 1
    private var h = HUDState(), nextID = 0
    private var finishTimer: Float = -1, captionUntil: Double = 0, noticeUntil: Double = 0, chronoUntil: Double = 0
    private var spectate: Int?
    private var paused = false, ended = false
    /// Held behind the loading card: everything is drawn, but the match clock waits.
    var held = true
    private let speech = AVSpeechSynthesizer()
    private let paint: Paint
    private let arms: ViewArms
    private let audio = AudioEngine.shared
    private var lastPad = false, padSettled = false, ride: Float = 1, tourYaw: Float?, touring = true
    private let landscapeRight: () -> Bool
    /// Set when a second device is playing. The match only moves on when both inputs are in.
    private let net: Lockstep?, flush: () -> Void
    private var menuOpen = false, dry: Float = 0
    var online: Bool { net != nil }
    /// Set while a stunt is being filmed: the shot fires itself and the screen shows only the call.
    var stunt: Stunt? { match.config.call.stunt }
    /// How fast the match runs. A filmed shot can fly in slow motion, and everything drawn follows the same clock.
    private var pace: Float {
        #if targetEnvironment(simulator)
        if stunt != nil, match.call.phase == .flight { return Self.slow }
        #endif
        return 1
    }
    #if targetEnvironment(simulator)
    private static let slow = clampf(DebugLaunch.value("slow").flatMap(Float.init) ?? 1, 0.02, 1)
    #endif

    init(config: MatchConfig, world: WorldRenderer, profile: ProfileData, rival: Rival? = nil, net: Lockstep? = nil, flush: @escaping () -> Void = {}, landscapeFlipped: @escaping () -> Bool) {
        self.net = net; self.flush = flush
        match = Match(config, map: world.map)
        self.world = world; settings = profile.settings; paint = profile.paint; landscapeRight = landscapeFlipped
        renderer = MatchRenderer(match, paint: profile.paint, outfit: profile.outfit, rival: rival)
        firstPerson = profile.settings.firstPerson
        arms = ViewArms(profile.outfit)
        super.init()
        world.attach(to: scene, quality: settings.quality)
        scene.rootNode.addChildNode(renderer.root)
        let c = SCNCamera()
        c.zNear = 0.04; c.zFar = 900; c.projectionDirection = .vertical; c.fieldOfView = 56
        cameraNode.camera = c
        scene.rootNode.addChildNode(cameraNode)
        viewmodel.addChildNode(arms.node); viewmodel.addChildNode(vmBlaster)
        vmBlaster.simdPosition = V3(0.19, -0.045, -0.50)
        viewmodel.enumerateHierarchy { n, _ in n.castsShadow = false }
        cameraNode.addChildNode(viewmodel)
        yaw = match.player.yaw; pitch = match.player.pitch
        if match.mode.isRoyale { yaw = yawPitch(simd_normalize(match.barge.to - match.barge.from)).yaw }
        audio.setMusic(false)
        applySettings()
        if match.mode == .range || match.mode == .callShot { h.life = .active }
    }
    private func applySettings() {
        world.apply(settings.quality)
        gyro.set(settings.gyro); Haptics.shared.enabled = settings.haptics
        audio.volume = settings.volume
    }
    /// With somebody else in the match the menu opens but the game goes on.
    func setPaused(_ p: Bool) { if !p { padSettled = false }; if online { menuOpen = p; touch.clear(); DispatchQueue.main.async { self.hud.paused = p }; return }; DispatchQueue.main.async { self.hud.paused = p }; paused = p; touch.clear(); if p { audio.listen(pos: camPos, yaw: yaw, whine: 0, others: [], soak: 0, sea: 0) } }
    func toggleCamera() { firstPerson.toggle() }
    func fastForward(_ s: Float) { for _ in 0..<Int(s * 60) { match.step(player: Command()); if match.ended || match.player.life == .out && match.mode.isRoyale { break }; match.events.removeAll() }; yaw = match.player.yaw }
    func end() { ended = true; gyro.set(false); speech.stopSpeaking(at: .immediate); world.root.removeFromParentNode(); audio.listen(pos: .zero, yaw: 0, whine: 0, others: [], soak: 0, sea: 0) }

    // MARK: Frame

    var viewSize = CGSize.zero
    var hasSea: Bool { world.hasSea }
    var mist: SIMD4<Float> { world.map.mist ?? .zero }
    var pond: SIMD4<Float> { world.map.pond ?? .zero }
    var focus: Float { 0 }
    func mirror(from p: V3) -> SIMD2<Float> { world.map.mirror(from: p) }
    /// Blur eases off while aiming, so a target is never smeared as you line it up.
    var shutter: Float { settings.reduceMotion || settings.motionBlur == false ? 0 : 1 - 0.75 * aimT }
    var movers: [Mover] { (viewmodel.isHidden ? [] : [Mover(viewmodel, V3(0, 0, -0.45), V3(0.7, 0.6, 0.6))]) + renderer.movers + world.movers }
    /// Scene point to screen point, without the sub-pixel shake the temporal pass adds.
    private func onScreen(_ p: V3) -> CGPoint {
        let v = simd_act(cameraNode.simdOrientation.inverse, p - cameraNode.simdPosition), k = 1 / tan(Float(cameraNode.camera!.fieldOfView) * .pi / 360), w = Float(viewSize.width), h = Float(viewSize.height), z = max(0.01, -v.z)
        return CGPoint(x: CGFloat(w / 2 + v.x * k / z * h / 2), y: CGFloat(h / 2 - v.y * k / z * h / 2))
    }
    func frame(_ r: SCNSceneRenderer, at t: TimeInterval) {
        if last == 0 { last = t }
        let dt = Float(min(0.1, t - last)) * pace; last = t
        SCNTransaction.begin(); SCNTransaction.animationDuration = 0
        defer { SCNTransaction.commit() }
        if paused || ended { return }
        clock += Double(dt)
        let me = match.player
        #if targetEnvironment(simulator)
        pilot?.drive(match, self, aim: aimPoint(), dt: dt)
        #endif
        var cmd = held ? Command() : readInput(dt)
        if !match.yours { yaw += wrapAngle(me.yaw - yaw) * min(1, dt * 14); pitch += (me.pitch - pitch) * min(1, dt * 14) }
        if stunt != nil { yaw = me.yaw; pitch = me.pitch }
        placeCamera(dt, 0)
        cmd.yaw = yaw; cmd.pitch = pitch; cmd.aimPoint = aimPoint()
        acc = held ? 0 : acc + dt
        var steps = 0
        if let net { steps = stepTogether(net, cmd, dt) } else {
            while acc >= Match.dt && steps < 6 {
                match.step(player: stunt.map(match.stuntCommand) ?? cmd); acc -= Match.dt; steps += 1
                handle(match.events); match.events.removeAll(keepingCapacity: true)
            }
            if steps > 0 { pending = [] }
        }
        if steps == 6 { acc = 0 }
        let alpha = clampf(acc / Match.dt, 0, 1)
        placeCamera(dt, alpha)
        renderer.hidePlayer = firstPerson && spectate == nil && me.life == .active && !watching
        updateViewmodel(dt)
        renderer.barrel = viewmodel.isHidden ? nil : vmBlaster.simdConvertPosition(BlasterModel.muzzle(me.blaster) * 1.12, to: nil)
        renderer.range = simd_length((cmd.aimPoint ?? camPos) - me.eye)
        renderer.update(dt: dt, alpha: alpha, camera: camPos)
        world.update(dt, in: scene)
        updateSound()
        if t - hudAt > 1.0 / 30 { hudAt = t; publish() }
        if finishTimer > 0 { finishTimer -= dt; if finishTimer <= 0 { DispatchQueue.main.async { self.hud.finished = true; self.onFinished?() } } }
    }

    private func stepTogether(_ net: Lockstep, _ cmd: Command, _ dt: Float) -> Int {
        guard !held else { return 0 }
        var steps = 0
        acc += dt * (net.pace - 1)
        while acc >= Match.dt && steps < 6 {
            if net.offer(cmd) { pending = [] }
            guard let both = net.take() else { acc = Match.dt; break }
            match.step(both); net.check(match); acc -= Match.dt; steps += 1
            handle(match.events); match.events.removeAll(keepingCapacity: true)
        }
        flush()
        dry = steps > 0 ? 0 : dry + dt
        let wait = dry > 0.7 && !match.ended, apart = net.drifted && !match.ended
        if wait != hud.waiting || apart != hud.drifted { DispatchQueue.main.async { self.hud.waiting = wait; self.hud.drifted = apart } }
        return steps
    }

    private func readInput(_ dt: Float) -> Command {
        var c = Command()
        if menuOpen { return c }
        let me = match.player, aiming = me.aiming
        computeAssist(dt)
        // Controller
        let pad = PadReader.shared.state()
        if var p = pad {
            // The button that closed a menu, or picked this match, is not a jump or a crouch
            if !p.a && !p.b && !p.x { padSettled = true } else if !padSettled { p.a = false; p.b = false; p.x = false }
            let o = mapper.map(p, canUse: h.prompt != nil, aiming: aiming, settings: settings.look, dt: dt)
            c = o.command
            yaw -= o.look.x * friction; pitch += o.look.y * friction
            if simd_length(p.right) > 0.15 || simd_length(p.left) > 0.2 { yaw += assistNudge.x; pitch += assistNudge.y }
            if o.toggleCamera { toggleCamera() }
            if o.pause { setPaused(true) }
            if o.map { DispatchQueue.main.async { self.hud.showMap.toggle() } }
        }
        lastPad = pad != nil
        // Touch
        let t = touch.read()
        pending.formUnion(t.down)
        let down = pending, fresh = down.subtracting(lastDown)
        lastDown = t.down
        if fresh.contains(.aim) { aimToggle.toggle() }
        if fresh.contains(.crouch) { if me.sprinting { crouchPulse = 0.5 } else { crouchToggle.toggle() } }
        crouchPulse -= dt
        if fresh.contains(.jump) || t.sprint { crouchToggle = false }
        if t.sprint { aimToggle = false }
        if pad == nil || simd_length(t.move) > 0 { if simd_length(t.move) > 0 { c.move = t.move }; c.sprint = c.sprint || t.sprint }
        c.fire = c.fire || down.contains(.fire); c.aim = c.aim || aimToggle; c.crouch = c.crouch || crouchToggle || crouchPulse > 0
        c.jump = c.jump || down.contains(.jump); c.roll = c.roll || down.contains(.roll); c.reload = c.reload || down.contains(.reload)
        c.swap = c.swap || down.contains(.swap); c.gadget = c.gadget || down.contains(.gadget); c.snack = c.snack || down.contains(.snack)
        c.melee = c.melee || down.contains(.melee); c.interact = c.interact || down.contains(.use)
        if match.mode == .callShot { c.interact = c.interact || c.jump }       // nobody jumps here, so A calls the shot as well as X
        if let s = slotRequest { c.select = s; slotRequest = nil }
        if nextGadget { c.nextGadget = true; nextGadget = false }
        let care: Float = planted ? TouchLook.care(t.look) : 1
        let look = t.look * TouchLook.perPoint * settings.look.touch * (aiming ? settings.look.aimScale : 1) * friction * care
        yaw -= look.x; pitch += look.y * (settings.look.invertY ? -1 : 1) * 0.85
        if simd_length(t.look) > 0 { yaw += assistNudge.x; pitch += assistNudge.y }
        if settings.gyro && pad == nil { let g = gyro.delta(dt, flipped: landscapeRight()) * settings.look.gyro; yaw -= g.x; pitch += g.y }
        // Optional auto-fire for touch only
        if settings.autoFire && pad == nil && h.onEnemy && me.life == .active { c.fire = c.fire || (me.blaster.info.mech == .airTank || me.blaster.info.mech == .bow ? me.blaster.charge < 0.98 : true) }
        keyboard(&c, dt)
        if pressUse { c.interact = true; pressUse = false }
        if let g = match.call, planted { steady(&c, g, dt) }
        yaw = wrapAngle(yaw); pitch = clampf(pitch, -1.35, 1.3)
        return c
    }
    #if targetEnvironment(simulator)
    private let pilot = DebugLaunch.has("pilot") ? ThumbPilot() : nil
    #endif
    var slotRequest: Int?, nextGadget = false, pressUse = false

    /// Feet planted for a called shot: the move stick is free, so it does the fine work.
    private var planted: Bool { guard match.yours, let g = match.call, g.phase == .plan || g.phase == .attempt else { return false }; return g.phase == .attempt || match.player.aiming }
    private func steady(_ c: inout Command, _ g: CallShot, _ dt: Float) {
        let disc = match.player.blaster.family == .disc
        if !disc { yaw -= c.move.x * abs(c.move.x) * 0.16 * dt }          // discs use it to bend instead
        pitch += c.move.y * abs(c.move.y) * 0.12 * dt
    }

    /// Keyboard and mouse, mostly for iPad and the simulator.
    private var keysDown: Set<Int> = []
    private func keyboard(_ c: inout Command, _ dt: Float) {
        guard let k = GCKeyboard.coalesced?.keyboardInput else { return }
        func d(_ x: GCKeyCode) -> Bool { k.button(forKeyCode: x)?.isPressed ?? false }
        let m = V2((d(.keyD) ? 1 : 0) - (d(.keyA) ? 1 : 0), (d(.keyW) ? 1 : 0) - (d(.keyS) ? 1 : 0))
        if simd_length(m) > 0 { c.move = m }
        c.sprint = c.sprint || d(.leftShift); c.jump = c.jump || d(.spacebar); c.crouch = c.crouch || d(.keyC); c.roll = c.roll || d(.keyQ); c.reload = c.reload || d(.keyR); c.interact = c.interact || d(.keyE)
        c.gadget = c.gadget || d(.keyG); c.snack = c.snack || d(.keyH); c.melee = c.melee || d(.keyV); c.swap = c.swap || d(.keyF); c.fire = c.fire || d(.returnOrEnter)
        for (i, x) in [GCKeyCode.one, .two, .three].enumerated() where d(x) { c.select = i }
        yaw += ((d(.leftArrow) ? 1 : 0) - (d(.rightArrow) ? 1 : 0)) * 2.2 * dt; pitch += ((d(.upArrow) ? 1 : 0) - (d(.downArrow) ? 1 : 0)) * 1.4 * dt
        if let mouse = GCMouse.current?.mouseInput { c.fire = c.fire || mouse.leftButton.isPressed; c.aim = c.aim || (mouse.rightButton?.isPressed ?? false) }
    }

    private func computeAssist(_ dt: Float) {
        guard settings.look.assist, match.player.life == .active else { friction = 1; assistNudge = .zero; return }
        let me = match.player
        let t = match.contenders.filter { $0.team != me.team && $0.life == .active && flatDistance($0.pos, me.pos) < 48 }.map { (pos: $0.chest, vel: $0.vel) }
        let visible = t.filter { match.world.clear(camPos, $0.pos) }
        let r = AimAssist.evaluate(eye: camPos, yaw: yaw, pitch: pitch, targets: visible, playerVel: me.vel, engaged: true, dt: dt)
        friction = r.friction; assistNudge = r.nudge
    }

    // MARK: Camera

    /// Other people's turns are watched from behind them.
    private var watching: Bool { match.mode == .callShot && !match.yours }

    private func placeCamera(_ dt: Float, _ alpha: Float) {
        let me = match.player
        let watch: Contender = {
            if me.life == .out && match.mode != .brawl, let s = spectate, s < match.contenders.count { return match.contenders[s] }
            return me
        }()
        let p = lerp3(watch.prevPos, watch.pos, alpha), cam = cameraNode.camera!
        if watch !== me { let k = min(1, dt * 5); yaw += wrapAngle(watch.yaw - yaw) * k; pitch += (clampf(watch.pitch, -0.4, 0.3) - 0.08 - pitch) * k }
        let zoomed = me.aiming && watch === me && me.life == .active && me.reloading <= 0
        aimT += ((zoomed ? 1 : 0) - aimT) * min(1, dt * 13)
        kick = max(0, kick - dt * 7); shake = max(0, shake - dt * 2.4)
        let fp = firstPerson && watch === me && me.life == .active && !watching
        eyeH += (watch.height - eyeH) * min(1, dt * 12)
        let f = direction(yaw: yaw, pitch: pitch), r = rightOf(yaw: yaw)
        let zoom = lerpf(1, max(1, me.blaster.zoom * (fp ? 1.05 : 0.95)), aimT)
        let base: Float = fp ? 62 : 60
        var fov = 2 * atan(tan(base * .pi / 360) / zoom) * 180 / .pi
        if !settings.reduceMotion && watch.sprinting { fov += 3 }
        cam.fieldOfView += (CGFloat(fov) - cam.fieldOfView) * CGFloat(min(1, dt * 14))

        if watch.life == .aboard || watch.life == .gliding {
            if watch.life == .aboard && me.bot == nil && touring {
                // Until the player looks around, swing slowly to keep the island in view: waiting for a late ball must not mean being fired out to sea
                if let t = tourYaw, abs(wrapAngle(yaw - t)) > 0.002 { touring = false }
                else {
                    if match.barge.t > 0.42 { yaw = wrapAngle(yaw + clampf(wrapAngle(yawPitch(flat(-match.bargePos)).yaw - yaw), -0.24 * dt, 0.24 * dt)) }
                    tourYaw = yaw
                }
            }
            // Stand off the barge's quarter so the whole airship and the island ahead are in frame, then swoop in behind the glider
            ride = watch.life == .aboard ? 1 : max(0, ride - dt / 1.25)
            armLen = 7.4
            let pivot = p + V3(0, 2.7, 0), want = -f * armLen
            let hit = match.world.raycast(pivot, pivot + want, radius: 0.25)
            camPos = pivot + want * (hit.map { max(0.1, $0.t - 0.02) } ?? 1)
            if ride > 0 {
                let k = smooth(0, 1, ride), off = match.bargePoint(alpha) + V3(0, 5.0, 0) + r * 12.5 - f * 34
                camPos = lerp3(camPos, off, k)
                if watch.life == .gliding && !settings.reduceMotion { cam.fieldOfView += CGFloat(26 * dt * ride) }
            }
        } else if fp {
            armLen = 0.4
            let sp = simd_length(flat(watch.vel))
            bob += sp * dt * 1.9
            let b: Float = settings.reduceMotion || !watch.onGround ? 0 : 0.022 * min(1, sp / 5) * (1 - aimT)
            camPos = p + V3(0, eyeH - 0.14 + abs(sin(bob)) * b * 1.5, 0) + r * sin(bob) * b
        } else {
            let back = lerpf(watch.life == .active ? 3.1 : 3.8, me.blaster.info.shape == .long ? 1.3 : 1.75, aimT), side = lerpf(0.7, 0.62, aimT)
            // Shoulder first, then the arm, so the camera never clips a wall
            let head = p + V3(0, eyeH - 0.02 + 0.08 * (1 - aimT), 0)
            var shoulder = head + r * side
            if let h = match.world.raycast(head, shoulder, radius: 0.18) { shoulder = head + r * side * max(0, h.t - 0.05) }
            let hit = match.world.raycast(shoulder, shoulder - f * back, radius: 0.2)
            let want = back * (hit.map { max(0.08, $0.t - 0.03) } ?? 1)
            armLen = want < armLen ? want : armLen + (want - armLen) * min(1, dt * 7)
            camPos = shoulder - f * armLen
            let g = match.world.terrain.height(camPos.x, camPos.z) + 0.25
            if camPos.y < g { camPos.y = g }
        }
        var q = simd_quatf(angle: yaw, axis: V3(0, 1, 0)) * simd_quatf(angle: pitch + (settings.reduceMotion ? 0 : kick * 0.012), axis: V3(1, 0, 0))
        if shake > 0 && !settings.reduceMotion { q *= simd_quatf(angle: sin(Float(clock) * 60) * 0.012 * shake, axis: V3(0, 0, 1)) }
        cameraNode.simdPosition = camPos; cameraNode.simdOrientation = q
    }

    private func aimPoint() -> V3 {
        let me = match.player, f = direction(yaw: yaw, pitch: pitch)
        if match.mode == .callShot { h.onEnemy = false; return camPos + f * (max(0, simd_dot(me.eye - camPos, f)) + 14) }    // a fixed distance, so the line never jumps as the reticle crosses an edge
        // Start beside the player so cover between camera and body is ignored
        let skip = max(0, simd_dot(me.eye - camPos, f)), a = camPos + f * skip, b = a + f * 110
        var t = match.world.raycast(a, b)?.t ?? 1
        h.onEnemy = false
        for c in match.contenders where c.team != me.team && c.life == .active {
            let s = segmentDistance(a, b, c.pos + V3(0, 0.3, 0), c.pos + V3(0, c.height - 0.1, 0))
            if s.dist < 0.42 && s.t < t { t = s.t; h.onEnemy = true }
        }
        return a + f * max(3, 110 * t)
    }

    private func updateViewmodel(_ dt: Float) {
        let me = match.player, fp = firstPerson && me.life == .active && spectate == nil && !watching
        viewmodel.isHidden = !fp
        guard fp else { return }
        let b = me.blaster, k = "\(b.spec)-\(b.tier)-\(b.mods.rawValue)"
        if k != vmKey { vmKey = k; vmNode?.removeFromParentNode(); let n = BlasterModel.node(b, paint: b.tier < 4 ? paint : nil); n.simdScale = V3(repeating: 1.12); n.enumerateHierarchy { x, _ in x.castsShadow = false }; vmBlaster.addChildNode(n); vmNode = n }
        let sp = min(1, simd_length(flat(me.vel)) / 6), away: Float = me.switching > 0 || me.meleeTime > 0.1 ? 0.35 : me.reloading > 0 ? 0.22 : me.eating != nil ? 0.5 : me.sprinting ? 0.12 : 0
        let m: Float = settings.reduceMotion ? 0 : 1
        // A launcher rides on the shoulder. Brought to the eye like the others, its tube would fill the screen.
        let shoulder = b.info.shape == .launcher
        let rest = V3(0.03 + sin(bob) * 0.012 * sp * m, -0.13 + abs(cos(bob)) * 0.012 * sp * m - away * 0.6, -0.08) + (shoulder ? V3(0.05, -0.07, -0.26) : .zero)
        let ads = shoulder ? V3(0.03, -0.17 - away * 0.6, -0.3) : V3(-0.19, -0.05 - (b.mods.contains(.scope) ? 0.05 : 0.02) - (b.info.shape == .gatling ? 0.08 : 0) - away * 0.6, 0.04)      // look over the gatling's carry handle, not into it
        viewmodel.simdPosition = simd_mix(viewmodel.simdPosition, simd_mix(rest, ads, V3(repeating: aimT)) + V3(0, 0, kick * 0.05), V3(repeating: min(1, dt * 18)))
        viewmodel.simdOrientation = simd_quatf(angle: kick * 0.05 - away * 0.9, axis: V3(1, 0, 0)) * simd_quatf(angle: me.sprinting ? 0.4 : 0, axis: V3(0, 1, 0))
        CharacterNode.animate(vmNode, b, dt)
        arms.update(b, holder: vmBlaster, model: vmNode, reloading: me.reloading > 0, eating: me.eating != nil, dt: dt)
    }

    private func updateSound() {
        let me = match.player
        let whirr = me.blaster.info.mech == .flywheel && me.life == .active ? me.blaster.charge : 0
        let others = match.contenders.filter { $0.id != match.me && $0.life == .active && $0.blaster.info.mech == .flywheel && $0.blaster.charge > 0.1 }.map { ($0.pos, $0.blaster.charge) }.sorted { simd_length_squared($0.0 - camPos) < simd_length_squared($1.0 - camPos) }.prefix(2)
        let edge = match.soak.radius - simd_length(V2(me.pos.x, me.pos.z) - match.soak.center)
        audio.listen(pos: camPos, yaw: yaw, whine: whirr, others: Array(others), soak: match.mode == .range || match.mode == .callShot ? 0 : clampf(1 - edge / 26, 0, 1), sea: match.mode == .range ? 0.1 : clampf((camPos.z + 20) / 130, 0.05, 1))
    }

    // MARK: Events

    private func id() -> Int { nextID += 1; return nextID }
    private func pos(_ i: Int) -> V3 { match.contenders.first { $0.id == i }?.chest ?? .zero }
    private func sound(_ s: AudioEngine.Sound, _ who: Int, _ g: Float = 1) { who == match.me ? audio.play(s, g) : audio.play(s, at: pos(who), g) }
    private func cry(_ c: AudioEngine.Cry, _ who: Int, _ g: Float = 1) { audio.cry(c, who: who, person: renderer.person(who), at: who == match.me && spectate == nil ? nil : pos(who) + V3(0, 0.4, 0), g) }
    private func ground(_ who: Int) -> Surface { let p = pos(who); return match.world.ground(p.x, p.z, maxY: p.y + 0.2).surface }
    private func notice(_ s: String) { h.notice = s; noticeUntil = clock + 1.8 }
    private func cue(_ p: V3) {
        guard settings.soundCues else { return }
        let d = p - match.player.pos; if simd_length(d) < 32 { h.sounds.append((id(), wrapAngle(yawPitch(flat(d)).yaw - yaw), clock)); if h.sounds.count > 5 { h.sounds.removeFirst() } }
    }

    private func handle(_ events: [SimEvent]) {
        let myTeam = match.player.team
        for e in events {
            switch e {
            case .fired(let who, let spec, let p, _, let power):
                let s = Arsenal.all[spec]
                let snd: AudioEngine.Sound = s.mech == .airTank ? .air : s.mech == .bow ? .bow : s.family == .disc ? .discShot : s.mech == .flywheel ? .flywheelShot : .spring
                if who == match.me { audio.play(snd, 0.75 * power); kick = min(1.2, kick + (s.auto ? 0.35 : 0.9)); if !s.auto || match.tick % 2 == 0 { Haptics.shared.play(.shot) } }
                else { audio.play(snd, at: p, 0.9); if s.family == .jumbo || s.family == .rocket { audio.play(.whistle, at: p, 0.6) }; if match.contenders.indices.contains(who), match.contenders[who].team != myTeam { cue(p) } }
                renderer.character(who)?.fired()
                if s.mech == .airTank { renderer.puff(p, size: 0.3) }
            case .dry(let w): if w == match.me { audio.play(.dry); if match.player.blaster.mag == 0 { notice("No \(match.player.blaster.family.name.lowercased()) left") } }
            case .primed(let w, let snap): if w == match.me { audio.play(snap ? .snap : .prime, snap ? 0.8 : 0.5); if snap { Haptics.shared.play(.tick); pop("SNAP", 0x7CF5FF) } } else { audio.play(.prime, at: pos(w), 0.4) }
            case .reload(let w, let started): sound(started ? .reload : .reloadDone, w, w == match.me ? 0.6 : 0.4)
            case .swapped(let w): if w == match.me { audio.play(.swap, 0.5) }
            case .bounce(let p, _): audio.play(.bounce, at: p, 0.6)
            case .impact(let p, let n, let f, let on): audio.play(.impact(on), at: p, f == .dart ? 0.75 : 1); renderer.stick(p, n, f); if simd_length_squared(p - camPos) < 1600 { renderer.pop(p, normal: n) }
            case .hit(let t, let by, let amount, let zone, let p, let padded):
                if by == match.me && t != match.me {
                    h.hitFlash = clock; h.hitBeacon = zone == .beacon
                    audio.play(zone == .beacon ? .beacon : padded ? .padHit : .thwap, at: p, 1.3); audio.play(zone == .beacon ? .beacon : .thwap, 0.3); Haptics.shared.play(.hit)
                    pop("\(Int(amount.rounded()))", zone == .beacon ? 0xFFD166 : padded ? 0x8ED1FC : 0xFFFFFF, big: zone == .beacon)
                } else if t == match.me {
                    audio.play(padded ? .padHit : .thwap, 0.9); Haptics.shared.play(.hurt); shake = min(1, shake + amount / 60)
                    let src = by >= 0 && by < match.contenders.count ? match.contenders[by].pos : p
                    h.hurtAngles.append((id(), wrapAngle(yawPitch(flat(src - match.player.pos)).yaw - yaw), clock))
                } else { audio.play(padded ? .padHit : .thwap, at: p, 0.8) }
                if !padded || zone == .beacon || Int.random(in: 0..<3) == 0 { cry(.hurt, t, t == match.me ? 0.55 : by == match.me ? 1.5 : 1.0) }
                renderer.pop(p, normal: safeNormalize(camPos - p), big: zone == .beacon)
                renderer.character(t)?.flinch(from: by >= 0 && by < match.contenders.count ? match.contenders[by].pos : p)
            case .downed(let t, let by): if by == match.me { pop("DOWN", 0xFFD166, big: true) }; if t == match.me { audio.play(.lose, 0.5) }; feed(by, t, "arrow.down.circle.fill")
            case .out(let t, let by, let spec):
                renderer.confetti(pos(t), 26); audio.play(.tagOut, at: pos(t), 0.9); cry(.beaten, t, by == match.me ? 1.5 : 1)
                if by == match.me { h.tagFlash = clock; audio.play(.tagOut, 0.35); Haptics.shared.play(.tag); pop("TAGGED OUT", 0xFF6B2C, big: true) }
                feed(by, t, spec >= 0 ? "target" : by == nil ? "drop.fill" : "hand.raised.fill")
                if t == match.me {
                    aimToggle = false; crouchToggle = false; audio.play(.lose)
                    spectate = by ?? match.contenders.first { $0.team == myTeam && $0.isUp }?.id ?? match.contenders.first { $0.isUp }?.id
                }
                if t == spectate { spectate = match.contenders.first { $0.team == myTeam && $0.isUp }?.id ?? by ?? match.contenders.first { $0.isUp }?.id }
                if match.mode.isRoyale, !match.contenders.contains(where: { $0.team == myTeam && $0.life != .out }), finishTimer < 0 { finishTimer = 3.2 }
            case .revived(let t, let by): if t == match.me || by == match.me { audio.play(.thwap, 0.6); notice(t == match.me ? "High five! You're back in" : "High five!") }
            case .respawned(let w): if w == match.me { yaw = match.player.yaw; pitch = 0; spectate = nil; aimToggle = false }
            case .pickup(let w, let s): if w == match.me { audio.play(.pickup, 0.5); notice(s) }
            case .chest(let p, let k): audio.play(.chest, at: p, 1); renderer.confetti(p + V3(0, 0.5, 0), k == .toy ? 14 : 40, speed: 3.5)
            case .denied(let w, let s): guard w == match.me else { break }; audio.play(.dry); notice(s)
            case .jump(let w): sound(.jump, w, 0.4); if w == match.me || Int.random(in: 0..<3) == 0 { cry(.effort, w, w == match.me ? 0.16 : 0.4) }
            case .land(let w): sound(.land, w, 0.5); if simd_length_squared(pos(w) - camPos) < 900 { renderer.puff(pos(w) - V3(0, 1.1, 0)) }
            case .slide(let w): sound(.slide, w, 0.5)
            case .roll(let w): sound(.roll, w, 0.5)
            case .step(let w): if w == match.me { audio.play(.step(ground(w)), 0.22) } else { audio.play(.step(ground(w)), at: pos(w), 0.7) }
            case .called(let team, let n):
                renderer.barge?.called()
                if team == myTeam && match.player.isPlayer { audio.play(.bell, 0.8); audio.play(.prime, 0.6); Haptics.shared.play(.tag); caption("Bea", "Number \(n)! That's \(match.mode == .royaleSquads ? "your squad" : "you"). Into the cannon.") } else { audio.play(.bounce, 0.35) }
            case .tossed(let n): audio.play(.swap, 0.6); audio.play(.bounce, 0.5); notice("Number \(n) goes back in")
            case .launch(let w): renderer.launched(w); if w == match.me { audio.play(.cannon); shake = 1; Haptics.shared.play(.tag) } else { audio.play(.cannon, at: pos(w), 0.8) }
            case .melee(let w): sound(.noodle, w, 0.6); renderer.character(w)?.noodle()
            case .burst(let p, _): audio.play(.pop, at: p, 1.2); renderer.confetti(p, 30, speed: 7); renderer.pop(p, normal: V3(0, 1, 0), big: true); if simd_length(p - camPos) < 9 { shake = 0.8 }
            case .fort(let p): audio.play(.fort, at: p)
            case .vacuum(let p): audio.play(.vacuum, at: p)
            case .trampoline(let p): audio.play(.trampoline, at: p)
            case .cannon(let p): audio.play(.cannon, at: p); renderer.puff(p, size: 0.8, up: 2)
            case .snack(let w, let done): if w == match.me { audio.play(done ? .pickup : .snack, 0.6) }
            case .soak(_, let shrinking): audio.play(shrinking ? .horn : .bell, 0.6); if shrinking { notice("The Soak is moving") }
            case .supply(let p, let grail): audio.play(.supply, 0.7); notice(grail ? "Grail crate inbound" : "Supply drop inbound"); _ = p
            case .caption(let w, let s): caption(w, s)
            case .targetHit(let p, let d, let t, let drop, _):
                audio.play(.target, 0.6); Haptics.shared.play(.hit); h.hitFlash = clock; h.hitBeacon = false; renderer.pop(p, normal: V3(0, 0, 1), big: true); renderer.confetti(p, 8, speed: 2.5)
                h.chrono = String(format: "%.0f m  ·  %.2f s flight  ·  %.0f cm drop", d, t, max(0, drop) * 100); chronoUntil = clock + 4
            case .turret(let p): audio.play(.air, at: p, 0.6)
            case .nearMiss(let w, let p): if w == match.me { audio.play(.near, at: p, 1) }
            case .drill(let started): audio.play(started ? .bell : .horn, 0.7); if !started { DispatchQueue.main.async { let b = Profile.shared; if self.match.range.score > b.data.bestDrill { b.data.bestDrill = self.match.range.score } } }
            case .tutorial(let i): if i >= 0 { audio.play(.bell, 0.4) }
            case .stepUp(let i):
                let c = match.contenders[i]
                yaw = c.yaw; pitch = c.pitch; aimToggle = false; crouchToggle = false; h.pops = []; armLen = 0.4
                if online && i == match.seat && !match.ended { audio.play(.bell, 0.7); Haptics.shared.play(.tag); notice(match.call.phase == .plan ? "Your turn to call" : "Your shot") }
            case .shotCalled: audio.play(.bell, 0.35); Haptics.shared.play(.tick)
            case .struck(let i, let p):
                let kind = match.call.yard.targets[i].kind
                renderer.struck(i); renderer.pop(p, normal: V3(0, 0, -1), big: true); audio.play(.thwap, at: p, 0.8); Haptics.shared.play(.hit)
                switch kind {
                case .bell: audio.play(.bell, at: p, 1.6)
                case .gong: audio.play(.bell, at: p, 1.2); audio.play(.impactMetal, at: p, 1.4)
                case .cans: audio.play(.impactMetal, at: p, 1.6); audio.play(.impactMetal, at: p + V3(0.4, 0, 0), 1)
                case .duck, .frog, .crab, .golfBall: audio.play(.impactPlastic, at: p, 1.4)
                case .gopher, .fish, .hat, .iceCream: audio.play(.impactSoft, at: p, 1.6)
                case .horn: audio.play(.horn, at: p, 1.5)
                case .pinwheel: audio.play(.whistle, at: p, 1)
                case .weathercock, .lamp, .clock: audio.play(.impactMetal, at: p, 1.3)
                case .wheel, .gull: audio.play(.impactWood, at: p, 1.6)
                case .pinata: audio.play(.pop, at: p, 1.4); renderer.confetti(p, 26, speed: 4)
                case .train: audio.play(.impactPlastic, at: p, 1.2); audio.play(.whistle, at: p, 1.2)
                }
            case .popped(let i, let p): renderer.popped(i); renderer.confetti(p, 10, speed: 3); audio.play(.pop, at: p, 1.5); Haptics.shared.play(.tick)
            case .piped(let a, let b): renderer.pop(a, normal: V3(0, 0, 1), big: false); audio.play(.impactPlastic, at: a, 0.9); audio.play(.puff, at: b, 1.2)
            case .verdict(let made):
                if made { Haptics.shared.play(.tag); audio.play(.win, 0.35); if let k = match.call.call { renderer.confetti(match.call.yard.targets[k.route.target].at(match.time), 40, speed: 5) } } else { audio.play(.puff, 0.5) }
            case .ended:
                audio.play(match.winner == (online ? match.owner : match.player).team ? .win : .horn, 0.8)
                if match.winner == match.player.team { renderer.confetti(match.player.pos + V3(0, 3, 0), 90, speed: 7) }
                if finishTimer < 0 { finishTimer = 3.4 }
            }
        }
    }
    private func pop(_ s: String, _ c: Int, big: Bool = false) { h.pops.append(HUDPop(id: id(), text: s, color: c, born: clock, big: big)); if h.pops.count > 5 { h.pops.removeFirst() } }
    private func feed(_ a: Int?, _ b: Int, _ icon: String) {
        func n(_ i: Int) -> String { match.contenders.first { $0.id == i }?.name ?? "" }
        h.feed.append(HUDFeed(id: id(), a: a.map(n) ?? "The Soak", b: n(b), icon: icon, mine: a == match.seat || b == match.seat, born: clock)); if h.feed.count > 4 { h.feed.removeFirst() }
    }
    private func caption(_ w: String, _ s: String) {
        h.caption = (w, s); captionUntil = clock + 2.2 + Double(s.count) * 0.045
        if settings.voice {
            let u = AVSpeechUtterance(string: s); u.pitchMultiplier = w == "Bea" ? 1.25 : w == "Lou" ? 0.8 : 1; u.rate = 0.53
            DispatchQueue.main.async { self.speech.stopSpeaking(at: .immediate); self.speech.speak(u) }
        }
    }

    // MARK: HUD

    private func publish() {
        let m = match, me = m.player, b = me.blaster, now = clock
        h.now = now; h.life = me.life; h.drop = HUDDrop(m); h.vest = me.vest; h.padding = me.padding
        h.blasters = me.hands.map { HUDBlaster(name: $0.info.name, tier: $0.tier, mag: $0.mag, size: $0.magSize, reserve: me.ammo(for: $0.family), family: $0.family.rawValue, mods: $0.mods.rawValue, mech: $0.info.mech.name) }
        h.active = me.active; h.snacks = me.snacks; h.gadget = me.gadget; h.gadgetCount = me.gadgets[me.gadget.rawValue]; h.tickets = me.tickets
        switch b.info.mech {
        case .flywheel: h.chargeKind = 1; h.charge = b.charge
        case .airTank, .bow: h.chargeKind = 2; h.charge = b.charge
        case .springer: h.chargeKind = b.needsPrime ? 3 : 0; h.charge = clampf(1 - b.cooldown / max(0.01, b.cycle), 0, 1)
        }
        h.reload = me.reloading > 0 ? 1 - me.reloading / b.reload : 0
        h.eating = me.eating.map { 1 - me.eatTime / $0.time } ?? 0
        h.rollReady = clampf(1 - me.rollCooldown / 2.4, 0, 1)
        h.aiming = aimT > 0.5; h.scoped = b.zoom > 2.4 && aimT > 0.8
        let loose = b.spread * (me.aiming ? 0.4 : 1) * (simd_length(flat(me.vel)) > 3 ? 1.25 : 1) * (me.onGround ? 1 : 1.9)
        h.spread += (CGFloat(7 + loose * 5) + CGFloat(kick) * 6 - h.spread) * 0.4
        if m.mode == .callShot { h.spread = 5 }
        h.alive = m.mode == .royaleSquads ? m.aliveTeams : m.aliveCount; h.tags = me.stats.tags; h.scores = online && m.mode == .brawl ? [m.scores[m.seat], m.scores[1 - m.seat]] : m.scores; h.clock = m.timeLeft
        h.soakTimer = m.soak.timer; h.shrinking = m.soak.shrinking; h.soaked = me.soaked && me.life == .active
        h.soakDistance = max(0, simd_length(V2(me.pos.x, me.pos.z) - m.soak.nextCenter) - m.soak.nextRadius)
        h.place = m.map.place(at: me.pos)?.name ?? "Marlow Point"
        h.prompt = me.life == .active ? (m.mode == .callShot ? nil : m.interaction(for: me)?.label) : me.life == .aboard ? "Launch" : nil
        // Nobody guesses that the juice box is the medkit
        let low = me.life == .active && me.eating == nil && m.mode != .range && m.mode != .callShot
        h.heal = low && me.vest < 60 && me.snacks.contains { $0 > 0 } ? "Eat a snack to heal" : low && me.vest < 35 ? "Find a snack to heal" : nil
        if let g = m.call { h.call = HUDCall(m); if g.phase == .plan && g.problem == nil && m.yours { h.prompt = "Call it" } }
        if now > captionUntil { h.caption = nil }; if now > noticeUntil { h.notice = nil }; if now > chronoUntil { h.chrono = nil }
        h.pops.removeAll { now - $0.born > 0.9 }; h.feed.removeAll { now - $0.born > 5.5 }; h.hurtAngles.removeAll { now - $0.born > 1.1 }; h.sounds.removeAll { now - $0.born > 0.9 }
        h.pos = V2(me.pos.x, me.pos.z); h.yaw = yaw
        h.soakCenter = m.soak.center; h.soakRadius = m.soak.radius; h.nextCenter = m.soak.nextCenter; h.nextRadius = m.soak.nextRadius
        h.mates = m.contenders.filter { $0.id != m.me && $0.team == me.team && $0.life != .out }.map { V2($0.pos.x, $0.pos.z) }
        h.drops = m.chests.filter { !$0.opened && $0.kind != .toy }.map { V2($0.pos.x, $0.pos.z) }
        h.spectating = me.life == .out && m.mode != .brawl ? spectate.flatMap { i in m.contenders.first { $0.id == i }?.name } : nil
        h.reviving = m.contenders.filter { $0.team == me.team && $0.life == .downed }.map(\.reviveProgress).max() ?? 0; h.downTime = me.downTime
        h.lesson = m.range.lesson; h.lessonProgress = m.range.lessonTimer > 0 ? 1 : m.range.lessonProgress; h.drill = m.range.drill; h.score = m.range.score; h.combo = m.range.combo
        // World-space markers
        var marks: [HUDMarker] = []
        func mark(_ key: Int, _ p: V3, _ text: String, _ sym: String, _ c: Int) {
            guard simd_dot(p - camPos, direction(yaw: yaw, pitch: pitch)) > 0.5 else { return }
            marks.append(HUDMarker(id: key, point: onScreen(p), text: text, symbol: sym, color: c))
        }
        for c in m.contenders where c.id != match.me && c.team == me.team && c.life != .out && c.life != .aboard && m.mode != .range && m.mode != .callShot { let d = Int(simd_length(c.pos - me.pos)); mark(c.id, c.pos + V3(0, c.life == .downed ? 1.3 : 2.3, 0), c.life == .downed ? "High-five! \(d) m" : (d > 12 ? "\(d) m" : c.name), c.life == .downed ? "hand.raised.fill" : "arrowtriangle.down.fill", c.life == .downed ? 0xFFD166 : 0x35D0FF) }
        if me.life == .aboard { mark(-1, m.onBarge(BargeModel.spot(0) + V3(0, 2.2, 0)), "You", "arrowtriangle.down.fill", 0x35D0FF) }
        for c in m.chests where !c.opened && c.kind != .toy { mark(1000 + c.id, c.pos + V3(0, c.fall + 3, 0), "\(Int(simd_length(c.pos - me.pos))) m", c.kind == .grail ? "crown.fill" : "shippingbox.fill", c.kind == .grail ? 0xFFC531 : 0x3FA7FF) }
        for (i, s) in m.map.stations.enumerated() where simd_length(s.pos - me.pos) < 28 { mark(5000 + i, s.pos + V3(0, 1.75, 0), s.label, "bell.fill", 0xFFD166) }
        if m.mode == .range { for (i, t) in m.map.targets.enumerated() where t.active && !t.label.isEmpty { mark(6000 + i, t.at(m.time) + V3(0, 0.95, 0), t.label, "", 0xFFFFFF) } }
        if let g = m.call, stunt == nil, g.phase == .plan || g.phase == .attempt { for (i, t) in g.yard.targets.enumerated() where g.phase == .plan || g.call?.route.target == i { mark(7000 + i, t.at(m.time) + V3(0, t.radius + 0.45, 0), t.name, g.call != nil ? "arrowtriangle.down.fill" : "", g.call != nil ? 0xFFC531 : 0xFFFFFF) } }
        h.markers = marks
        let show = m.call.map { g -> Set<TouchButton> in stunt != nil ? [] : !m.yours ? [.pause] : g.phase == .plan ? [.pause, .camera, .fire, .aim, .swap] : g.phase == .attempt ? [.pause, .camera, .fire, .aim] : [.pause] }
        let snap = h, use = h.prompt != nil, aim = aimToggle
        DispatchQueue.main.async { self.hud.s = snap; self.touchFeedback?(use, aim); self.touch.onButtons?(show); self.touch.onPhase?(snap.life, snap.drop?.canThrow ?? false) }
    }
}
