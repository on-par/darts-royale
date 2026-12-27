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
            Stage(session: session, pad: pad.controller != nil, active: !hud.paused && app.results == nil, ready: { [weak app, weak session] in if let session { app?.ready(session) } }).ignoresSafeArea()
            HUDView(session: session, model: hud, pad: pad.controller != nil).opacity(hud.paused || app.results != nil ? 0 : 1)
            if let r = app.results { ResultsView(link: app.link, r: r).transition(.move(edge: .bottom).combined(with: .opacity)) }
            else if !hud.paused, let c = hud.s.call, let n = c.passTo { PassCard(session: session, name: n, why: c.passWhy) }
            else if hud.paused {
                Color.black.opacity(0.4).ignoresSafeArea()
                if inSettings { SettingsView { inSettings = false; session.settings = Profile.shared.data.settings } }
                else { PauseView(session: session) { inSettings = true } }
            } else if hud.drifted || hud.waiting { LostCard(drifted: hud.drifted, name: app.link.friend?.name ?? "your friend") }
        }
        .animation(.spring(duration: 0.4), value: app.results != nil)
        .onAppear { PadReader.shared.onDisconnect = { [weak session] in session?.setPaused(true) } }
    }
}

struct PauseView: View {
    @EnvironmentObject var app: AppModel
    let session: GameSession, settings: () -> Void
    var body: some View {
        NavScreen(initial: "resume", back: { session.setPaused(false) }, start: { session.setPaused(false) }) {
            VStack(spacing: 11) {
                Text(session.online ? "Menu" : "Paused").font(.toy(28)).foregroundStyle(Ink.navy)
                if session.online { Text("The game is still going!").font(.label(13)).foregroundStyle(Ink.orange) }
                ToyButton(id: "resume", title: "Back to it", symbol: "play.fill", wide: true) { session.setPaused(false) }
                ToyButton(id: "camera", title: "Switch camera", symbol: "camera.fill", color: Ink.teal, wide: true) { session.toggleCamera(); session.setPaused(false) }
                ToyButton(id: "settings", title: "Settings", symbol: "gearshape.fill", color: Color(hex: 0x2D6CDF), wide: true, action: settings)
                ToyButton(id: "quit", title: session.match.mode == .range ? "Leave the range" : "Leave match", symbol: "door.left.hand.open", color: .white, ink: Ink.navy, wide: true) { app.quit() }
            }.padding(20).frame(width: 300).dieCut(Ink.cream, radius: 24, edge: 5)
        }
    }
}

/// The rendered scene plus the UIKit touch layer.
struct Stage: UIViewRepresentable {
    let session: GameSession
    let pad: Bool, active: Bool, ready: () -> Void
    final class Host: UIView {
        let scn: PipelineView, touch: TouchLayer; private let session: GameSession
        init(_ s: GameSession) {
            touch = TouchLayer(s.touch); scn = PipelineView(scene: s.scene, camera: s.cameraNode); session = s; super.init(frame: .zero)
            scn.source = s
            addSubview(scn); addSubview(touch)
        }
        required init?(coder: NSCoder) { fatalError() }
        override func layoutSubviews() { super.layoutSubviews(); scn.frame = bounds; touch.frame = bounds; session.viewSize = bounds.size }
    }
    func makeUIView(context: Context) -> Host {
        let h = Host(session); h.scn.onReady = ready
        h.touch.onPause = { [weak session] in session?.setPaused(true) }; h.touch.onCamera = { [weak session] in session?.toggleCamera() }
        session.touchFeedback = { [weak h] use, aim in h?.touch.useVisible = use; h?.touch.aimToggled = aim }
        return h
    }
    func updateUIView(_ h: Host, context: Context) {
        let s = session.settings
        h.touch.settings = s
        if h.touch.isHidden != (pad || !active) { h.touch.isHidden = pad || !active; h.touch.reset() }
        h.scn.fps = s.fps60 ? 60 : 30; h.scn.quality = s.quality
    }
}
