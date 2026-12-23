import SwiftUI
import GameController
import simd

/// What the player sees of the tumbler while the barge is overhead.
struct HUDDrop {
    struct Ball: Identifiable, Equatable { var id: Int, number: Int, name: String, mine: Bool }
    var recent: [Ball] = []        // newest first
    var mine = 0, inBag = 0, aboard = 0
    var fuse: Float = 0            // seconds until our cannon goes, 0 when not called
    var canThrow = false, squad = false
    var route: Float = 0

    init?(_ m: Match) {
        guard m.mode.isRoyale, m.player.life == .aboard else { return nil }
        let l = m.lottery, me = m.player.team
        recent = l.called.enumerated().suffix(5).reversed().map { Ball(id: $0.offset, number: $0.element.ball.number, name: m.crewName($0.element.ball.team), mine: $0.element.ball.team == me) }
        mine = l.balls[me].number; inBag = l.bag.count; aboard = m.contenders.reduce(0) { $0 + ($1.life == .aboard ? 1 : 0) }
        fuse = l.fuse.map { max(0.01, $0.ends - m.time) } ?? 0
        canThrow = m.canThrowBack; squad = m.mode == .royaleSquads; route = clampf(m.barge.t, 0, 1)
    }
}

struct DropPanel: View {
    let d: HUDDrop, now: Double, pad: Bool, tall: Bool
    private var up: Bool { d.fuse > 0 }
    static func color(_ n: Int) -> Color { Color(hex: BargeModel.ballColors[n % BargeModel.ballColors.count]) }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Tumbler(now: now, count: d.inBag, mine: d.mine, home: !up).frame(width: tall ? 78 : 60, height: tall ? 78 : 60)
                if up { yourTurn } else { board }
            }
            route
        }
        .padding(.horizontal, 12).padding(.vertical, 9).frame(width: tall ? 400 : 312)
        .dieCut(up ? Ink.orange : Ink.cream, radius: 18, edge: 4)
        .scaleEffect(up ? 1.03 + 0.015 * sin(now * 12) : 1)
        if pad { HStack(spacing: 10) { key(\.buttonA, "Launch now", Ink.orange); if d.canThrow { key(\.buttonY, "Throw it back", Ink.teal) } } }
    }
    private var board: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let b = d.recent.first {
                HStack(spacing: 7) {
                    BallView(n: b.number, size: tall ? 38 : 32).id(b.id).transition(.scale(scale: 0.2).combined(with: .opacity))
                    VStack(alignment: .leading, spacing: 0) { Text("Now firing").font(.label(10)).opacity(0.6); Text(b.name).font(.toy(tall ? 19 : 16)).lineLimit(1).minimumScaleFactor(0.6) }
                    Spacer(minLength: 0)
                    HStack(spacing: -6) { ForEach(d.recent.dropFirst().prefix(tall ? 4 : 3)) { BallView(n: $0.number, size: 20) } }.opacity(0.75)
                }.animation(.spring(duration: 0.28, bounce: 0.5), value: b.id)
            } else { Text("The tumbler is warming up").font(.toy(tall ? 18 : 15)).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading) }
            HStack(spacing: 5) { Text(d.squad ? "Your squad" : "You").font(.toy(13)); BallView(n: d.mine, size: 24); Text("Go any time, or wait for your ball").font(.label(tall ? 12 : 10)).opacity(0.7).lineLimit(1).minimumScaleFactor(0.7) }
        }.foregroundStyle(Ink.navy)
    }
    private var yourTurn: some View {
        HStack(spacing: 9) {
            BallView(n: d.mine, size: tall ? 56 : 46)
            VStack(alignment: .leading, spacing: 0) {
                Text(d.squad ? "Your squad is up!" : "Your number is up!").font(.toy(tall ? 23 : 18)).lineLimit(1).minimumScaleFactor(0.7)
                Text("Cannon fires in \(Int(d.fuse.rounded(.up)))").font(.label(tall ? 15 : 13)).monospacedDigit()
            }
            Spacer(minLength: 0)
        }.foregroundStyle(.white)
    }
    /// How much of the island is left to fly over.
    private var route: some View {
        GeometryReader { g in
            let x = 11 + (g.size.width - 22) * CGFloat(d.route)
            ZStack(alignment: .leading) {
                Capsule().fill((up ? Color.white : Ink.navy).opacity(0.22)).frame(height: 5)
                Capsule().fill(up ? .white : Ink.teal).frame(width: x, height: 5)
                Image(systemName: "airplane").font(.system(size: 13, weight: .black)).foregroundStyle(up ? .white : Ink.navy).position(x: x, y: g.size.height / 2)
            }
        }.frame(height: 14)
    }
    private func key(_ b: KeyPath<GCExtendedGamepad, GCControllerButtonInput>, _ t: String, _ c: Color) -> some View {
        HStack(spacing: 7) { Image(systemName: PadReader.shared.glyph(b)).font(.system(size: 22, weight: .bold)); Text(t).font(.toy(18)).lineLimit(1) }.foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 8).dieCut(c, radius: 14)
    }
}

/// A numbered foam ball.
struct BallView: View {
    let n: Int, size: CGFloat
    var body: some View {
        ZStack {
            Circle().fill(DropPanel.color(n)); Circle().fill(RadialGradient(colors: [.white.opacity(0.55), .clear], center: .init(x: 0.32, y: 0.26), startRadius: 0, endRadius: size * 0.42))
            Circle().fill(.white).frame(width: size * 0.62); Text("\(n)").font(.toy(size * 0.38)).foregroundStyle(Ink.navy).fixedSize()
            Circle().strokeBorder(Ink.navy.opacity(0.35), lineWidth: max(1, size * 0.035))
        }.frame(width: size, height: size)
    }
}

/// Little glass globe with the balls still to come rattling around in it.
struct Tumbler: View {
    let now: Double, count: Int, mine: Int, home: Bool
    var body: some View {
        Canvas { c, s in
            let r = min(s.width, s.height * 0.92) / 2, o = CGPoint(x: s.width / 2, y: r + 1), globe = Path(ellipseIn: CGRect(x: o.x - r + 2, y: o.y - r + 2, width: r * 2 - 4, height: r * 2 - 4))
            var stand = Path(); stand.move(to: CGPoint(x: o.x - r * 0.35, y: o.y + r * 0.8)); stand.addLine(to: CGPoint(x: o.x + r * 0.35, y: o.y + r * 0.8)); stand.addLine(to: CGPoint(x: o.x + r * 0.62, y: s.height)); stand.addLine(to: CGPoint(x: o.x - r * 0.62, y: s.height)); stand.closeSubpath()
            c.fill(stand, with: .color(Ink.teal)); c.fill(globe, with: .color(Color(hex: 0xBFE6EE)))
            let b = r * 0.21
            for i in 0..<min(count, 22) {
                let k = Double(i), t = now * (2.1 + k.truncatingRemainder(dividingBy: 5) * 0.34) + k * 1.7, reach = Double(r) * (0.28 + 0.44 * abs(sin(t * 0.83 + k * 2.3)))
                let q = CGPoint(x: o.x + CGFloat(cos(t) * reach), y: o.y + CGFloat(sin(t * 1.21) * reach) * 0.86 + r * 0.1), own = i == 0 && home
                c.fill(Path(ellipseIn: CGRect(x: q.x - b, y: q.y - b, width: b * 2, height: b * 2)), with: .color(own ? DropPanel.color(mine) : Color(hex: BargeModel.ballColors[i % 6])))
                c.fill(Path(ellipseIn: CGRect(x: q.x - b * 0.5, y: q.y - b * 0.5, width: b, height: b)), with: .color(.white.opacity(0.9)))
            }
            c.stroke(globe, with: .color(Color(hex: 0xC9912F)), lineWidth: 3)
            c.fill(Path(ellipseIn: CGRect(x: o.x - r * 0.55, y: o.y - r * 0.72, width: r * 0.5, height: r * 0.3)), with: .color(.white.opacity(0.55)))
        }
    }
}
