import Foundation

// The browser's front door: what App.swift is on iOS. The page calls the functions at the bottom; the game answers with a list of draws and JSON.

/// Just enough JSON to describe a screen.
struct JSON {
    private(set) var s = "{"
    private var first = true
    private mutating func key(_ k: String) { if !first { s += "," }; first = false; s += "\"\(k)\":" }
    static func quote(_ t: String) -> String {
        var o = "\""
        for u in t.unicodeScalars { switch u { case "\"": o += "\\\""; case "\\": o += "\\\\"; case "\n": o += "\\n"; default: o.unicodeScalars.append(u) } }
        return o + "\""
    }
    static func n(_ v: Float) -> String { v.isFinite ? "\((v * 1000).rounded() / 1000)" : "0" }
    mutating func put(_ k: String, _ v: Float) { key(k); s += JSON.n(v) }
    mutating func put(_ k: String, _ v: Int) { key(k); s += "\(v)" }
    mutating func put(_ k: String, _ v: Bool) { key(k); s += v ? "true" : "false" }
    mutating func put(_ k: String, _ v: String?) { key(k); s += v.map(JSON.quote) ?? "null" }
    mutating func raw(_ k: String, _ v: String) { key(k); s += v }
    mutating func list<T>(_ k: String, _ a: [T], _ f: (T) -> String) { raw(k, "[" + a.map(f).joined(separator: ",") + "]") }
    static func object(_ f: (inout JSON) -> Void) -> String { var j = JSON(); f(&j); return j.s + "}" }
}

enum Game {
    nonisolated(unsafe) static var clock = 0.0
    nonisolated(unsafe) static var marlow: WorldRenderer?, range: WorldRenderer?
    nonisolated(unsafe) static var session: GameSession?, stage: MenuStage?, config: MatchConfig?
    nonisolated(unsafe) static var size = V2(1, 1), reported = -1.0, view = [Float](repeating: 0, count: 16)
    nonisolated(unsafe) static var fine = false       // a mouse is doing the aiming, so nothing should help it along
    enum Kind: Int32 { case hud, results, profile, catalogue, paused, map }
    static func tell(_ k: Kind, _ s: String) { s.web { js_message(k.rawValue, $0, $1) } }

    static var settings: Settings { var s = Profile.shared.data.settings; if fine { s.look.assist = false }; return s }
    static func world(_ m: Mode) -> WorldRenderer {
        if m == .range { if range == nil { let w = WorldRenderer(Maps.range()); _ = w.map.nav; range = w }; return range! }
        if marlow == nil { let w = WorldRenderer(Maps.marlowPoint()); _ = w.map.nav; marlow = w }
        return marlow!
    }
    static func menu() {
        let s = MenuStage(); s.world = marlow; marlow?.attach(to: s.scene, quality: .high)
        let c = SCNCamera(); c.fieldOfView = 44; c.zNear = 0.1; s.cam.camera = c; s.scene.rootNode.addChildNode(s.cam)
        s.refresh(Profile.shared.data); stage = s
    }
    static func start(_ c: MatchConfig) {
        session?.end(); session = nil; stage = nil; config = c; reported = -1
        var p = Profile.shared.data; p.settings = settings
        let w = world(c.mode)
        let s = GameSession(config: c, world: w, profile: p) { false }
        s.onFinished = { if session === s { tell(.results, results(s.match)) } }
        session = s
        tell(.map, JSON.object { j in
            j.put("image", Int(w.miniMap.canvas)); j.put("extent", w.map.extent); j.put("mode", c.mode.rawValue)
            j.list("places", w.map.places) { p in JSON.object { $0.put("name", p.name); $0.put("x", p.pos.x); $0.put("y", p.pos.z) } }
        })
    }

    static func frame(_ dt: Double, _ now: Double) {
        clock += dt; SCNAction.advance(dt)
        let cam: SCNNode, scene: SCNScene
        if let s = session {
            s.viewSize = CGSize(width: CGFloat(size.x), height: CGFloat(size.y))
            s.frame(SCNSceneRenderer(), at: now); cam = s.cameraNode; scene = s.scene
            if s.hud.s.now != reported { reported = s.hud.s.now; tell(.hud, hud(s)) }
        } else if let s = stage { s.frame(SCNSceneRenderer(), at: now); cam = s.cam; scene = s.scene } else { return }
        WebGL.draw(scene)
        let p = cam.simdPosition, q = cam.simdOrientation.vector, c = cam.camera!
        let sea = session?.hasSea ?? true, mist = session?.mist ?? stage?.mist ?? .zero, glass = session?.mirror(from: p) ?? stage?.mirror(from: p) ?? .zero
        view = [p.x, p.y, p.z, q.x, q.y, q.z, q.w, Float(c.fieldOfView), Float(c.zNear), sea ? 1 : 0, mist.x, mist.y, mist.z, mist.w, glass.x, glass.y]
    }

    // MARK: What the page shows

    static func hud(_ g: GameSession) -> String {
        let s = g.hud.s, m = g.match
        func age(_ b: Double) -> Float { Float(s.now - b) }
        func pt(_ v: V2) -> String { "[\(JSON.n(v.x)),\(JSON.n(v.y))]" }
        return JSON.object { j in
            j.put("mode", m.mode.rawValue); j.put("life", "\(s.life)"); j.put("vest", s.vest); j.put("padding", s.padding); j.put("active", s.active)
            j.list("blasters", s.blasters) { b in JSON.object { $0.put("name", b.name); $0.put("tier", b.tier); $0.put("mag", b.mag); $0.put("reserve", b.reserve); $0.put("family", b.family); $0.put("mods", b.mods.nonzeroBitCount) } }
            j.put("snacks", s.snacks.reduce(0, +)); j.put("gadget", s.gadget.name); j.put("gadgetKind", s.gadget.rawValue); j.put("gadgets", s.gadgetCount); j.put("tickets", s.tickets)
            j.put("charge", s.charge); j.put("chargeKind", s.chargeKind); j.put("reload", s.reload); j.put("eating", s.eating); j.put("roll", s.rollReady); j.put("reviving", s.reviving)
            j.put("spread", Float(s.spread)); j.put("aiming", s.aiming); j.put("scoped", s.scoped); j.put("onEnemy", s.onEnemy)
            j.put("alive", s.alive); j.put("tags", s.tags); j.raw("scores", "[\(s.scores[0]),\(s.scores[1])]"); j.put("clock", s.clock)
            j.put("soakTimer", s.soakTimer); j.put("shrinking", s.shrinking); j.put("soaked", s.soaked); j.put("soakDistance", s.soakDistance)
            j.put("place", s.place); j.put("prompt", s.prompt); j.put("heal", s.heal); j.put("who", s.caption?.who); j.put("caption", s.caption?.text); j.put("notice", s.notice)
            j.list("pops", s.pops) { p in JSON.object { $0.put("text", p.text); $0.put("color", p.color); $0.put("big", p.big); $0.put("age", age(p.born)) } }
            j.list("feed", s.feed) { f in JSON.object { $0.put("id", f.id); $0.put("a", f.a); $0.put("b", f.b); $0.put("icon", f.icon); $0.put("mine", f.mine) } }
            j.list("markers", s.markers) { k in JSON.object { $0.put("id", k.id); $0.put("x", Float(k.point.x)); $0.put("y", Float(k.point.y)); $0.put("text", k.text); $0.put("symbol", k.symbol); $0.put("color", k.color) } }
            j.put("hit", age(s.hitFlash)); j.put("beacon", s.hitBeacon); j.put("tagged", age(s.tagFlash))
            j.list("hurt", s.hurtAngles) { "[\(JSON.n($0.angle)),\(JSON.n(age($0.born)))]" }; j.list("sounds", s.sounds) { "[\(JSON.n($0.angle)),\(JSON.n(age($0.born)))]" }
            j.raw("pos", pt(s.pos)); j.put("yaw", s.yaw); j.raw("soak", pt(s.soakCenter)); j.put("soakRadius", s.soakRadius); j.raw("next", pt(s.nextCenter)); j.put("nextRadius", s.nextRadius)
            j.list("mates", s.mates, pt); j.list("drops", s.drops, pt)
            j.put("spectating", s.spectating); j.put("downTime", s.downTime)
            j.put("lesson", s.lesson); j.put("lessonProgress", s.lessonProgress); if s.lesson >= 0 { j.put("lessons", Match.lessons.count); j.put("lessonTitle", Match.lessons[s.lesson].title); j.put("lessonText", Match.lessons[s.lesson].text) }
            j.put("drill", s.drill); j.put("score", s.score); j.put("combo", s.combo); j.put("chrono", s.chrono)
            if let d = s.drop { j.raw("drop", JSON.object { o in
                o.put("mine", d.mine); o.put("fuse", d.fuse); o.put("canThrow", d.canThrow); o.put("squad", d.squad); o.put("route", d.route); o.put("inBag", d.inBag)
                o.list("recent", d.recent) { b in JSON.object { $0.put("n", b.number); $0.put("name", b.name) } }
            }) }
            if let c = s.call { j.raw("call", JSON.object { o in
                o.list("seats", c.seats) { x in JSON.object { $0.put("name", x.name); $0.put("letters", x.letters); $0.put("up", x.up) } }
                o.put("word", c.word); o.put("phase", "\(c.phase)"); o.put("title", c.title); o.put("line", c.line); o.put("problem", c.problem); o.list("steps", c.steps, JSON.quote); o.put("done", c.done)
                o.put("time", c.time); if let b = c.bend { o.put("bend", b) }; o.put("blaster", c.blaster); o.put("mine", c.mine); o.put("passTo", c.passTo); o.put("passWhy", c.passWhy)
                o.put("verdict", c.verdict); o.put("made", c.made); o.put("planted", c.planted); o.put("watch", c.watch); o.put("twist", c.twist); o.put("rule", c.rule)
            }) }
        }
    }
    static func results(_ m: Match) -> String {
        let r = ResultInfo(m)
        func pairs<T>(_ a: [(String, T)]) -> String { "[" + a.map { "[\(JSON.quote($0.0)),\(JSON.quote("\($0.1)"))]" }.joined(separator: ",") + "]" }
        defer { profile() }
        return JSON.object { j in
            j.put("title", r.title); j.put("subtitle", r.subtitle); j.put("won", r.won); j.raw("stats", pairs(r.stats)); j.put("best", r.best); j.put("bots", r.bots)
            j.raw("lines", pairs(r.reward.lines)); j.put("total", r.reward.total); j.put("before", r.reward.before); j.put("after", r.reward.after); j.list("unlocks", r.reward.unlocks, JSON.quote)
        }
    }
    static func profile() {
        let d = Profile.shared.data, l = Profile.level(d.xp)
        guard let e = try? JSONEncoder().encode(d) else { return }
        tell(.profile, JSON.object { $0.raw("data", String(decoding: e, as: UTF8.self)); $0.put("level", l.level); $0.put("into", l.into); $0.put("need", l.need) })
    }
    /// Everything the menus offer, so the page never repeats a list the game already has.
    static func catalogue() {
        func words(_ a: [String]) -> String { "[" + a.map(JSON.quote).joined(separator: ",") + "]" }
        tell(.catalogue, JSON.object { j in
            j.raw("arenas", words(Match.arenas.map(\.name))); j.raw("places", words(CallPlace.allCases.map(\.name))); j.raw("lines", words(AimLine.allCases.map(\.name))); j.raw("difficulties", words(Difficulty.allCases.map(\.name)))
            j.raw("names", words(Profile.names)); j.raw("patterns", words(Paint.patterns)); j.raw("finishes", words(Paint.finishes)); j.raw("kits", words(Outfit.kitNames)); j.raw("hairs", words(Outfit.hairs)); j.raw("beards", words(Outfit.beards))
            j.raw("tops", words(Outfit.tops)); j.raw("bottoms", words(Outfit.bottoms)); j.raw("heads", words(Outfit.heads))
            for (k, v) in [("swatches", Paint.swatches), ("cloth", Outfit.cloth), ("skins", Outfit.skins), ("hairColors", Outfit.hairColors), ("patternLevels", Profile.patternLevels), ("finishLevels", Profile.finishLevels), ("kitLevels", Profile.outfitLevels), ("tiers", TierColor.hex), ("balls", BargeModel.ballColors)] { j.raw(k, "\(v)") }
            j.list("blasters", Arsenal.all.filter { $0.weight > 0 }) { b in JSON.object { $0.put("id", b.id); $0.put("name", b.name); $0.put("blurb", b.blurb); $0.put("kind", "\(b.mech.name) · \(b.family.name)") } }
            j.list("presets", Outfit.presets) { o in JSON.object { $0.put("shirt", o.shirt); $0.put("pants", o.pants); $0.put("helmet", o.helmet); $0.put("shoes", o.shoes); $0.put("top", o.top); $0.put("bottom", o.bottom); $0.put("head", o.head); $0.put("glasses", o.glasses) } }
        })
    }
}

// MARK: Called by the page

@_expose(wasm, "alloc") @_cdecl("game_alloc") func game_alloc(_ n: Int32) -> UnsafeMutableRawPointer { .allocate(byteCount: Int(n), alignment: 16) }
@_expose(wasm, "release") @_cdecl("game_release") func game_release(_ p: UnsafeMutableRawPointer) { p.deallocate() }
private func text(_ p: UnsafeMutableRawPointer, _ n: Int32) -> String { String(decoding: UnsafeRawBufferPointer(start: p, count: Int(n)), as: UTF8.self) }

/// Builds the town and the menu in front of it.
@_expose(wasm, "boot") @_cdecl("game_boot") func game_boot() {
    let s = Profile.shared.data.settings; AudioEngine.shared.volume = s.volume; AudioEngine.shared.music = s.music
    _ = Game.world(.brawl); Game.menu(); Game.catalogue(); Game.profile()
}
@_expose(wasm, "start") @_cdecl("game_start") func game_start(_ mode: Int32, _ arena: Int32, _ humans: Int32, _ bots: Int32, _ quick: Int32, _ line: Int32, _ place: Int32, _ twists: Int32, _ seed: Float64) {
    let p = Profile.shared.data
    var c = MatchConfig(mode: Mode.allCases[Int(mode)], seed: UInt64(seed), difficulty: p.settings.difficulty, playerName: p.name, loadout: p.loadout, arena: Int(arena))
    c.call = CallRules(humans: Int(humans), bots: Int(bots), word: quick != 0 ? "POP" : "FOAM", line: AimLine(rawValue: Int(line)) ?? .short, place: CallPlace(rawValue: Int(place)) ?? .beach, twists: twists != 0)
    Game.start(c)
}
@_expose(wasm, "again") @_cdecl("game_again") func game_again(_ seed: Float64) { guard var c = Game.config else { return }; c.seed = UInt64(seed); c.difficulty = Profile.shared.data.settings.difficulty; Game.start(c) }
@_expose(wasm, "quit") @_cdecl("game_quit") func game_quit() { Game.session?.end(); Game.session = nil; Game.menu(); Game.profile(); AudioEngine.shared.setMusic(true) }
/// The first frames are out: let the clock run.
@_expose(wasm, "ready") @_cdecl("game_ready") func game_ready() { Game.session?.held = false }
@_expose(wasm, "frame") @_cdecl("game_frame") func game_frame(_ dt: Float64, _ now: Float64, _ w: Float32, _ h: Float32) -> Int32 {
    Game.size = V2(w, h); Game.frame(dt, now)
    return Int32(WebGL.ints.count / 6)
}
/// 0 ints, 1 floats, 2 bones, 3 camera.
@_expose(wasm, "buffer") @_cdecl("game_buffer") func game_buffer(_ k: Int32) -> Int32 {
    func at<T>(_ a: ContiguousArray<T>) -> Int32 { a.withUnsafeBufferPointer { Int32(Int(bitPattern: $0.baseAddress)) } }
    switch k { case 0: return at(WebGL.ints); case 1: return at(WebGL.floats); case 2: return at(WebGL.bones); case 4: return Int32(WebGL.bones.count); default: return Game.view.withUnsafeBufferPointer { Int32(Int(bitPattern: $0.baseAddress)) } }
}
@_expose(wasm, "keys") @_cdecl("game_keys") func game_keys(_ k: Int32, _ mouse: Int32) { Input.keys = UInt32(bitPattern: k); Input.mouse = UInt32(bitPattern: mouse) }
@_expose(wasm, "look") @_cdecl("game_look") func game_look(_ x: Float32, _ y: Float32) { Game.session?.touch.addLook(V2(x, y)) }
@_expose(wasm, "stick") @_cdecl("game_stick") func game_stick(_ x: Float32, _ y: Float32, _ sprint: Int32) { Game.session?.touch.setMove(V2(x, y), sprint: sprint != 0) }
@_expose(wasm, "press") @_cdecl("game_press") func game_press(_ b: Int32, _ down: Int32) { guard let t = Game.session?.touch, let b = TouchButton(rawValue: Int(b)) else { return }; down != 0 ? t.press(b) : t.release(b) }
/// Buttons in the order of the bits below. A negative mask means no controller.
@_expose(wasm, "pad") @_cdecl("game_pad") func game_pad(_ m: Int32, _ lx: Float32, _ ly: Float32, _ rx: Float32, _ ry: Float32, _ lt: Float32, _ rt: Float32) {
    guard m >= 0 else { Input.pad = nil; return }
    var p = PadState(); func on(_ i: Int32) -> Bool { m & (1 << i) != 0 }
    p.left = V2(lx, ly); p.right = V2(rx, ry); p.lt = lt; p.rt = rt
    p.a = on(0); p.b = on(1); p.x = on(2); p.y = on(3); p.lb = on(4); p.rb = on(5); p.options = on(8); p.menu = on(9); p.l3 = on(10); p.r3 = on(11); p.up = on(12); p.down = on(13); p.leftPad = on(14); p.rightPad = on(15)
    Input.pad = p
}
/// 0 pause, 1 resume, 2 camera, 3 next gadget, 4 use, 5... slots, 10 mouse aiming, 11 not. Returns whether the match is paused.
@_expose(wasm, "command") @_cdecl("game_command") func game_command(_ k: Int32) -> Int32 {
    if k == 10 || k == 11 { let f = k == 10; if f != Game.fine { Game.fine = f; Game.session?.settings = Game.settings } }
    guard let s = Game.session else { return 0 }
    switch k { case 0: s.setPaused(true); case 1: s.setPaused(false); case 2: s.toggleCamera(); case 3: s.nextGadget = true; case 4: s.pressUse = true; case 5...9: s.slotRequest = Int(k) - 5; default: break }
    return s.hud.paused ? 1 : 0
}
/// 0 menu, 1 Locker, 2 Locker with a close look at your face.
@_expose(wasm, "stage") @_cdecl("game_stage") func game_stage(_ k: Int32) { Game.stage?.locker = k > 0; Game.stage?.portrait = k == 2 }
@_expose(wasm, "surprise") @_cdecl("game_surprise") func game_surprise(_ seed: Float64) { var n = Outfit(seed: UInt64(seed)); n.wear(Profile.shared.data.outfit); Profile.shared.data.outfit = n; Game.stage?.refresh(Profile.shared.data); Game.profile() }
/// The page changed something in the Locker or in Settings.
@_expose(wasm, "profile") @_cdecl("game_profile") func game_profile(_ p: UnsafeMutableRawPointer, _ n: Int32) {
    guard let d = try? JSONDecoder().decode(ProfileData.self, from: Data(text(p, n).utf8)) else { return }
    Profile.shared.data = d; AudioEngine.shared.volume = d.settings.volume; AudioEngine.shared.music = d.settings.music
    Game.stage?.refresh(d); Game.session?.settings = Game.settings

}
