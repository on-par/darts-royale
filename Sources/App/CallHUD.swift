import SwiftUI
import simd

/// What the Call Your Shot screens need to know, copied off the simulation each frame.
struct HUDCall: Equatable {
    struct Seat: Equatable { var name: String, letters: Int, up: Bool, caller: Bool, bot: Bool }
    var seats: [Seat], word: String
    var phase: CallShot.Phase, title: String, line: String, problem: String?
    var steps: [String] = [], done = 0
    var time: Float, bend: Float?, blaster: String, mine: Bool, passTo: String?, passWhy = ""
    var verdict: String?, made = false, planted: Bool, watch = false
    var twist: String?, rule = "", icon = ""

    init(_ m: Match) {
        let g = m.call!, me = m.player, y = g.yard
        word = g.rules.word; phase = g.phase; time = g.timer; blaster = me.blaster.info.name; mine = m.yours; made = g.made
        seats = g.seats.enumerated().map { Seat(name: $1.name, letters: $1.letters, up: $0 == g.up, caller: $0 == g.caller, bot: $1.bot) }
        planted = g.phase == .attempt || me.aiming
        bend = me.blaster.family == .disc && (g.phase == .plan || g.phase == .attempt) ? me.bend : nil
        if let t = g.twist {
            twist = t.name; rule = t.rule
            let right = simd_dot(y.wind, rightOf(yaw: y.yaw)) > 0
            icon = ["arrow.triangle.turn.up.right.diamond.fill", right ? "arrow.right" : "arrow.left", "2.circle.fill", "circle.hexagongrid.fill", "ruler.fill", "eye.slash.fill"][t.rawValue]
        }
        let who = seats[g.up].name, setting = g.up == g.caller
        switch g.phase {
        case .plan: title = mine ? "Your call" : "\(who) is planning"
        case .over: title = "Game over"
        case .pass where setting: title = "\(who)'s call"
        default: title = mine ? (setting ? "Now make it" : g.secondTry ? "Second try" : "Match it") : "\(who) \(setting ? "goes for it" : "has to match")"
        }
        if let k = g.call {
            line = y.sentence(k.route); steps = k.route.steps.map(y.words) + [y.targets[k.route.target].verb]; if k.route.bend { steps.insert("bend it", at: 0) }
            done = g.phase == .flight || g.phase == .verdict ? (k.route.bend && g.flown.bend ? 1 : 0) + g.flown.matched(k.route) : 0
            if g.phase == .verdict && g.made { done = steps.count }
        } else if mine, let t = g.preview, t.route.target >= 0 { line = y.sentence(t.route) } else { line = mine ? "Walk around, then line one up" : "Looking for something nasty…" }
        watch = mine && g.glimpse > 0
        problem = g.phase == .plan && mine ? g.problem : nil
        if g.phase == .pass { passTo = who; passWhy = setting ? "It's your call." : "Match this: " + line }
        if g.phase == .verdict { verdict = g.why }
    }
}

struct CallHUD: View {
    let session: GameSession, c: HUDCall, pad: Bool, tall: Bool
    var body: some View {
        ZStack {
            VStack(alignment: .leading, spacing: 6) { card; seats; Spacer() }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 8) { Spacer(); if let v = c.verdict { verdict(v) }; if c.mine && (c.phase == .plan || c.phase == .attempt) { controls } }.padding(.bottom, 4)
            if pad && c.mine && (c.phase == .plan || c.phase == .attempt) { VStack { Spacer(); HStack { Spacer(); PadLegend(c: c, tall: tall) } }.padding(.bottom, 4).allowsHitTesting(false) }
        }
    }
    private var card: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack { Text(c.title).font(.toy(tall ? 19 : 16)).lineLimit(1).minimumScaleFactor(0.7); Spacer(); if c.mine && (c.phase == .plan || c.phase == .attempt) { Text("\(max(0, Int(c.time.rounded(.up))))").font(.toy(16)).monospacedDigit().foregroundStyle(c.time < 10 ? Ink.orange : Ink.navy.opacity(0.6)) } }
            if let t = c.twist {
                HStack(spacing: 6) { Image(systemName: c.icon).font(.system(size: 13, weight: .black)); VStack(alignment: .leading, spacing: 0) { Text(t).font(.toy(13)); Text(c.rule).font(.label(10)).lineLimit(1).minimumScaleFactor(0.7) }; Spacer(minLength: 0) }
                    .foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 4).background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0xB8336A)))
            }
            if c.steps.isEmpty { Text(c.line).font(.label(13)).lineLimit(2).fixedSize(horizontal: false, vertical: true) }
            else {
                ForEach(c.steps.indices, id: \.self) { i in
                    HStack(spacing: 6) { Image(systemName: i < c.done ? "checkmark.circle.fill" : "\(i + 1).circle.fill").foregroundStyle(i < c.done ? Color(hex: 0x3A9B3F) : Ink.teal); Text(c.steps[i].prefix(1).uppercased() + c.steps[i].dropFirst()).lineLimit(1).minimumScaleFactor(0.7) }.font(.label(tall ? 15 : 13))
                }
            }
        }.foregroundStyle(Ink.navy).padding(.horizontal, 12).padding(.vertical, 8).frame(width: tall ? 290 : 232, alignment: .leading).dieCut(Ink.cream, radius: 14).allowsHitTesting(false).accessibilityElement(children: .combine)
    }
    private var seats: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(c.seats.indices, id: \.self) { i in
                let s = c.seats[i], out = s.letters >= c.word.count
                HStack(spacing: 6) {
                    Text(s.name).font(.label(12)).lineLimit(1).frame(width: tall ? 120 : 92, alignment: .leading).strikethrough(out)
                    HStack(spacing: 3) { ForEach(0..<c.word.count, id: \.self) { k in Text(String(Array(c.word)[k])).font(.toy(13)).foregroundStyle(k < s.letters ? .white : .white.opacity(0.35)).frame(width: 18, height: 18).background(RoundedRectangle(cornerRadius: 4).fill(k < s.letters ? Ink.orange : .black.opacity(0.25))) } }
                }.foregroundStyle(.white).padding(.horizontal, 8).padding(.vertical, 4).background(RoundedRectangle(cornerRadius: 9).fill(Ink.navy.opacity(s.up ? 0.88 : 0.7))).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(s.up ? Ink.sun : .clear, lineWidth: 2)).opacity(out ? 0.6 : 1)
                    .accessibilityElement(children: .ignore).accessibilityLabel("\(s.name), \(s.letters) of \(c.word.count) letters")
            }
        }.allowsHitTesting(false)
    }
    private func verdict(_ v: String) -> some View {
        VStack(spacing: 0) { Text(c.made ? "MADE IT" : "NO GOOD").font(.toy(tall ? 46 : 36)).foregroundStyle(c.made ? Color(hex: 0x7CF24A) : Ink.orange); Text(v).font(.toy(16)).foregroundStyle(.white) }.outlined().padding(.bottom, tall ? 120 : 60).allowsHitTesting(false)
    }
    @ViewBuilder private var controls: some View {
        if c.watch { Text("Remember this line").font(.toy(17)).foregroundStyle(Ink.pink).outlined().allowsHitTesting(false) }
        if let b = c.bend {
            VStack(spacing: 2) {
                ZStack { Capsule().fill(.black.opacity(0.4)).frame(width: 150, height: 10); Rectangle().fill(.white.opacity(0.7)).frame(width: 2, height: 14); Circle().fill(Ink.sun).frame(width: 18, height: 18).overlay(Circle().strokeBorder(.white, lineWidth: 2)).offset(x: CGFloat(b) * 66) }
                Text(c.planted ? "Left stick bends the disc" : "Aim, then left stick bends the disc").font(.label(11)).foregroundStyle(.white).outlined()
            }.allowsHitTesting(false).accessibilityElement(children: .ignore).accessibilityLabel("Bend \(Int(b * 100)) percent")
        } else if c.planted { Text("Left stick fine-tunes your aim").font(.label(11)).foregroundStyle(.white).outlined().allowsHitTesting(false) }
        else { Text("\(c.blaster)  ·  Aim to plant your feet").font(.label(11)).foregroundStyle(.white).outlined().allowsHitTesting(false) }
        if c.phase == .plan {
            if let p = c.problem { Text(p).font(.toy(14)).foregroundStyle(.white).padding(.horizontal, 14).padding(.vertical, 9).background(Capsule().fill(Ink.navy.opacity(0.7))).allowsHitTesting(false) }
            else {
                Button { session.pressUse = true } label: { HStack(spacing: 8) { Image(systemName: pad ? PadReader.shared.glyph(\.buttonA) : "megaphone.fill").font(.system(size: 17, weight: .black)); Text("Call it").font(.toy(18)) }.foregroundStyle(.white).padding(.horizontal, 24).frame(minHeight: 46).dieCut(Color(hex: 0x3A9B3F), radius: 16) }.buttonStyle(Press())
            }
        }
    }
}

/// What every button does right now, drawn with the marks on the controller in your hands.
struct PadLegend: View {
    @ObservedObject private var pad = PadReader.shared
    let c: HUDCall, tall: Bool
    private struct Key: Identifiable { let glyph: String, text: String; var on = true, big = false; var id: String { text } }
    private var keys: [Key] {
        let a = pad.glyph(\.buttonA), y = pad.glyph(\.buttonY), lt = pad.glyph(\.leftTrigger), rt = pad.glyph(\.rightTrigger), move = "l.joystick", look = "r.joystick"
        let stick = c.bend != nil ? "Bend the disc" : "Fine-tune"
        if c.phase == .attempt { return [Key(glyph: rt, text: "Shoot!", big: true), Key(glyph: look, text: "Aim"), Key(glyph: move, text: stick), Key(glyph: lt, text: "Zoom in")] }
        return [Key(glyph: a, text: "Call this shot", on: c.problem == nil, big: true), Key(glyph: rt, text: "Practice shot"), Key(glyph: look, text: "Aim"),
                Key(glyph: move, text: c.planted ? stick : "Walk"), Key(glyph: lt, text: c.planted ? "Let go to walk" : "Hold to line up"), Key(glyph: y, text: "Next blaster")]
    }
    var body: some View {
        VStack(alignment: .leading, spacing: tall ? 7 : 4) {
            ForEach(keys) { k in
                HStack(spacing: 9) {
                    Image(systemName: UIImage(systemName: k.glyph) == nil ? "circle" : k.glyph).font(.system(size: (k.big ? 24 : 18) * (tall ? 1.2 : 1), weight: .bold)).foregroundStyle(k.big ? Ink.sun : .white).frame(width: tall ? 38 : 30)
                    Text(k.text).font(k.big ? .toy(tall ? 19 : 16) : .label(tall ? 15 : 13))
                }.opacity(k.on ? 1 : 0.45)
            }
        }.foregroundStyle(.white).padding(.horizontal, 12).padding(.vertical, 8).background(RoundedRectangle(cornerRadius: 14).fill(Ink.navy.opacity(0.72))).accessibilityElement(children: .combine)
    }
}

/// Between people: hides nothing, but nobody's clock runs until they have the device in their hands.
struct PassCard: View {
    let session: GameSession, name: String, why: String
    var body: some View {
        NavScreen(initial: "ready") {
            VStack(spacing: 10) {
                Image(systemName: "hand.point.up.left.and.text.fill").font(.system(size: 30, weight: .black)).foregroundStyle(Ink.orange)
                Text("Pass to \(name)").font(.toy(28)).foregroundStyle(Ink.navy).lineLimit(1).minimumScaleFactor(0.6)
                Text(why).font(.label(15)).foregroundStyle(Ink.navy.opacity(0.8)).multilineTextAlignment(.center)
                ToyButton(id: "ready", title: "I'm ready", symbol: "checkmark", size: 18, wide: true) { session.pressUse = true }
            }.padding(22).frame(width: 340).dieCut(Ink.cream, radius: 24, edge: 5)
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.black.opacity(0.35).ignoresSafeArea())
    }
}

struct CallSetupView: View {
    @EnvironmentObject var app: AppModel
    @ObservedObject var profile = Profile.shared
    @State private var people = 1
    @State private var bots = 1
    @State private var quick = false
    @State private var place = CallPlace.tour
    @State private var twists = true
    private var line: AimLine { profile.data.settings.aimLine ?? .short }
    var body: some View {
        NavScreen(initial: "play", back: { app.screen = .home }) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack { ToyButton(id: "back", title: "Back", symbol: "chevron.left", color: Ink.cream, ink: Ink.navy, size: 14) { app.screen = .home }; Text("Call Your Shot").font(.toy(24)).foregroundStyle(.white).outlined() }
                    ViewThatFits(in: .vertical) { rows; ScrollView(showsIndicators: false) { rows } }.dieCut(Ink.cream, radius: 20, edge: 4)
                }.frame(maxWidth: 480)
                VStack(alignment: .leading, spacing: 8) {
                    Text("How it goes").font(.toy(17)).foregroundStyle(Ink.sun)
                    ForEach(["Set up any shot and call it.", "Make it first try, from the same spot.", "Everyone else must copy it or take a letter.", "Miss your own call and the turn moves on."], id: \.self) { Text($0).font(.label(13)).fixedSize(horizontal: false, vertical: true) }
                    ToyButton(id: "play", title: "Let's play", symbol: "scope", size: 17, wide: true) { app.play(.callShot, call: CallRules(humans: people, bots: bots, word: quick ? "POP" : "FOAM", line: line, place: place, twists: twists)) }.padding(.top, 4)
                }.foregroundStyle(.white).padding(16).frame(width: 236).dieCut(Ink.navy, radius: 20, edge: 4)
            }.padding(.horizontal, 16).padding(.vertical, 12).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
    private var rows: some View {
        VStack(alignment: .leading, spacing: 6) {
            row("Where", place == .tour ? "Everybody calls once, then the games move on" : "Every call in one place", "y", CallPlace.allCases.map(\.name), place.rawValue) { place = CallPlace(rawValue: $0)! }
            HStack(spacing: 14) {
                row("People", "Pass one device", "p", ["1", "2", "3", "4"], people - 1) { people = $0 + 1; if people == 1 { bots = max(1, bots) } }
                row("Bots", profile.data.settings.difficulty.name, "b", people == 1 ? ["1", "2"] : ["0", "1", "2"], people == 1 ? bots - 1 : bots) { bots = people == 1 ? $0 + 1 : $0 }
            }
            HStack(spacing: 14) {
                row("Spell", "Letters until you're out", "w", ["FOAM", "POP"], quick ? 1 : 0) { quick = $0 == 1 }
                row("Twists", "Surprise rules", "t", ["On", "Off"], twists ? 0 : 1) { twists = $0 == 0 }
            }
            row("Aim line", "While planning you always see it all", "l", AimLine.allCases.map(\.name), line.rawValue) { profile.data.settings.aimLine = AimLine(rawValue: $0) }
        }.padding(.horizontal, 14).padding(.vertical, 9)
    }
    private func row(_ t: String, _ sub: String, _ key: String, _ names: [String], _ sel: Int, _ set: @escaping (Int) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 8) { Text(t).font(.toy(15)).lineLimit(1).fixedSize(); Text(sub).font(.label(11)).lineLimit(1).minimumScaleFactor(0.7).opacity(0.65) }
            HStack(spacing: 8) {
                ForEach(names.indices, id: \.self) { i in
                    let go = { set(i); AudioEngine.shared.play(.ui, 0.5) }
                    Button(action: go) { Text(names[i]).font(.label(14)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(sel == i ? .white : Ink.navy).frame(maxWidth: .infinity, minHeight: 44).background(RoundedRectangle(cornerRadius: 11).fill(sel == i ? Ink.teal : Ink.navy.opacity(0.09))) }
                        .buttonStyle(.plain).nav("\(key)\(i)", radius: 11, go).accessibilityAddTraits(sel == i ? .isSelected : [])
                }
            }
        }.foregroundStyle(Ink.navy)
    }
}
