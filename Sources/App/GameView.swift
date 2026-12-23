import SwiftUI
import SceneKit

struct GameView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var pad = PadReader.shared
    @ObservedObject var hud: HUDModel
    let session: GameSession
    init(session: GameSession) { self.session = session; hud = session.hud }
    @State private var inSettings = false
    var body: some View {
        ZStack {
            Stage(session: session, pad: pad.controller != nil, active: !hud.paused && app.results == nil).ignoresSafeArea()
            HUDView(session: session, model: hud, pad: pad.controller != nil).opacity(hud.paused || app.results != nil ? 0 : 1)
            if let r = app.results { ResultsView(r: r).transition(.move(edge: .bottom).combined(with: .opacity)) }
            else if !hud.paused, let c = hud.s.call, let n = c.passTo { PassCard(session: session, name: n, why: c.passWhy) }
            else if hud.paused {
                Color.black.opacity(0.4).ignoresSafeArea()
                if inSettings { SettingsView { inSettings = false; session.settings = Profile.shared.data.settings } }
                else { PauseView(session: session) { inSettings = true } }
            }
        }
        .animation(.spring(duration: 0.4), value: app.results != nil)
        .onAppear { PadReader.shared.onDisconnect = { [weak session] in session?.setPaused(true) } }
    }
}

struct PauseView: View {
    @EnvironmentObject var app: AppModel
    let session: GameSession, settings: () -> Void
    var body: some View {
        NavScreen(initial: "resume", back: { session.setPaused(false) }) {
            VStack(spacing: 11) {
                Text("Paused").font(.toy(28)).foregroundStyle(Ink.navy)
                ToyButton(id: "resume", title: "Back to it", symbol: "play.fill", wide: true) { session.setPaused(false) }
                ToyButton(id: "camera", title: "Switch camera", symbol: "camera.fill", color: Ink.teal, wide: true) { session.toggleCamera(); session.setPaused(false) }
                ToyButton(id: "settings", title: "Settings", symbol: "gearshape.fill", color: Color(hex: 0x2D6CDF), wide: true, action: settings)
                ToyButton(id: "quit", title: session.match.mode == .range ? "Leave the range" : "Leave match", symbol: "door.left.hand.open", color: .white, ink: Ink.navy, wide: true) { app.quit() }
            }.padding(20).frame(width: 300).dieCut(Ink.cream, radius: 24, edge: 5)
        }
    }
}

/// SCNView plus the UIKit touch layer.
struct Stage: UIViewRepresentable {
    let session: GameSession
    let pad: Bool, active: Bool
    final class Host: UIView {
        let scn = SCNView(); let touch: TouchLayer
        init(_ s: GameSession) {
            touch = TouchLayer(s.touch); super.init(frame: .zero)
            scn.scene = s.scene; scn.pointOfView = s.cameraNode; scn.delegate = s; scn.isPlaying = true; scn.rendersContinuously = true; scn.isUserInteractionEnabled = false
            if DebugLaunch.has("stats") { scn.showsStatistics = true }
            addSubview(scn); addSubview(touch)
        }
        required init?(coder: NSCoder) { fatalError() }
        override func layoutSubviews() { super.layoutSubviews(); scn.frame = bounds; touch.frame = bounds }
    }
    func makeUIView(context: Context) -> Host {
        let h = Host(session)
        h.touch.onPause = { [weak session] in session?.setPaused(true) }; h.touch.onCamera = { [weak session] in session?.toggleCamera() }
        session.touchFeedback = { [weak h] use, aim in h?.touch.useVisible = use; h?.touch.aimToggled = aim }
        return h
    }
    func updateUIView(_ h: Host, context: Context) {
        let s = session.settings
        h.touch.settings = s
        if h.touch.isHidden != (pad || !active) { h.touch.isHidden = pad || !active; h.touch.reset() }
        h.scn.preferredFramesPerSecond = s.fps60 ? 60 : 30
        h.scn.antialiasingMode = s.quality == .low ? .none : s.quality == .medium ? .multisampling2X : .multisampling4X
        let native = h.traitCollection.displayScale > 0 ? h.traitCollection.displayScale : 2
        h.scn.contentScaleFactor = s.quality == .low ? min(native, 1.5) : s.quality == .medium ? min(native, 2) : min(native, 2.5)
    }
}
