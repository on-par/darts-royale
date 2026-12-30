import SwiftUI
import simd

struct HUDView: View {
    let session: GameSession
    @ObservedObject var model: HUDModel
    let pad: Bool
    private var s: HUDState { model.s }
    private var mode: Mode { session.match.mode }
    private var settings: Settings { session.settings }
    private let ammoIcons = ["pencil.tip", "flame.fill", "circle.fill", "record.circle.fill", "paperplane.fill"]
    var body: some View { ZStack { pinned; edges } }

    /// Full-bleed layer for anything tied to the world or the exact centre of the screen.
    private var pinned: some View {
        GeometryReader { full in
            let w = full.size.width, h = full.size.height, m = CGPoint(x: w / 2, y: h / 2)
            ZStack {
                if s.soaked { RadialGradient(colors: [.clear, Color(hex: 0x4CC9F0).opacity(0.55)], center: .center, startRadius: h * 0.35, endRadius: w * 0.6) }
                if s.vest < 35 && s.life == .active { RadialGradient(colors: [.clear, Ink.orange.opacity(0.45)], center: .center, startRadius: h * 0.4, endRadius: w * 0.62) }
                ForEach(s.markers) { k in marker(k).position(k.point) }
                if s.life == .active && session.stunt == nil { reticle.position(m); indicators.position(m); pops.position(x: m.x + 62, y: m.y - 14) }
            }.frame(width: w, height: h)
        }.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
    private var edges: some View {
        GeometryReader { g in
            let tall = g.size.height > 500, c = CGPoint(x: g.size.width / 2, y: g.size.height / 2)
            ZStack {
                VStack(spacing: 0) {
                    HStack(alignment: .top) { if mode != .callShot { mapPanel(tall) }; Spacer(); feed }
                    Spacer()
                }
                VStack(spacing: 6) { if mode == .callShot { Color.clear.frame(height: 36) } else { topBar }; if let t = s.caption, settings.subtitles { caption(t) }; if mode == .range { rangePanel }; Spacer() }.padding(.leading, mode == .callShot ? (tall ? 310 : 250) : 130).padding(.trailing, mode == .callShot ? 8 : 130)
                VStack(spacing: 7) { Spacer(); center; if let d = s.drop { DropPanel(d: d, now: s.now, pad: pad, tall: tall).allowsHitTesting(false) }; if mode != .callShot { bottom(tall) } }
                if let c = s.call { CallHUD(session: session, c: c, pad: pad, tall: tall) }
                if model.showMap && mode != .callShot { bigMap(min(g.size.width, g.size.height) * 0.86).position(c) }
            }.padding(.horizontal, 8).padding(.vertical, 6)
        }
    }

    // MARK: Centre

    private var reticle: some View {
        let hot = s.onEnemy ? Color(hex: 0xFF6B2C) : .white, k = s.aiming ? s.spread * 0.6 : s.spread
        return ZStack {
            ForEach(0..<4) { i in Capsule().fill(hot).frame(width: 2.5, height: 9).offset(y: -k - 5).rotationEffect(.degrees(Double(i) * 90)) }
            Circle().fill(hot).frame(width: 4, height: 4)
            if s.scoped { ForEach(1..<5) { i in Rectangle().fill(.white.opacity(0.85)).frame(width: 22 - CGFloat(i) * 3, height: 1.5).offset(y: CGFloat(i) * 15) }; Rectangle().fill(.white.opacity(0.5)).frame(width: 1, height: 64).offset(y: 34) }
            if s.chargeKind > 0 && (s.charge > 0.02) && !(s.chargeKind == 3 && s.charge >= 1) {
                // Prime window, flywheel speed or tank pressure, right where you are looking
                Circle().trim(from: 0, to: 0.25).stroke(.black.opacity(0.35), style: .init(lineWidth: 5, lineCap: .round)).frame(width: 58, height: 58).rotationEffect(.degrees(45))
                if s.chargeKind == 3 { Circle().trim(from: 0.125, to: 0.205).stroke(Ink.sun.opacity(0.9), lineWidth: 5).frame(width: 58, height: 58).rotationEffect(.degrees(45)) }
                Circle().trim(from: 0, to: 0.25 * CGFloat(s.charge)).stroke(s.chargeKind == 1 && s.charge > 0.82 || s.chargeKind == 2 && s.charge > 0.97 ? Color(hex: 0x7CF24A) : .white, style: .init(lineWidth: 3, lineCap: .round)).frame(width: 58, height: 58).rotationEffect(.degrees(45))
            }
            if s.reload > 0 { ring(s.reload, .white) }
            if s.eating > 0 { ring(s.eating, Color(hex: 0x7CF24A)) }
            if s.reviving > 0 { ring(s.reviving, Ink.sun) }
            if s.now - s.hitFlash < 0.18 { ForEach(0..<4) { i in Capsule().fill(s.hitBeacon ? Ink.sun : .white).frame(width: 3, height: 11).offset(y: -15).rotationEffect(.degrees(45 + Double(i) * 90)) } }
            if s.now - s.tagFlash < 0.45 { Circle().stroke(Ink.orange, lineWidth: 4).frame(width: 40 + CGFloat(s.now - s.tagFlash) * 130).opacity(1 - (s.now - s.tagFlash) / 0.45) }
        }.shadow(color: .black.opacity(0.7), radius: 1.2)
    }
    private func ring(_ v: Float, _ c: Color) -> some View { Circle().trim(from: 0, to: CGFloat(v)).stroke(c, style: .init(lineWidth: 4, lineCap: .round)).frame(width: 40, height: 40).rotationEffect(.degrees(-90)) }
    private var indicators: some View {
        ZStack {
            ForEach(s.hurtAngles, id: \.id) { a in Circle().trim(from: 0.455, to: 0.545).stroke(Ink.orange, style: .init(lineWidth: 9, lineCap: .round)).frame(width: 190, height: 190).rotationEffect(.degrees(90 - Double(a.angle) * 180 / .pi)).opacity(1 - (s.now - a.born) / 1.1) }
            ForEach(s.sounds, id: \.id) { a in Image(systemName: "wave.3.up").font(.system(size: 13, weight: .black)).foregroundStyle(.white.opacity(0.8)).offset(y: -112).rotationEffect(.degrees(-Double(a.angle) * 180 / .pi)).opacity(1 - (s.now - a.born) / 0.9) }
        }
    }
    private var pops: some View {
        VStack(alignment: .leading, spacing: -2) { ForEach(s.pops.reversed()) { p in Text(p.text).font(.toy(p.big ? 22 : 16)).foregroundStyle(Color(hex: p.color)).opacity(1 - max(0, (s.now - p.born) - 0.45) / 0.45).fixedSize() } }.outlined().frame(width: 10, alignment: .leading)
    }
    private func marker(_ k: HUDMarker) -> some View {
        VStack(spacing: 1) { if !k.text.isEmpty { Text(k.text).font(.label(11)).foregroundStyle(.white) }; if !k.symbol.isEmpty { Image(systemName: k.symbol).font(.system(size: 13, weight: .black)).foregroundStyle(Color(hex: k.color)) } }.fixedSize().outlined()
    }

    // MARK: Edges

    private var topBar: some View {
        HStack(spacing: 8) {
            if mode.isRoyale {
                chip(mode == .royaleSquads ? "flag.fill" : "person.fill", "\(s.alive)", Ink.navy); chip("target", "\(s.tags)", Ink.orange)
                if s.life != .aboard { chip("drop.fill", s.shrinking ? "Moving" : clock(s.soakTimer), s.shrinking ? Ink.teal : Color(hex: 0x2D6CDF)) }
            } else if mode == .brawl {
                chip(session.online ? "person.fill" : "person.3.fill", "\(s.scores[0])", Color(hex: 0x1599C4)); Text(clock(s.clock)).font(.toy(17)).monospacedDigit().foregroundStyle(.white).outlined(); chip(session.online ? "person.fill" : "person.3.fill", "\(s.scores[1])", Ink.orange)
            } else if s.drill > 0 { chip("timer", clock(s.drill), Ink.navy); chip("star.fill", "\(s.score)", Ink.orange); if s.combo > 1 { chip("flame.fill", "×\(s.combo)", Ink.pink) } }
        }.padding(.trailing, pad ? 0 : 190).frame(height: 36).accessibilityElement(children: .combine)
    }
    private func clock(_ t: Float) -> String { let v = max(0, Int(t.rounded(.up))); return String(format: "%d:%02d", v / 60, v % 60) }
    private func chip(_ i: String, _ t: String, _ c: Color) -> some View { HStack(spacing: 5) { Image(systemName: i).font(.system(size: 11, weight: .black)); Text(t).font(.toy(15)).monospacedDigit().lineLimit(1).fixedSize() }.foregroundStyle(.white).padding(.horizontal, 9).padding(.vertical, 5).background(Capsule().fill(c.opacity(0.88))).overlay(Capsule().strokeBorder(.white.opacity(0.85), lineWidth: 1.5)) }
    private func caption(_ t: (who: String, text: String)) -> some View {
        (Text(t.who + "  ").foregroundColor(Ink.sun) + Text(t.text)).font(.label(13)).foregroundStyle(.white).multilineTextAlignment(.center).padding(.horizontal, 12).padding(.vertical, 6).background(RoundedRectangle(cornerRadius: 10).fill(Ink.navy.opacity(0.72))).frame(maxWidth: 430)
    }
    @ViewBuilder private var rangePanel: some View {
        if s.lesson >= 0 {
            HStack(spacing: 8) { Text("\(s.lesson + 1)/\(Match.lessons.count)  \(Match.lessons[s.lesson].title)").font(.toy(14)); ProgressView(value: Double(min(1, s.lessonProgress))).tint(Ink.sun).frame(width: 70) }.foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 6).background(Capsule().fill(Ink.teal.opacity(0.9)))
        }
        if let c = s.chrono { Text(c).font(.label(13)).monospacedDigit().foregroundStyle(.white).outlined() }
    }
    private var feed: some View {
        VStack(alignment: .trailing, spacing: 3) { ForEach(s.feed) { f in HStack(spacing: 5) { Text(f.a); Image(systemName: f.icon).foregroundStyle(Ink.sun); Text(f.b) }.font(.label(11)).foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill((f.mine ? Ink.orange : Ink.navy).opacity(0.62))) } }.frame(maxWidth: 230, alignment: .trailing).allowsHitTesting(false)
    }
    @ViewBuilder private var center: some View {
        if let n = s.notice { Text(n).font(.toy(mode == .callShot ? 24 : 15)).foregroundStyle(.white).outlined().transition(.opacity).padding(.bottom, mode == .callShot ? 130 : 0) }
        if s.life == .downed { VStack(spacing: 2) { Text("You're down").font(.toy(22)); Text("A teammate can high-five you back in · \(Int(s.downTime))s").font(.label(13)) }.foregroundStyle(.white).outlined() }
        if let w = s.spectating { Text("Tag Cam · \(w)").font(.toy(16)).foregroundStyle(.white).outlined() }
        if s.life == .out && mode == .brawl { Text("Back in a moment…").font(.toy(18)).foregroundStyle(.white).outlined() }
        if s.life == .gliding { Text("Look down to dive").font(.label(13)).foregroundStyle(.white).outlined() }
        if mode.isRoyale && s.soakDistance > 0 && s.life == .active && (s.shrinking || s.soakTimer < 25) { HStack(spacing: 5) { Image(systemName: "figure.run"); Text("Dry zone \(Int(s.soakDistance)) m") }.font(.toy(14)).foregroundStyle(Ink.sky).outlined() }
        if let t = s.heal {
            HStack(spacing: 7) {
                Image(systemName: pad && s.snacks.contains { $0 > 0 } ? "dpad.up.filled" : "takeoutbag.and.cup.and.straw.fill").font(.system(size: 16, weight: .bold)); Text(t).font(.toy(14)).lineLimit(1)
            }.foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 6).background(Capsule().fill(Color(hex: 0x3A9B3F).opacity(0.92)))
        }
        if let p = s.prompt, s.life != .aboard, mode != .callShot {
            HStack(spacing: 7) {
                if pad { Image(systemName: PadReader.shared.glyph(\.buttonX)).font(.system(size: 18, weight: .bold)) } else { Image(systemName: "hand.tap.fill") }
                Text(p).font(.toy(14)).lineLimit(1)
            }.foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 6).background(Capsule().fill(Ink.navy.opacity(0.75)))
        }
    }
    private func bottom(_ tall: Bool) -> some View {
        VStack(spacing: 5) {
            if s.life == .active {
                HStack(spacing: 6) { ForEach(s.blasters.indices, id: \.self) { i in slot(i, tall || pad) } }
                HStack(spacing: 7) {
                    VStack(spacing: 3) { bar(s.padding, Color(hex: 0x5FB8FF), 6); bar(s.vest, s.vest < 35 ? Ink.orange : Color(hex: 0x7CF24A), 10) }.frame(width: tall ? 260 : 190)
                    Text("\(Int(s.vest.rounded(.up)))").font(.toy(17)).monospacedDigit().foregroundStyle(.white).outlined().frame(width: 38, alignment: .leading)
                    item("takeoutbag.and.cup.and.straw.fill", "\(s.snacks.reduce(0, +))")
                    Button { session.nextGadget = true } label: { item(s.gadget.symbol, "\(s.gadgetCount)") }.buttonStyle(.plain).accessibilityLabel("Next gadget, \(s.gadget.name)")
                    if mode.isRoyale { item("ticket.fill", "\(s.tickets)") }
                }.accessibilityElement(children: .combine).accessibilityLabel("Vest \(Int(s.vest)), padding \(Int(s.padding))")
            }
        }
    }
    private func bar(_ v: Float, _ c: Color, _ h: CGFloat) -> some View {
        GeometryReader { g in ZStack(alignment: .leading) { Capsule().fill(.black.opacity(0.45)); Capsule().fill(c).frame(width: max(0, g.size.width * CGFloat(v / 100))) }.overlay(Capsule().strokeBorder(.white.opacity(0.9), lineWidth: 1.2)) }.frame(height: h)
    }
    private func item(_ i: String, _ t: String) -> some View { HStack(spacing: 3) { Image(systemName: i).font(.system(size: 12, weight: .black)); Text(t).font(.toy(13)).monospacedDigit() }.foregroundStyle(.white).outlined() }
    /// The rounds left are the biggest thing in it: you read them mid-fight. With thumbs on a phone there is less room between them.
    private func slot(_ i: Int, _ roomy: Bool) -> some View {
        let b = s.blasters[i], on = i == s.active
        return Button { session.slotRequest = i } label: {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 2).fill(Color(hex: TierColor.hex[b.tier])).frame(width: 4, height: 34)
                VStack(alignment: .leading, spacing: 0) {
                    Text(b.name).font(.label(10)).lineLimit(1).minimumScaleFactor(0.7)
                    HStack(spacing: 3) { if on || roomy { Image(systemName: ammoIcons[b.family]).font(.system(size: on ? 12 : 9, weight: .black)) }; Text("\(b.mag)").font(.toy(on ? (roomy ? 28 : 25) : 17)).foregroundStyle(b.mag == 0 ? Ink.orange : .white).fixedSize(); Text(b.reserve > 900 ? "∞" : "\(b.reserve)").font(.label(on ? 14 : 11)).opacity(0.8).fixedSize()
                        ForEach(Mods.each.filter { b.mods & $0.rawValue != 0 }, id: \.rawValue) { Image(systemName: $0.symbol).font(.system(size: 7, weight: .black)).foregroundStyle(Color(hex: 0xC99BFF)) } }.monospacedDigit()
                }
                Spacer(minLength: 0)
            }.foregroundStyle(.white).padding(.horizontal, 6).frame(width: on ? (roomy ? 156 : 126) : (roomy ? 104 : 82), height: roomy ? 50 : 45).background(RoundedRectangle(cornerRadius: 9).fill(Ink.navy.opacity(on ? 0.82 : 0.45))).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(on ? .white : .white.opacity(0.35), lineWidth: on ? 2 : 1))
        }.buttonStyle(.plain).accessibilityLabel("\(b.name), \(b.mag) loaded, \(b.reserve) spare")
    }

    // MARK: Maps

    private func mapPanel(_ tall: Bool) -> some View {
        let size: CGFloat = tall ? 150 : 96, range: CGFloat = 58
        return VStack(alignment: .leading, spacing: 3) {
            MapCanvas(s: s, image: session.world.miniMap, extent: CGFloat(session.match.map.extent), center: CGPoint(x: CGFloat(s.pos.x), y: CGFloat(s.pos.y)), span: range, places: []).frame(width: size, height: size).clipShape(Circle()).overlay(Circle().strokeBorder(.white, lineWidth: 3)).shadow(color: .black.opacity(0.35), radius: 3, y: 2)
                .contentShape(Circle()).onTapGesture { if mode != .range { model.showMap.toggle() } }.accessibilityLabel("Map. You are in \(s.place)")
            Text(s.place).font(.toy(12)).foregroundStyle(.white).outlined()
        }
    }
    private func bigMap(_ d: CGFloat) -> some View {
        MapCanvas(s: s, image: session.world.miniMap, extent: 160, center: .zero, span: 160, places: session.match.map.places).frame(width: d, height: d).clipShape(RoundedRectangle(cornerRadius: 18)).overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white, lineWidth: 5)).shadow(radius: 10).onTapGesture { model.showMap = false }
    }
}

struct MapCanvas: View {
    let s: HUDState, image: UIImage, extent: CGFloat, center: CGPoint, span: CGFloat, places: [Place]
    var body: some View {
        Canvas { c, size in
            let k = size.width / (span * 2)
            func p(_ v: V2) -> CGPoint { CGPoint(x: (CGFloat(v.x) - center.x + span) * k, y: (CGFloat(v.y) - center.y + span) * k) }
            c.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: 0x7DAE5C)))
            let o = p(V2(Float(-extent), Float(-extent))); c.draw(Image(uiImage: image), in: CGRect(x: o.x, y: o.y, width: extent * 2 * k, height: extent * 2 * k))
            func circle(_ q: V2, _ r: Float) -> Path { let a = p(q), d = CGFloat(r) * k; return Path(ellipseIn: CGRect(x: a.x - d, y: a.y - d, width: d * 2, height: d * 2)) }
            if s.soakRadius < 900 {
                var out = Path(CGRect(origin: .zero, size: size)); out.addPath(circle(s.soakCenter, s.soakRadius))
                c.fill(out, with: .color(Color(hex: 0x2FA8E0).opacity(0.45)), style: FillStyle(eoFill: true))
                c.stroke(circle(s.soakCenter, s.soakRadius), with: .color(Color(hex: 0x9BE8FF)), lineWidth: 2)
                if s.nextRadius < s.soakRadius - 0.5 { c.stroke(circle(s.nextCenter, s.nextRadius), with: .color(.white), style: .init(lineWidth: 2, dash: [5, 3])) }
            }
            for pl in places { c.draw(Text(pl.name).font(.label(11)).foregroundStyle(.white), at: CGPoint(x: p(V2(pl.pos.x, pl.pos.z)).x + 0.8, y: p(V2(pl.pos.x, pl.pos.z)).y + 0.8)); c.draw(Text(pl.name).font(.label(11)).foregroundStyle(Ink.navy), at: p(V2(pl.pos.x, pl.pos.z))) }
            for d in s.drops { let q = p(d); c.fill(Path(roundedRect: CGRect(x: q.x - 5, y: q.y - 5, width: 10, height: 10), cornerRadius: 2), with: .color(Ink.sun)); c.stroke(Path(roundedRect: CGRect(x: q.x - 5, y: q.y - 5, width: 10, height: 10), cornerRadius: 2), with: .color(Ink.navy), lineWidth: 1.5) }
            for m in s.mates { let q = p(m); c.fill(Path(ellipseIn: CGRect(x: q.x - 4, y: q.y - 4, width: 8, height: 8)), with: .color(Ink.sky)); c.stroke(Path(ellipseIn: CGRect(x: q.x - 4, y: q.y - 4, width: 8, height: 8)), with: .color(.white), lineWidth: 1.5) }
            let me = p(s.pos); var arrow = Path(); arrow.move(to: CGPoint(x: 0, y: -8)); arrow.addLine(to: CGPoint(x: 6, y: 6)); arrow.addLine(to: CGPoint(x: 0, y: 3)); arrow.addLine(to: CGPoint(x: -6, y: 6)); arrow.closeSubpath()
            let t = CGAffineTransform(translationX: me.x, y: me.y).rotated(by: -CGFloat(s.yaw)); c.fill(arrow.applying(t), with: .color(Ink.orange)); c.stroke(arrow.applying(t), with: .color(.white), lineWidth: 1.5)
        }
    }
}
