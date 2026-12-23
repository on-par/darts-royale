import Foundation
import Network

/// What two people agreed to play. The host makes one, and both devices build the same match from it.
struct GameCall: Codable, Equatable {
    var id: UInt32 = 0, seed: UInt64 = 0, hostSeat = 0
    var mode = Mode.brawl, arena = 0
    var place = CallPlace.beach, quick = false, twists = true, line = AimLine.short
}

/// Everything one device tells the other outside a match. Sent whole, ten times a second, so nothing needs resending.
struct LinkState: Codable, Equatable {
    var version: String, id: String, name: String
    var loadout = 6, look = Data()          // how to draw them; the app knows what is inside
    var n = 0                               // newer beats older
    var game: GameCall?                     // host only
    var left: UInt32 = 0, again: UInt32 = 0 // the game they walked out of, the game they want a rematch of
    var bye = false, busy = false
}

/// Finds another device nearby and keeps a line open to it. There is no server: the devices see each other over the
/// Wi-Fi they share, or straight across the room when there is none. Use from the main thread.
final class Link: ObservableObject {
    struct Peer: Identifiable, Equatable { let id: String, name: String, version: String, endpoint: NWEndpoint }
    enum Status: Equatable { case off, looking, joining(String), linked }

    @Published private(set) var status = Status.off
    @Published private(set) var peers: [Peer] = []
    @Published private(set) var friend: LinkState?
    @Published private(set) var problem: String?
    @Published private(set) var game: GameCall?
    @Published private(set) var quiet = false           // nothing heard for a moment
    @Published private(set) var askedAgain = false
    private(set) var lockstep: Lockstep?
    private(set) var isHost = false
    var friendWantsAgain: Bool { game != nil && friend?.again == game?.id }

    static let service = "_dartsroyale._udp"
    /// Tests and simulators only. A Mac's firewall drops calls to its own network address, so they find each other the real way but connect inside the machine.
    static var loopback = false
    private let insidePort = UInt16.random(in: 20000...60000)
    private var me: LinkState
    private let net = DispatchQueue(label: "darts.link", qos: .userInteractive)
    private var listener: NWListener?, browser: NWBrowser?
    private var wire: NWConnection?, callers: [ObjectIdentifier: NWConnection] = [:]
    private var target: Peer?, heard = Date(), dialled = Date(), heardN = 0, timer: Timer?, games: UInt32 = 0
    private let out = Outlet()
    /// The render thread sends through this, whichever connection is current.
    private final class Outlet {
        private let lock = NSLock(); private var c: NWConnection?, l: Lockstep?
        func set(_ c: NWConnection?) { lock.lock(); self.c = c; lock.unlock() }
        func set(_ l: Lockstep?) { lock.lock(); self.l = l; lock.unlock() }
        func send(_ d: Data) { lock.lock(); let c = c; lock.unlock(); c?.send(content: d, completion: .idempotent) }
        func receive(_ d: Data) { lock.lock(); let l = l; lock.unlock(); l?.receive(d) }
    }

    init(version: String) { me = LinkState(version: version, id: String(UInt64.random(in: .min ... .max), radix: 36), name: "Contender") }
    deinit { timer?.invalidate() }

    /// Sends this frame's inputs. Safe from any thread.
    func flush(_ l: Lockstep) { out.send(l.packet()) }

    private static func parameters() -> NWParameters {
        let p = NWParameters.udp
        p.includePeerToPeer = true; p.serviceClass = .interactiveVideo; p.allowLocalEndpointReuse = true
        return p
    }

    // MARK: Finding each other

    func open(name: String, loadout: Int, look: Data) {
        me.name = String(name.prefix(24)); me.loadout = loadout; me.look = look
        guard status == .off else { return }
        status = .looking; problem = nil
        listen(); browse()
        timer?.invalidate()
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.beat() }
        timer = t; RunLoop.main.add(t, forMode: .common)
    }
    func close() {
        if status == .linked { me.bye = true; tell(); tell(); tell() }
        let old = wire; net.asyncAfter(deadline: .now() + 0.3) { old?.cancel() }
        wire = nil; reset(); browser?.cancel(); browser = nil; listener?.cancel(); listener = nil
        timer?.invalidate(); timer = nil; peers = []; status = .off
    }
    /// Back to looking, with a reason if there is one.
    private func drop(_ why: String?) {
        guard status != .off else { return }
        wire?.cancel(); wire = nil; reset()
        problem = why; status = .looking
        listener?.cancel(); listener = nil; listen(); browse()
    }
    private func reset() {
        out.set(nil as NWConnection?); setGame(nil); friend = nil; target = nil; quiet = false; heardN = 0; isHost = false
        for c in callers.values { c.cancel() }; callers = [:]
        me.bye = false; me.busy = false; me.left = 0; me.again = 0; me.game = nil
    }

    private var advert: NWListener.Service {
        NWListener.Service(name: me.id, type: Self.service, txtRecord: NWTXTRecord(["id": me.id, "name": me.name, "v": me.version].merging(Self.loopback ? ["port": "\(insidePort)"] : [:]) { a, _ in a }))
    }
    private func listen() {
        guard listener == nil, let l = try? NWListener(using: Self.parameters(), on: Self.loopback ? NWEndpoint.Port(rawValue: insidePort)! : .any) else { return }
        l.service = advert
        l.newConnectionHandler = { [weak self] c in DispatchQueue.main.async { self?.answer(c) } }
        l.stateUpdateHandler = { [weak self, weak l] s in DispatchQueue.main.async {
            guard let self, let l, l === self.listener else { return }
            switch s { case .waiting(let e): self.explain(e); case .failed(let e): self.explain(e); l.cancel(); self.listener = nil; default: break }
        } }
        listener = l; l.start(queue: net)
    }
    private func browse() {
        guard browser == nil else { return }
        let p = NWParameters(); p.includePeerToPeer = true
        let b = NWBrowser(for: .bonjourWithTXTRecord(type: Self.service, domain: nil), using: p)
        b.browseResultsChangedHandler = { [weak self] rs, _ in
            let found = rs.compactMap { r -> Peer? in
                guard case .bonjour(let t) = r.metadata, let id = t["id"], let name = t["name"] else { return nil }
                let inside = Self.loopback ? t["port"].flatMap(NWEndpoint.Port.init).map { NWEndpoint.hostPort(host: "127.0.0.1", port: $0) } : nil
                return Peer(id: id, name: String(name.prefix(24)), version: t["v"] ?? "", endpoint: inside ?? r.endpoint)
            }
            DispatchQueue.main.async { guard let self, self.browser != nil else { return }; self.peers = found.filter { $0.id != self.me.id }.sorted { $0.id < $1.id } }
        }
        b.stateUpdateHandler = { [weak self, weak b] s in DispatchQueue.main.async {
            guard let self, let b, b === self.browser else { return }
            switch s { case .waiting(let e): self.explain(e); case .ready: self.problem = self.problem == Self.blocked ? nil : self.problem; case .failed(let e): self.explain(e); b.cancel(); self.browser = nil; default: break }
        } }
        browser = b; b.start(queue: net)
    }
    static let blocked = "Darts Royale can't look for other players. Turn on Local Network for it in the Settings app, under Privacy & Security."
    private func explain(_ e: NWError) { if case .dns(let c) = e, c == -65570 { problem = Self.blocked } }     // kDNSServiceErr_PolicyDenied

    func join(_ p: Peer) {
        guard status == .looking else { return }
        guard p.version == me.version else { problem = "\(p.name) has a different version of the game. Update both devices, then try again."; return }
        problem = nil; target = p; status = .joining(p.name); heard = Date()
        dial()
    }
    private func dial() {
        guard let t = target else { return }
        dialled = Date(); wire?.cancel()
        let c = NWConnection(to: t.endpoint, using: Self.parameters())
        use(c); hear(c); c.start(queue: net)
    }
    private func use(_ c: NWConnection) { wire = c; out.set(c) }

    /// Someone called. They are only let in once they have said who they are.
    private func answer(_ c: NWConnection) {
        guard status != .off, callers.count < 8 else { c.cancel(); return }
        callers[ObjectIdentifier(c)] = c
        hear(c); c.start(queue: net)
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in if self?.callers.removeValue(forKey: ObjectIdentifier(c)) != nil { c.cancel() } }
    }
    private func hear(_ c: NWConnection) {
        c.receiveMessage { [weak self, weak c] d, _, _, e in
            guard let self, let c else { return }
            if let d, let kind = d.first {
                if kind == Wire.input { self.out.receive(d) }
                else if kind == Wire.state, d.count < 8000, let s = try? JSONDecoder().decode(LinkState.self, from: d.dropFirst()) { DispatchQueue.main.async { self.got(s, on: c) } }
            }
            if e == nil { self.hear(c) }
        }
    }

    // MARK: Talking

    private func tell() { me.n += 1; if let j = try? JSONEncoder().encode(me) { out.send(Data([Wire.state]) + j) } }

    private func got(_ s: LinkState, on c: NWConnection) {
        guard s.id != me.id, s.name.count <= 24, status != .off else { return }
        if c !== wire {
            guard callers[ObjectIdentifier(c)] != nil, !s.bye else { return }
            if status == .linked {
                if s.id == friend?.id { guard isHost else { return } }                          // the same friend on a fresh line
                else { refuse(c); return }
            } else if case .joining = status {
                // Both tapped at once. The one with the smaller id answers, the other keeps calling
                guard s.id == target?.id, me.id < s.id else { return }
            }
            guard s.version == me.version else { refuse(c); return }
            callers[ObjectIdentifier(c)] = nil
            wire?.cancel(); use(c)
            if status != .linked { isHost = true; linked() }
        } else if status != .linked {
            if s.busy { drop("\(s.name) is already playing with someone."); return }
            guard s.version == me.version, s.id == target?.id else { return }
            isHost = false; linked()
        }
        guard s.n > heardN else { return }
        heardN = s.n; heard = Date(); if quiet { quiet = false; if isHost { listener?.service = nil } }
        if s.bye { drop("\(s.name) left."); return }
        if friend != s { friend = s }
        if isHost {
            if let g = game, s.left == g.id { me.game = nil; setGame(nil); tell() }
            rematch()
        } else if s.game != game, s.game?.id != me.left || s.game == nil { setGame(s.game) }
    }
    private func refuse(_ c: NWConnection) {
        var s = me; s.busy = true; s.game = nil
        if let j = try? JSONEncoder().encode(s) { c.send(content: Data([Wire.state]) + j, completion: .idempotent) }
    }
    private func linked() {
        status = .linked; problem = nil; heard = Date(); quiet = false
        // Looking for devices makes the radio hop between channels, which costs smoothness, so stop
        browser?.cancel(); browser = nil; peers = []
        if isHost { listener?.service = nil } else { listener?.cancel(); listener = nil }
        tell()
    }

    /// Ten times a second.
    private func beat() {
        switch status {
        case .off: return
        case .looking: if listener == nil { listen() }; if browser == nil { browse() }
        case .joining(let name):
            tell()
            if Date().timeIntervalSince(heard) > 8 { drop("Couldn't reach \(name). Check that both devices are on the same Wi-Fi.") }
        case .linked:
            tell()
            let gone = Date().timeIntervalSince(heard)
            if gone > 1.5 && !quiet { quiet = true }
            if gone > (game == nil ? 10 : 60) { drop("Lost \(friend?.name ?? "the other player")."); return }
            if gone > 2.5 && Date().timeIntervalSince(dialled) > 3 { reconnect() }
        }
    }
    private func reconnect() {
        dialled = Date()
        if isHost { if listener == nil { listen() } else { listener?.service = advert } } else { dial() }
    }
    /// The app came back from the background, where iOS closes its connections.
    func wake() {
        guard status != .off else { return }
        browser?.cancel(); browser = nil; listener?.cancel(); listener = nil
        if status == .linked { heard = Date().addingTimeInterval(-2); reconnect() } else { listen(); browse() }
    }

    // MARK: Games

    /// Host only.
    func start(_ g: GameCall) {
        guard isHost, status == .linked else { return }
        var g = g
        games += 1; g.id = UInt32.random(in: 1 ... .max); g.seed = .random(in: 1 ... .max); g.hostSeat = Int(games + 1) % 2      // take turns going first
        me.game = g; setGame(g); tell()
    }
    func leaveGame() {
        guard let g = game else { return }
        me.left = g.id; if isHost { me.game = nil }
        setGame(nil); tell()
    }
    func playAgain() { guard let g = game else { return }; me.again = g.id; askedAgain = true; tell(); if isHost { rematch() } }
    private func rematch() { if let g = game, me.again == g.id, friend?.again == g.id { start(g) } }

    private func setGame(_ g: GameCall?) {
        guard g != game else { return }
        lockstep = g.map { Lockstep(game: $0.id, seat: isHost ? $0.hostSeat : 1 - $0.hostSeat) }
        out.set(lockstep); askedAgain = false
        game = g
    }
    /// The match both devices build.
    func config(_ g: GameCall) -> MatchConfig? {
        guard let f = friend, let l = lockstep, g.mode == .brawl || g.mode == .callShot else { return nil }
        func card(_ s: LinkState) -> PlayerCard { PlayerCard(name: s.name, loadout: Arsenal.all.contains { $0.id == s.loadout && $0.weight > 0 } ? s.loadout : 6) }
        var host = card(isHost ? me : f), guest = card(isHost ? f : me)
        if host.name == guest.name { host.name += " 1"; guest.name += " 2" }
        var c = MatchConfig(mode: g.mode, seed: g.seed, arena: max(0, min(Match.arenas.count - 1, g.arena)))
        c.players = g.hostSeat == 0 ? [host, guest] : [guest, host]; c.seat = l.seat; c.playerName = c.players[c.seat].name
        c.call = CallRules(humans: 2, bots: 0, word: g.quick ? "POP" : "FOAM", line: g.line, place: g.place, twists: g.twists)
        return c
    }
}
