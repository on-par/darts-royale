import SwiftUI
import SceneKit
import GameController
import Combine

@main
struct DartsRoyaleApp: App {
    @UIApplicationDelegateAdaptor(Delegate.self) var delegate
    var body: some Scene { WindowGroup { RootView().statusBarHidden().persistentSystemOverlays(.hidden).preferredColorScheme(.light) } }
}
final class Delegate: NSObject, UIApplicationDelegate {
    func application(_ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        a.isIdleTimerDisabled = true
        AudioEngine.shared.volume = Profile.shared.data.settings.volume; AudioEngine.shared.music = Profile.shared.data.settings.music
        AudioEngine.shared.start(); PadReader.shared.start()
        #if targetEnvironment(simulator)
        DebugLaunch.installPad(); Link.loopback = true
        #endif
        return true
    }
}

/// Launch arguments used for automated captures: -look '{"hair":3,"top":2}' -tab 1 -demo brawl -seed 3 -skip 40 -fp -bot -screen locker
enum DebugLaunch {
    static let args = ProcessInfo.processInfo.arguments
    static func has(_ k: String) -> Bool { args.contains("-" + k) }
    static func value(_ k: String) -> String? { args.firstIndex(of: "-" + k).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
    static var mode: Mode? { value("demo").flatMap(Mode.init(rawValue:)) }
    #if targetEnvironment(simulator)
    static var pad: GCController?
    /// A software gamepad driven through GameController itself, so the real reader and mapper are exercised.
    static func installPad() {
        if has("nopad") { PadReader.shared.ignoreAll = true }
        guard has("fakepad") else { return }
        PadReader.shared.ignoreAll = true
        let c = GCController.withExtendedGamepad(); pad = c
        PadReader.shared.adopt(c, force: true)
        guard let script = value("fakepad") else { return }
        // "2.0:a 2.2:-a 3:ly=1 5:rt=1"
        for step in script.split(separator: " ") {
            let p = step.split(separator: ":"); guard p.count == 2, let t = Double(p[0]) else { continue }
            DispatchQueue.main.asyncAfter(deadline: .now() + t) {
                guard let e = c.extendedGamepad else { return }
                var k = String(p[1]), v: Float = 1
                if k.hasPrefix("-") { k.removeFirst(); v = 0 }
                if let i = k.firstIndex(of: "=") { v = Float(k[k.index(after: i)...]) ?? 0; k = String(k[..<i]) }
                switch k {
                case "a": e.buttonA.setValue(v); case "b": e.buttonB.setValue(v); case "x": e.buttonX.setValue(v); case "y": e.buttonY.setValue(v)
                case "lb": e.leftShoulder.setValue(v); case "rb": e.rightShoulder.setValue(v); case "lt": e.leftTrigger.setValue(v); case "rt": e.rightTrigger.setValue(v)
                case "ly": e.leftThumbstick.setValueForXAxis(0, yAxis: v); case "lx": e.leftThumbstick.setValueForXAxis(v, yAxis: 0)
                case "rx": e.rightThumbstick.setValueForXAxis(v, yAxis: 0); case "ry": e.rightThumbstick.setValueForXAxis(0, yAxis: v)
                case "l3": e.leftThumbstickButton?.setValue(v); case "menu": e.buttonMenu.setValue(v)
                case "up": e.dpad.setValueForXAxis(0, yAxis: v); case "down": e.dpad.setValueForXAxis(0, yAxis: -v); case "left": e.dpad.setValueForXAxis(-v, yAxis: 0); case "right": e.dpad.setValueForXAxis(v, yAxis: 0)
                default: break
                }
            }
        }
    }
    #endif
}

/// Loads worlds off the main thread and keeps them between matches.
final class Worlds: ObservableObject {
    static let shared = Worlds()
    @Published private(set) var marlow: WorldRenderer?
    private var range: WorldRenderer?
    func preload() { DispatchQueue.global(qos: .userInitiated).async { let w = WorldRenderer(Maps.marlowPoint()); _ = w.map.nav; DispatchQueue.main.async { self.marlow = w } } }
    func get(_ mode: Mode, _ done: @escaping (WorldRenderer) -> Void) {
        if mode == .range {
            if let r = range { done(r); return }
            DispatchQueue.global(qos: .userInitiated).async { let w = WorldRenderer(Maps.range()); _ = w.map.nav; DispatchQueue.main.async { self.range = w; done(w) } }
        } else if let m = marlow { done(m) } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.get(mode, done) } }
    }
}

enum Screen: Equatable { case home, versus, callSetup, locker, settings, howTo, playing }

final class AppModel: ObservableObject {
    @Published var screen = Screen.home
    @Published var session: GameSession?
    @Published var loading: String?
    @Published var menuCovered = true      // until the town behind the menus is drawing smoothly
    @Published var portrait = true   // the Locker looks at your face
    @Published var results: ResultInfo?
    private(set) var lastConfig: MatchConfig?
    /// Playing with somebody on another device nearby.
    let link: Link
    private var bag: Set<AnyCancellable> = [], starts = 0

    init() {
        let i = Bundle.main.infoDictionary
        link = Link(version: "\(i?["CFBundleShortVersionString"] ?? "")-\(i?["CFBundleVersion"] ?? "")")
        // @Published speaks before it changes, so look on the next turn of the run loop
        link.$game.removeDuplicates().dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in self?.gameChanged() }.store(in: &bag)
    }
    private func gameChanged() {
        if let g = link.game, let c = link.config(g) { start(c, with: link.lockstep) }
        else if link.game == nil, session?.online == true || loading != nil && lastConfig?.online == true { stop(); screen = .versus }
    }
    /// The name another device shows. Nobody wants to play against "Contender".
    func openLink() {
        let p = Profile.shared.data
        link.open(name: p.name == "Contender" ? (UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone") : p.name, loadout: p.loadout, look: Rival(outfit: p.outfit, paint: p.paint).data)
    }

    func play(_ mode: Mode, arena: Int = 0, call: CallRules = CallRules()) {
        guard loading == nil else { return }
        let p = Profile.shared.data
        var c = MatchConfig(mode: mode, seed: UInt64(DebugLaunch.value("seed") ?? "") ?? UInt64.random(in: 1...UInt64.max), difficulty: p.settings.difficulty, playerName: p.name, loadout: p.loadout, arena: arena)
        c.playerIsBot = DebugLaunch.has("bot"); c.call = call
        #if targetEnvironment(simulator)
        if DebugLaunch.mode == .callShot { c.call.playerBots = c.playerIsBot; if let n = DebugLaunch.value("people").flatMap(Int.init) { c.call.humans = n }
            if let p = DebugLaunch.value("place"), let q = CallPlace.allCases.first(where: { "\($0)" == p }) { c.call.place = q }; if DebugLaunch.has("twists") { c.call.twists = true } }
        #endif
        start(c)
    }
    func start(_ c: MatchConfig, with net: Lockstep? = nil) {
        starts += 1; let turn = starts
        lastConfig = c; results = nil; loading = c.mode.title
        Worlds.shared.get(c.mode) { w in
            // Let the loading card draw before the match is built
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                guard turn == self.starts else { return }
                self.session?.end()
                let rival = net.flatMap { _ in self.link.friend.map { Rival($0.look) } }, link = self.link
                let s = GameSession(config: c, world: w, profile: Profile.shared.data, rival: rival, net: net, flush: { if let net { link.flush(net) } }) {
                    (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.interfaceOrientation == .landscapeLeft
                }
                s.onFinished = { [weak self, weak s] in guard let self, let s, self.session === s, self.results == nil else { return }; self.results = ResultInfo(s.match) }
                if let k = DebugLaunch.value("skip").flatMap(Float.init) { s.fastForward(k) }
                if DebugLaunch.has("fp") { s.toggleCamera() }
                self.session = s; self.screen = .playing      // the card stays up until the first frames are out
                #if targetEnvironment(simulator)
                if let t = DebugLaunch.value("capture").flatMap(Double.init) { DispatchQueue.main.asyncAfter(deadline: .now() + 4) { AudioEngine.shared.capture(seconds: t) } }
                #endif
            }
        }
    }
    func again() { if session?.online == true { link.playAgain(); return }; guard var c = lastConfig else { return }; c.seed = .random(in: 1...UInt64.max); c.difficulty = Profile.shared.data.settings.difficulty; start(c) }
    func ready(_ s: GameSession) { guard s === session else { return }; s.held = false; withAnimation(.easeOut(duration: 0.3)) { loading = nil } }
    func menuReady() { withAnimation(.easeOut(duration: 0.3)) { menuCovered = false } }
    func quit() { let together = session?.online == true; stop(); if together { link.leaveGame(); screen = .versus } }
    private func stop() { starts += 1; session?.end(); session = nil; loading = nil; menuCovered = true; results = nil; screen = .home; AudioEngine.shared.setMusic(true) }
}

struct RootView: View {
    @StateObject private var app = AppModel()
    @ObservedObject private var worlds = Worlds.shared
    var body: some View {
        ZStack {
            Color(hex: 0x5DB7E8).ignoresSafeArea()
            if app.screen == .playing, let s = app.session { GameView(session: s).id(ObjectIdentifier(s)) }
            else if let w = worlds.marlow {
                MenuBackdrop(world: w, locker: app.screen == .locker, portrait: app.portrait, ready: app.menuReady).ignoresSafeArea()
                if !app.menuCovered { switch app.screen {
                case .home: HomeView()
                case .locker: LockerView()
                case .callSetup: CallSetupView()
                case .versus: VersusView(link: app.link)
                case .settings: SettingsView { app.screen = .home }
                case .howTo: HowToView { app.screen = .home }
                case .playing: EmptyView()
                } }
            }
            if let l = app.loading { LoadingCard(title: l, line: "Priming springs, handing out snacks…").transition(.opacity).zIndex(1) }
            else if app.menuCovered && app.screen != .playing { LoadingCard(title: "Darts Royale", line: "Filling the paddling pools…").transition(.opacity).zIndex(1) }
        }
        .environmentObject(app)
        .onAppear {
            #if targetEnvironment(simulator)
            Profile.shared.data.settings.quality = DebugLaunch.value("quality").flatMap(Int.init).flatMap(Quality.init(rawValue:)) ?? .high
            #endif
            worlds.preload(); AudioEngine.shared.setMusic(true)
            #if targetEnvironment(simulator)
            if let j = DebugLaunch.value("look")?.data(using: .utf8), let o = try? JSONDecoder().decode(Outfit.self, from: j) { Profile.shared.data.outfit = o; if o.person == nil { Profile.shared.data.outfit.person = 0 } }
            #endif
            if let s = DebugLaunch.value("screen") { app.screen = ["locker": .locker, "settings": .settings, "call": .callSetup, "howto": .howTo, "versus": .versus][s] ?? .home }
            if let m = DebugLaunch.mode { app.play(m, arena: Int(DebugLaunch.value("arena") ?? "") ?? 0) }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in app.link.wake() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in if app.results == nil { app.session?.setPaused(true) } }
    }
}

struct LoadingCard: View {
    let title: String, line: String
    @State private var spin = false
    var body: some View {
        ZStack {
            Color(hex: 0x5DB7E8).ignoresSafeArea()
            VStack(spacing: 12) {
                Image(systemName: "target").font(.system(size: 46, weight: .black)).foregroundStyle(Ink.orange).rotationEffect(.degrees(spin ? 360 : 0))
                Text(title).font(.toy(30)).foregroundStyle(Ink.navy)
                Text(line).font(.label(15)).foregroundStyle(Ink.navy.opacity(0.75))
            }.padding(28).dieCut(Ink.cream, radius: 26, edge: 5)
        }.onAppear { withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) { spin = true } }
    }
}

/// The live town behind the menus, with your Contender in front of it.
struct MenuBackdrop: UIViewRepresentable {
    let world: WorldRenderer
    let locker: Bool, portrait: Bool, ready: () -> Void
    @ObservedObject var profile = Profile.shared
    final class Coord: NSObject, PipelineSource {
        var hasSea: Bool { world?.hasSea ?? false }
        var shutter: Float { 0 }
        var movers: [Mover] { (figure.map { [Mover($0.root, V3(0, 1.02, 0), V3(0.75, 0.98, 0.85))] } ?? []) + (world?.movers ?? []) }
        let scene = SCNScene(), cam = SCNNode(), stage = SCNNode()
        var figure: CharacterNode?, dummy = Contender(id: 0, name: "", team: 0, isPlayer: false)
        var key = "", locker = false, portrait = false, t: Float = 0, last: TimeInterval = 0, blend: Float = 0, near: Float = 0
        weak var world: WorldRenderer?
        func frame(_ r: SCNSceneRenderer, at time: TimeInterval) {
            if last == 0 { last = time }
            let dt = Float(min(0.1, time - last)); last = time; t += dt
            SCNTransaction.begin(); SCNTransaction.animationDuration = 0; defer { SCNTransaction.commit() }
            world?.update(dt, in: scene)
            let face = locker && portrait
            blend += ((locker ? 1 : 0) - blend) * min(1, dt * 5); near += ((face ? 1 : 0) - near) * min(1, dt * 5)
            // Standing on the pier approach with the wheel and the sea behind
            let at = V3(-1.75, 0.42, 113.5)
            let home = V3(0.3, 1.7, 109.3), close = V3(-0.55, 1.5, 111.0)
            cam.simdPosition = lerp3(lerp3(home, close, blend), V3(-1.33, 2.12, 112.28), near) + (1 - near) * V3(sin(t * 0.25) * 0.12, sin(t * 0.33) * 0.05, 0)
            let look = lerp3(lerp3(V3(0.1, 1.95, 113.5), V3(-0.75, 1.3, 113.5), blend), V3(-1.33, 2.0, 113.5), near), d = simd_normalize(look - cam.simdPosition), yp = yawPitch(d)
            cam.simdOrientation = simd_quatf(angle: yp.yaw, axis: V3(0, 1, 0)) * simd_quatf(angle: yp.pitch, axis: V3(1, 0, 0))
            dummy.pos = at; dummy.prevPos = at; dummy.yaw = -0.35 + (locker ? sin(t * 0.5) * 0.9 + 0.2 : sin(t * 0.4) * 0.12); dummy.pitch = 0.05 + sin(t * 0.9) * 0.03
            if face { dummy.yaw = sin(t * 0.6) * 0.75 }
            dummy.sprinting = face      // carries the blaster low, out of the way of your face
            figure?.update(dummy, dt: dt, alpha: 1)
        }
        func refresh(_ p: ProfileData) {
            let o = p.outfit, k = "\(o)-\(p.paint.hashValueKey)\(p.loadout)"
            guard k != key else { return }
            key = k; figure?.root.removeFromParentNode()
            let c = CharacterNode(outfit: p.outfit, relation: .own); dummy.hands = [Blaster(p.loadout, tier: 1)]; dummy.vest = 100
            c.setBlaster(dummy.blaster, paint: p.paint); scene.rootNode.addChildNode(c.root); figure = c
        }
    }
    func makeCoordinator() -> Coord { Coord() }
    func makeUIView(context: Context) -> PipelineView {
        let c = context.coordinator
        c.world = world; world.attach(to: c.scene, quality: profile.data.settings.quality)
        let cam = SCNCamera(); cam.fieldOfView = 44; cam.projectionDirection = .vertical; cam.zNear = 0.1; cam.zFar = 900;
        c.cam.camera = cam; c.scene.rootNode.addChildNode(c.cam)
        c.refresh(profile.data); c.locker = locker; c.portrait = portrait
        let v = PipelineView(scene: c.scene, camera: c.cam); v.source = c; v.onReady = ready; v.quality = profile.data.settings.quality; v.accessibilityElementsHidden = true
        return v
    }
    func updateUIView(_ v: PipelineView, context: Context) { v.quality = profile.data.settings.quality; context.coordinator.locker = locker; context.coordinator.portrait = portrait; context.coordinator.refresh(profile.data) }
}
