import SwiftUI

/// Two devices in one room: find each other, pick a game, play. The rules for finding and keeping the other device are in Link.swift.
struct VersusView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var link: Link
    @AppStorage("versus.call") private var call = false
    @AppStorage("versus.arena") private var arena = 0
    @AppStorage("versus.place") private var place = 0
    @AppStorage("versus.quick") private var quick = false
    @AppStorage("versus.twists") private var twists = true
    private func leave() { link.close(); app.screen = .home }
    private var key: String { switch link.status { case .linked: return link.isHost ? "host" : "guest"; default: return "find" } }
    var body: some View {
        NavScreen(initial: link.status == .linked && link.isHost ? "go" : "back", back: leave) {
            VStack(alignment: .leading, spacing: 12) {
                HStack { ToyButton(id: "back", title: link.status == .linked ? "Disconnect" : "Back", symbol: "chevron.left", color: Ink.cream, ink: Ink.navy, size: 14, action: leave); Text("Play together").font(.toy(24)).foregroundStyle(.white).outlined() }
                VStack(alignment: .leading, spacing: 12) {
                    if link.status == .linked { if link.isHost { pick } else { guest } } else { find }
                }.foregroundStyle(Ink.navy).padding(16).frame(maxWidth: 540, alignment: .leading).dieCut(Ink.cream, radius: 20, edge: 4)
                Spacer(minLength: 0)
            }.padding(.horizontal, 16).padding(.vertical, 12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }.id(key)
        .onAppear { app.openLink(); debug() }
        .onChange(of: link.peers) { _, _ in debug() }.onChange(of: link.status) { _, _ in debug() }
    }

    @ViewBuilder private var find: some View {
        if case .joining(let n) = link.status { busy("Calling \(n)…") }
        else {
            if link.peers.isEmpty { busy("Looking for players nearby…") } else { Text("Tap who you want to play").font(.toy(18)) }
            ForEach(link.peers) { p in ToyButton(id: p.id, title: "Play \(p.name)", symbol: "person.fill", color: Ink.teal, size: 18, wide: true) { link.join(p) } }
            Text("Open Play together on both devices. They need to be on the same Wi-Fi, or just close together with Wi-Fi turned on.").font(.label(13)).opacity(0.75).fixedSize(horizontal: false, vertical: true)
        }
        if let p = link.problem {
            Text(p).font(.label(14)).foregroundStyle(Ink.orange).fixedSize(horizontal: false, vertical: true)
            if p == Link.blocked { ToyButton(id: "allow", title: "Open Settings", symbol: "gearshape.fill", color: Ink.sun, ink: Ink.navy, size: 15) { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } } }
        }
    }
    private func busy(_ s: String) -> some View { HStack(spacing: 10) { ProgressView().tint(Ink.orange); Text(s).font(.toy(18)) } }

    @ViewBuilder private var guest: some View {
        connected
        busy("\(link.friend?.name ?? "Your friend") is picking the game…")
    }
    private var connected: some View {
        HStack(spacing: 8) { Image(systemName: link.quiet ? "wifi.exclamationmark" : "checkmark.circle.fill").foregroundStyle(link.quiet ? Ink.orange : Color(hex: 0x3A9B3F)); Text(link.quiet ? "Trying to reach \(link.friend?.name ?? "them")…" : "Connected to \(link.friend?.name ?? "")").lineLimit(1) }.font(.toy(17))
    }
    @ViewBuilder private var pick: some View {
        connected
        chips("g", ["1v1 Brawl", "Call Your Shot"], call ? 1 : 0) { call = $0 == 1 }
        if call {
            chips("p", CallPlace.allCases.map(\.name), place) { place = $0 }
            HStack(spacing: 12) { chips("w", ["FOAM", "POP"], quick ? 1 : 0) { quick = $0 == 1 }; chips("t", ["Twists", "No twists"], twists ? 0 : 1) { twists = $0 == 0 } }
            Text("Each on your own screen. When it's not your turn, you watch.").font(.label(12)).opacity(0.7)
        } else {
            chips("a", Match.arenas.map(\.name), arena) { arena = $0 }
            Text("First to 10 tags, or most after five minutes.").font(.label(12)).opacity(0.7)
        }
        ToyButton(id: "go", title: "Start", symbol: "play.fill", size: 18, wide: true, action: start)
    }
    private func start() {
        link.start(GameCall(mode: call ? .callShot : .brawl, arena: arena, place: CallPlace(rawValue: place) ?? .beach, quick: quick, twists: twists, line: Profile.shared.data.settings.aimLine ?? .short))
    }
    private func chips(_ key: String, _ names: [String], _ sel: Int, _ set: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 8) {
            ForEach(names.indices, id: \.self) { i in
                let go = { set(i); AudioEngine.shared.play(.ui, 0.5) }
                Button(action: go) { Text(names[i]).font(.label(14)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(sel == i ? .white : Ink.navy).frame(maxWidth: .infinity, minHeight: 44).background(RoundedRectangle(cornerRadius: 11).fill(sel == i ? Ink.teal : Ink.navy.opacity(0.09))) }
                    .buttonStyle(.plain).nav("\(key)\(i)", radius: 11, go).accessibilityAddTraits(sel == i ? .isSelected : [])
            }
        }
    }
    /// Captures: -screen versus -versus join on one simulator, -versus brawl or -versus callShot on the other.
    private func debug() {
        #if targetEnvironment(simulator)
        guard let v = DebugLaunch.value("versus") else { return }
        DispatchQueue.main.async {
            if v == "join", link.status == .looking, let p = link.peers.first { link.join(p) }
            if let m = Mode(rawValue: v), link.status == .linked, link.isHost, link.game == nil { call = m == .callShot; start() }
        }
        #endif
    }
}

/// The match is standing still because the other device is not answering.
struct LostCard: View {
    @EnvironmentObject var app: AppModel
    let drifted: Bool, name: String
    var body: some View {
        NavScreen(initial: "leave") {
            VStack(spacing: 11) {
                if drifted { Text("The two games got out of step").font(.toy(22)); Text("Sorry! Leave and start a new one.").font(.label(14)) }
                else { ProgressView().tint(Ink.orange); Text("Waiting for \(name)…").font(.toy(22)); Text("It carries on by itself once they're back.").font(.label(14)) }
                ToyButton(id: "leave", title: "Leave match", symbol: "door.left.hand.open", color: .white, ink: Ink.navy, size: 15) { app.quit() }
            }.foregroundStyle(Ink.navy).padding(20).frame(width: 340).multilineTextAlignment(.center).dieCut(Ink.cream, radius: 24, edge: 5)
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.black.opacity(0.3).ignoresSafeArea())
    }
}
