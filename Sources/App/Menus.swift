import SwiftUI

struct HomeView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var profile = Profile.shared
    @ObservedObject var pad = PadReader.shared
    @State private var arena = 0
    @Environment(\.verticalSizeClass) private var vertical
    private var compact: Bool { vertical == .compact }
    var body: some View {
        let d = profile.data, lv = Profile.level(d.xp)
        NavScreen(initial: "call") {
            GeometryReader { g in
                let tall = g.size.height > 500
                VStack(alignment: .leading, spacing: tall ? 18 : 9) {
                    HStack(alignment: .top) {
                        Logo(size: tall ? 58 : 38)
                        Spacer()
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(d.name).font(.toy(14)); ProgressView(value: Double(lv.into), total: Double(lv.need)).tint(Ink.teal).frame(width: 110)
                                Text("Level \(lv.level)  ·  \(d.wins) wins").font(.label(11)).opacity(0.75)
                            }.foregroundStyle(Ink.navy)
                        }.padding(.horizontal, 14).padding(.vertical, 8).dieCut(Ink.cream, radius: 14)
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: tall ? 14 : 8) {
                        card("call", "Call Your Shot", "Trick shots off the pier. Make it, then dare them to match it", "scope", Color(hex: 0xD6336C)) { app.screen = .callSetup }
                        HStack(spacing: 10) {
                            card("solo", "Mini Royale", "Solo · 24 Contenders", "crown.fill", Ink.orange) { app.play(.royaleSolo) }
                            card("squads", "Squads", "Six teams of four", "person.3.fill", Color(hex: 0x7B4FA6)) { app.play(.royaleSquads) }
                        }
                        HStack(spacing: 10) {
                            card("brawl", "Brawl", "6v6 · " + Match.arenas[arena].name, "figure.run", Ink.teal) { app.play(.brawl, arena: arena) }
                                .overlay(alignment: .topTrailing) {
                                    Button { arena = (arena + 1) % 4 } label: { Image(systemName: "map.fill").font(.system(size: 13, weight: .black)).foregroundStyle(Ink.navy).frame(width: 44, height: 40) }.nav("arena", radius: 12) { arena = (arena + 1) % 4 }.accessibilityLabel("Change arena")
                                }
                            card("range", "Firing Range", d.bestDrill > 0 ? "Best drill \(d.bestDrill)" : "Start here", "target", Color(hex: 0x2D6CDF)) { app.play(.range) }
                        }
                    }.frame(maxWidth: min(g.size.width * 0.62, 560))
                    HStack(spacing: 10) {
                        ToyButton(id: "versus", title: "Play together", symbol: "person.2.wave.2.fill", color: Color(hex: 0x3A9B3F), size: 15) { app.screen = .versus }
                        ToyButton(id: "locker", title: "Locker", symbol: "paintpalette.fill", color: Ink.sun, ink: Ink.navy, size: 15) { app.screen = .locker }
                        ToyButton(id: "settings", title: "Settings", symbol: "gearshape.fill", color: Ink.cream, ink: Ink.navy, size: 15) { app.screen = .settings }
                        ToyButton(id: "howto", title: "Controls", symbol: "gamecontroller.fill", color: Ink.cream, ink: Ink.navy, size: 15) { app.screen = .howTo }
                        Spacer()
                        Text(pad.name.map { "\($0) ready" } ?? "Touch, or pair a controller").font(.label(12)).foregroundStyle(.white).outlined()
                    }
                }.padding(.horizontal, tall ? 36 : 16).padding(.vertical, tall ? 28 : 12)
            }
        }
    }
    private func card(_ id: String, _ t: String, _ s: String, _ sym: String, _ c: Color, _ go: @escaping () -> Void) -> some View {
        let act = { AudioEngine.shared.play(.snap, 0.6); go() }
        return Button(action: act) {
            HStack(spacing: 11) {
                Image(systemName: sym).font(.system(size: 22, weight: .black)).foregroundStyle(c).frame(width: compact ? 36 : 42, height: compact ? 36 : 42).background(Circle().fill(.white))
                VStack(alignment: .leading, spacing: 1) { Text(t).font(.toy(19)).lineLimit(1).minimumScaleFactor(0.7); Text(s).font(.label(12)).opacity(0.92).lineLimit(1).minimumScaleFactor(0.7) }
                Spacer(minLength: id == "brawl" ? 26 : 0)
            }.foregroundStyle(.white).padding(compact ? 8 : 12).frame(maxWidth: .infinity, minHeight: compact ? 54 : 66).dieCut(c, radius: 18, edge: 4)
        }.buttonStyle(Press()).nav(id, radius: 18, act)
    }
}

struct Logo: View {
    var size: CGFloat
    var body: some View {
        HStack(spacing: size * 0.18) {
            Text("DARTS").foregroundStyle(Ink.orange)
            Text("ROYALE").foregroundStyle(Ink.navy)
        }.font(.system(size: size, weight: .black, design: .rounded)).kerning(-1).padding(.horizontal, size * 0.36).padding(.vertical, size * 0.1)
            .dieCut(Ink.cream, radius: size * 0.34, edge: size * 0.09).rotationEffect(.degrees(-2)).accessibilityLabel("Darts Royale").accessibilityAddTraits(.isHeader)
    }
}

/// Paint bench and wardrobe. Everything is earned by playing and nothing changes how a blaster shoots.
struct LockerView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var profile = Profile.shared
    @State private var tab = 0
    var body: some View {
        NavScreen(initial: "tab0", back: { app.screen = .home }, tabs: { show((tab + $0 + 4) % 4) }) {
            HStack {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        ToyButton(id: "back", title: "Back", symbol: "chevron.left", color: Ink.cream, ink: Ink.navy, size: 14) { app.screen = .home }
                        ForEach(0..<4) { i in ToyButton(id: "tab\(i)", title: ["You", "Outfit", "Blaster", "Paint"][i], color: tab == i ? Ink.orange : Ink.cream, ink: tab == i ? .white : Ink.navy, size: 14) { show(i) } }
                    }
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 12) { if tab == 0 { you } else if tab == 1 { outfit } else if tab == 2 { blaster } else { paint } }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    }.dieCut(Ink.cream, radius: 20, edge: 4)
                }.frame(maxWidth: 440)
                Spacer(minLength: 0)
            }.padding(.horizontal, 16).padding(.vertical, 12)
        }.onAppear { show(DebugLaunch.value("tab").flatMap(Int.init) ?? 0) }
    }
    private func show(_ i: Int) { tab = i; app.portrait = i == 0 }
    private func title(_ s: String) -> some View { Text(s).font(.toy(14)).foregroundStyle(Ink.navy) }
    private func swatches(_ key: String, _ sel: Int, _ from: [Int] = Paint.swatches, _ set: @escaping (Int) -> Void) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 8) {
            ForEach(from, id: \.self) { c in
                Button { set(c) } label: { Circle().fill(Color(hex: c)).overlay(Circle().strokeBorder(sel == c ? Ink.navy : .white, lineWidth: sel == c ? 4 : 2)).frame(width: 38, height: 38).frame(minWidth: 44, minHeight: 44) }
                    .buttonStyle(.plain).nav("\(key)\(c)", radius: 20) { set(c) }.accessibilityLabel("Colour \(String(c, radix: 16))").accessibilityAddTraits(sel == c ? .isSelected : [])
            }
        }
    }
    private func chips(_ key: String, _ names: [String], need: [Int]? = nil, _ sel: Int, _ set: @escaping (Int) -> Void) -> some View {
        let levels = need ?? names.map { _ in 1 }
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
            ForEach(names.indices, id: \.self) { i in
                let open = profile.level >= levels[i], go = { if open { set(i); AudioEngine.shared.play(.ui, 0.5) } else { AudioEngine.shared.play(.dry, 0.5) } }
                Button(action: go) {
                    HStack(spacing: 4) { if !open { Image(systemName: "lock.fill").font(.system(size: 10, weight: .black)) }; Text(open ? names[i] : "Level \(levels[i])").font(.label(13)).lineLimit(1).minimumScaleFactor(0.7) }
                        .foregroundStyle(sel == i ? .white : Ink.navy.opacity(open ? 1 : 0.5)).frame(maxWidth: .infinity, minHeight: 44).background(RoundedRectangle(cornerRadius: 11).fill(sel == i ? Ink.teal : Ink.navy.opacity(0.09)))
                }.buttonStyle(.plain).nav("\(key)\(i)", radius: 11, go)
            }
        }
    }
    @ViewBuilder private var paint: some View {
        let p = profile.data.paint
        title("Wrap"); chips("pat", Paint.patterns, need: Profile.patternLevels, p.pattern) { profile.data.paint.pattern = $0 }
        title("Finish"); chips("fin", Paint.finishes, need: Profile.finishLevels, p.finish) { profile.data.paint.finish = $0 }
        title("Body"); swatches("body", p.body) { profile.data.paint.body = $0 }
        title("Accent"); swatches("acc", p.accent) { profile.data.paint.accent = $0 }
        title("Grip"); swatches("trim", p.trim) { profile.data.paint.trim = $0 }
    }
    @ViewBuilder private var blaster: some View {
        title("Shown here, and your primary in Backyard Brawl")
        ForEach(Arsenal.all.filter { $0.weight > 0 }, id: \.id) { s in
            let sel = profile.data.loadout == s.id, go = { profile.data.loadout = s.id; AudioEngine.shared.play(.swap, 0.5) }
            Button(action: go) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) { Text(s.name).font(.toy(15)); Text(s.blurb).font(.label(11)).opacity(0.8).multilineTextAlignment(.leading) }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) { Text("\(s.mech.name) · \(s.family.name)").font(.label(11)); Text("\(profile.data.mastery[s.id] ?? 0) tags").font(.label(11)).opacity(0.7) }
                }.foregroundStyle(sel ? .white : Ink.navy).padding(10).background(RoundedRectangle(cornerRadius: 12).fill(sel ? Ink.teal : Ink.navy.opacity(0.08)))
            }.buttonStyle(.plain).nav("b\(s.id)", radius: 12, go)
        }
    }
    @ViewBuilder private var outfit: some View {
        let o = profile.data.outfit
        title("Outfit"); chips("kit", Outfit.kitNames, need: Profile.outfitLevels, Outfit.presets.firstIndex { o.wears($0) } ?? -1) { profile.data.outfit.wear(Outfit.presets[$0]) }
        title("Top"); chips("top", Outfit.tops, o.top) { profile.data.outfit.top = $0 }
        swatches("shirt", o.shirt, Outfit.cloth) { profile.data.outfit.shirt = $0 }
        title("Bottoms"); chips("bot", Outfit.bottoms, o.bottom) { profile.data.outfit.bottom = $0 }
        swatches("pants", o.pants, Outfit.cloth) { profile.data.outfit.pants = $0 }
        title("Headgear"); chips("head", Outfit.heads, o.head) { profile.data.outfit.head = $0 }
        if o.head < 3 { swatches("hel", o.helmet) { profile.data.outfit.helmet = $0 } }
        title("Shooting glasses"); chips("specs", ["On", "Off"], o.glasses ? 0 : 1) { profile.data.outfit.glasses = $0 == 0 }
        title("Shoes"); swatches("shoes", o.shoes, Outfit.cloth) { profile.data.outfit.shoes = $0 }
    }
    @ViewBuilder private var you: some View {
        let o = profile.data.outfit
        ToyButton(id: "shuffle", title: "Surprise me", symbol: "dice.fill", color: Ink.sun, ink: Ink.navy, size: 14) { var n = Outfit(seed: .random(in: 1...UInt64.max)); n.wear(profile.data.outfit); profile.data.outfit = n }
        title("Face and build"); chips("who", (1...6).map { "\($0)" }, o.person ?? 0) { profile.data.outfit.person = $0 }
        title("Skin tone"); swatches("skin", o.skin, Outfit.skins) { profile.data.outfit.skin = $0 }
        title("Hair"); chips("hair", Outfit.hairs, o.hair) { profile.data.outfit.hair = $0 }
        title("Hair colour"); swatches("hairc", o.hairColor, Outfit.hairColors) { profile.data.outfit.hairColor = $0 }
        title("Facial hair"); chips("beard", Outfit.beards, o.beard) { profile.data.outfit.beard = $0 }
        title("Name")
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), spacing: 8) {
            ForEach(Profile.names, id: \.self) { n in
                let sel = profile.data.name == n
                Button { profile.data.name = n } label: { Text(n).font(.label(13)).foregroundStyle(sel ? .white : Ink.navy).frame(maxWidth: .infinity, minHeight: 44).background(RoundedRectangle(cornerRadius: 11).fill(sel ? Ink.teal : Ink.navy.opacity(0.09))) }.buttonStyle(.plain).nav("n\(n)", radius: 11) { profile.data.name = n }
            }
        }
    }
}

struct SettingsView: View {
    @ObservedObject var profile = Profile.shared
    let close: () -> Void
    var body: some View {
        NavScreen(initial: "done", back: close) {
            ScrollViewReader { sv in
                VStack(spacing: 10) {
                    HStack { Text("Settings").font(.toy(26)).foregroundStyle(.white).outlined(); Spacer(); ToyButton(id: "done", title: "Done", symbol: "checkmark", size: 15, action: close) }
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 4) {
                            head("Match")
                            pick("diff", "Opponents", Difficulty.allCases.map(\.name), \.difficulty.index)
                            toggle("fp", "First person", "Third person is easier on a small screen", \.firstPerson)
                            head("Aiming")
                            slide("touch", "Touch look speed", \.look.touch, 0.3...2.5); slide("stick", "Stick look speed", \.look.stick, 0.3...2.5); slide("ads", "Speed while aiming", \.look.aimScale, 0.25...1)
                            toggle("assist", "Tracking assist", "Slows the reticle on a target. It never leads the shot for you", \.look.assist)
                            toggle("invert", "Invert vertical look", nil, \.look.invertY)
                            toggle("gyro", "Gyro aiming", "Tilt the phone to fine-tune", \.gyro); slide("gyros", "Gyro speed", \.look.gyro, 0.3...2.5)
                            head("Touch")
                            toggle("auto", "Auto-fire on target", "Touch only", \.autoFire); toggle("left", "Left-handed layout", nil, \.leftHanded); slide("scale", "Button size", \.buttonScale, 0.8...1.35)
                            head("Comfort and accessibility")
                            toggle("cues", "Show sound directions", "Marks nearby blasters around the reticle", \.soundCues); toggle("subs", "Commentary captions", nil, \.subtitles); toggle("voice", "Read commentary aloud", nil, \.voice)
                            toggle("motion", "Reduce motion", "No head bob, kick or shake", \.reduceMotion); toggle("haptics", "Vibration", nil, \.haptics)
                            head("Sound and picture")
                            slide("vol", "Volume", \.volume, 0...1); slide("mus", "Music", \.music, 0...1); pick("q", "Graphics", Quality.allCases.map(\.name), \.quality.index); toggle("blur", "Motion blur", "Eases off while you aim. Not used on Battery graphics", \.blur); toggle("fps", "60 frames per second", "Turn off to save battery", \.fps60)
                        }.padding(16)
                    }.dieCut(Ink.cream, radius: 20, edge: 4)
                }.padding(.horizontal, 16).padding(.vertical, 12).frame(maxWidth: 760).frame(maxWidth: .infinity)
                    .modifier(FollowFocus(sv: sv))
            }
        }
        .onChange(of: profile.data.settings.volume) { _, v in AudioEngine.shared.volume = v }
        .onChange(of: profile.data.settings.music) { _, v in AudioEngine.shared.music = v }
    }
    private func bind<T>(_ k: WritableKeyPath<Settings, T>) -> Binding<T> { Binding { profile.data.settings[keyPath: k] } set: { profile.data.settings[keyPath: k] = $0 } }
    private func head(_ s: String) -> some View { Text(s).font(.toy(16)).foregroundStyle(Ink.orange).padding(.top, 10) }
    private func row<C: View>(_ t: String, _ sub: String?, @ViewBuilder _ c: () -> C) -> some View {
        HStack { VStack(alignment: .leading, spacing: 1) { Text(t).font(.label(15)); if let sub { Text(sub).font(.label(11)).opacity(0.65) } }; Spacer(); c() }.foregroundStyle(Ink.navy).frame(minHeight: 44).padding(.horizontal, 6)
    }
    private func toggle(_ id: String, _ t: String, _ sub: String?, _ k: WritableKeyPath<Settings, Bool>) -> some View {
        row(t, sub) { Toggle(t, isOn: bind(k)).labelsHidden().tint(Ink.teal) }.nav(id, radius: 8) { profile.data.settings[keyPath: k].toggle() }
    }
    private func slide(_ id: String, _ t: String, _ k: WritableKeyPath<Settings, Float>, _ r: ClosedRange<Float>) -> some View {
        row(t, nil) { HStack { Slider(value: bind(k), in: r).tint(Ink.teal).frame(width: 190).accessibilityLabel(t); Text("\(Int(((profile.data.settings[keyPath: k]) * 100).rounded()))%").font(.label(13)).monospacedDigit().frame(width: 46, alignment: .trailing) } }
            .nav(id, radius: 8, adjust: { d in let v = profile.data.settings[keyPath: k]; profile.data.settings[keyPath: k] = clampf(v + Float(d) * (r.upperBound - r.lowerBound) / 20, r.lowerBound, r.upperBound) }) {}
    }
    private func pick(_ id: String, _ t: String, _ names: [String], _ k: WritableKeyPath<Settings, Int>) -> some View {
        row(t, nil) { Picker(t, selection: bind(k)) { ForEach(names.indices, id: \.self) { Text(names[$0]).tag($0) } }.pickerStyle(.segmented).frame(width: 260) }
            .nav(id, radius: 8, adjust: { d in profile.data.settings[keyPath: k] = max(0, min(names.count - 1, profile.data.settings[keyPath: k] + d)) }) { profile.data.settings[keyPath: k] = (profile.data.settings[keyPath: k] + 1) % names.count }
    }
}
struct FollowFocus: ViewModifier { @EnvironmentObject var nav: NavModel; let sv: ScrollViewProxy
    func body(content: Content) -> some View { content.onChange(of: nav.focus) { _, f in if let f, PadReader.shared.controller != nil { withAnimation(.easeOut(duration: 0.15)) { sv.scrollTo(f, anchor: .center) } } } } }
extension Difficulty { var index: Int { get { rawValue } set { self = Difficulty(rawValue: newValue) ?? .rookie } } }
extension Quality { var index: Int { get { rawValue } set { self = Quality(rawValue: newValue) ?? .high } } }

struct HowToView: View {
    @ObservedObject var pad = PadReader.shared
    let close: () -> Void
    var body: some View {
        NavScreen(initial: "done", back: close) {
            VStack(spacing: 10) {
                HStack { Text("Controls").font(.toy(26)).foregroundStyle(.white).outlined(); Spacer(); ToyButton(id: "done", title: "Done", symbol: "checkmark", size: 15, action: close) }
                ScrollView(showsIndicators: false) {
                    HStack(alignment: .top, spacing: 24) {
                        VStack(alignment: .leading, spacing: 9) {
                            Text("Touch").font(.toy(17)).foregroundStyle(Ink.orange)
                            line("hand.draw.fill", "Drag the left side to move. Push past the ring to sprint")
                            line("hand.point.up.left.fill", "Drag the right side to look. You can drag from Fire too")
                            line("scope", "Tap Aim to zoom, tap again to stop")
                            line("arrow.down.to.line", "Crouch while sprinting to slide")
                            line("bolt.fill", "Tap Fire again mid-prime for a snap prime")
                            line("tornado", "Strafe while firing discs to bend them")
                        }
                        VStack(alignment: .leading, spacing: 9) {
                            Text(pad.name ?? "Bluetooth controller").font(.toy(17)).foregroundStyle(Ink.orange)
                            if pad.controller == nil { Text("Pair any Xbox, PlayStation, Switch Pro or MFi controller in iOS Settings → Bluetooth. It works the moment it connects.").font(.label(12)).opacity(0.75) }
                            key(pad.glyph(\.rightTrigger), "Fire", pad.glyph(\.leftTrigger), "Aim"); key(pad.glyph(\.buttonA), "Jump, mantle", pad.glyph(\.buttonB), "Crouch, slide")
                            key(pad.glyph(\.buttonX), "Reload, use", pad.glyph(\.buttonY), "Swap blaster"); key(pad.glyph(\.leftShoulder), "Dodge roll", pad.glyph(\.rightShoulder), "Gadget")
                            key("l.joystick.press.down.fill", "Sprint", "r.joystick.press.down.fill", "Pool noodle"); key("dpad.up.filled", "Eat a snack", "dpad.right.filled", "Next gadget"); key("dpad.down.filled", "Switch camera", pad.glyph(\.buttonMenu), "Pause")
                        }
                    }.foregroundStyle(Ink.navy).padding(18).frame(maxWidth: .infinity, alignment: .leading)
                }.dieCut(Ink.cream, radius: 20, edge: 4)
            }.padding(.horizontal, 16).padding(.vertical, 12).frame(maxWidth: 820).frame(maxWidth: .infinity)
        }
    }
    private func line(_ s: String, _ t: String) -> some View { HStack(alignment: .firstTextBaseline, spacing: 10) { Image(systemName: s).font(.system(size: 14, weight: .black)).foregroundStyle(Ink.teal).frame(width: 22); Text(t).font(.label(13)) } }
    private func key(_ a: String, _ b: String, _ c: String, _ d: String) -> some View {
        HStack { ForEach([(a, b), (c, d)], id: \.1) { k in HStack(spacing: 7) { Image(systemName: UIImage(systemName: k.0) == nil ? "circle" : k.0).font(.system(size: 19, weight: .bold)).foregroundStyle(Ink.teal).frame(width: 28); Text(k.1).font(.label(13)) }.frame(maxWidth: .infinity, alignment: .leading) } }
    }
}

struct ResultInfo { var title: String, subtitle: String, won: Bool, stats: [(String, String)], reward: Profile.Reward
    var best: String?, bots = true
    init(_ m: Match) {
        let s = (m.mode.isRoyale ? m.player : m.owner).stats, p = m.player.placement
        if let g = m.call {
            won = m.winner == m.seat; title = m.winner.map { g.seats[$0].name + " wins!" } ?? "Shared trophy"; subtitle = g.seats.map { $0.name + "  " + ($0.letters == 0 ? "clean" : String(g.rules.word.prefix($0.letters))) }.joined(separator: "   ·   ")
            let good = g.history.filter(\.made), hard = good.max { $0.route.steps.count < $1.route.steps.count }
            stats = g.seats.map { ($0.name, "\($0.made)/\($0.tries)") } + [("Shots called", "\(g.history.filter { !$0.matching }.count)")]
            best = hard.map { "Shot of the day: " + $0.text }; bots = g.seats.contains(where: \.bot)
            reward = Profile.shared.award(m); return
        }
        if m.mode == .brawl { let t = m.owner.team; won = m.winner == t; title = m.winner == nil ? "Dead heat" : won ? "Brawl won!" : m.config.online ? "\(m.contenders[1 - t].name) wins!" : "Good game"; subtitle = "\(m.scores[t]) – \(m.scores[1 - t])"; bots = !m.config.online }
        else { won = p == 1; title = won ? "Last one dry!" : "Tagged out"; subtitle = "Placed #\(p) of \(m.mode == .royaleSquads ? "6 squads" : "\(m.contenders.count)")" }
        stats = [("Tags", "\(s.tags)"), ("Assists", "\(s.assists)"), ("Points dealt", "\(Int(s.damage))"), ("Accuracy", s.shots > 0 ? "\(min(100, s.hits * 100 / s.shots))%" : "–"), ("Beacon hits", "\(s.beaconHits)"), ("Longest tag", s.longest > 0 ? "\(Int(s.longest)) m" : "–"), ("Bank shots", "\(s.bankTags)"), ("Foam scavenged", "\(s.scavenged)")]
        reward = Profile.shared.award(m)
    }
}
struct ResultsView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var link: Link
    let r: ResultInfo
    private var friend: String? { app.session?.online == true ? link.friend?.name ?? "your friend" : nil }
    var body: some View {
        NavScreen(initial: "again", back: { app.quit() }) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(r.title).font(.toy(34)).foregroundStyle(r.won ? Ink.orange : Ink.navy).lineLimit(1).minimumScaleFactor(0.6); Text(r.subtitle).font(.toy(17)).foregroundStyle(Ink.navy.opacity(0.75))
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 4), alignment: .leading, spacing: 10) {
                        ForEach(r.stats, id: \.0) { s in VStack(alignment: .leading, spacing: 0) { Text(s.1).font(.toy(19)).monospacedDigit(); Text(s.0).font(.label(10)).opacity(0.7).lineLimit(1).minimumScaleFactor(0.7) }.foregroundStyle(Ink.navy) }
                    }
                    if let b = r.best { Text(b).font(.label(13)).foregroundStyle(Ink.teal) }
                    if r.bots { Text(r.best == nil ? "All opponents were bots." : "Bots played in this game.").font(.label(10)).foregroundStyle(Ink.navy.opacity(0.55)) }
                }.padding(18).frame(maxWidth: 440).dieCut(Ink.cream, radius: 22, edge: 4)
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(r.reward.lines, id: \.0) { l in HStack { Text(l.0); Spacer(); Text("+\(l.1)").monospacedDigit() }.font(.label(13)) }
                    Divider().overlay(.white)
                    HStack { Text("XP"); Spacer(); Text("+\(r.reward.total)").monospacedDigit() }.font(.toy(18))
                    if r.reward.after > r.reward.before { Text("Level \(r.reward.after)!").font(.toy(17)).foregroundStyle(Ink.sun) }
                    ForEach(r.reward.unlocks, id: \.self) { Text("Unlocked: \($0)").font(.label(12)).foregroundStyle(Ink.sun) }
                    if let f = friend { Text(link.askedAgain ? "Waiting for \(f)…" : link.friendWantsAgain ? "\(f) wants a rematch!" : "Rematch when you both say so").font(.label(12)).foregroundStyle(Ink.sun) }
                    ToyButton(id: "again", title: friend == nil ? "One more match" : link.askedAgain ? "Asked" : "Rematch", symbol: link.askedAgain ? "hourglass" : "arrow.clockwise", size: 15, wide: true) { app.again() }.padding(.top, 4)
                    ToyButton(id: "home", title: friend == nil ? "Home" : "Change game", symbol: friend == nil ? "house.fill" : "list.bullet", color: Ink.cream, ink: Ink.navy, size: 15, wide: true) { app.quit() }
                }.foregroundStyle(.white).padding(16).frame(width: 250).dieCut(Ink.navy, radius: 22, edge: 4)
            }.padding(14).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.black.opacity(0.35).ignoresSafeArea())
        }
    }
}
