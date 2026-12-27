import SwiftUI

/// Toy-packaging look: cream card, navy ink, die-cut white edges, hard offset shadows.
enum Ink {
    static let navy = Color(hex: 0x14263F), cream = Color(hex: 0xFFF6E3), orange = Color(hex: 0xF0562B), teal = Color(hex: 0x12A5B5), sun = Color(hex: 0xFFC531), sky = Color(hex: 0x35D0FF), pink = Color(hex: 0xF25F9C)
}
extension Color { init(hex: Int) { self.init(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255) } }
extension Font {
    static func toy(_ s: CGFloat) -> Font { .system(size: s, weight: .black, design: .rounded) }
    static func label(_ s: CGFloat) -> Font { .system(size: s, weight: .bold, design: .rounded) }
}
struct DieCut: ViewModifier {
    var fill: Color, radius: CGFloat = 16, edge: CGFloat = 3
    func body(content: Content) -> some View {
        content.background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(fill)
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.white, lineWidth: edge))
            .compositingGroup().shadow(color: Ink.navy.opacity(0.45), radius: 0, x: 0, y: 4))
    }
}
extension View {
    func dieCut(_ c: Color, radius: CGFloat = 16, edge: CGFloat = 3) -> some View { modifier(DieCut(fill: c, radius: radius, edge: edge)) }
    /// Legible over any part of the world.
    func outlined(_ c: Color = Ink.navy.opacity(0.85)) -> some View { shadow(color: c, radius: 0.5, x: 1, y: 1).shadow(color: c, radius: 1.5) }
}

// MARK: - Controller-driven menus

/// Every menu control registers its frame here; the d-pad then moves to the nearest one in that direction.
final class NavModel: ObservableObject {
    struct Item { var frame: CGRect; var action: () -> Void; var adjust: ((Int) -> Void)? }
    @Published var focus: String?
    var items: [String: Item] = [:]
    var back: (() -> Void)?, start: (() -> Void)?, tabs: ((Int) -> Void)?, initial: String?
    private let token = UUID()
    private static var current: UUID?

    func activate() {
        Self.current = token
        PadReader.shared.onMenu = { [weak self] in self?.handle($0) }
        if focus == nil { focus = initial }
    }
    func deactivate() { if Self.current == token { Self.current = nil; PadReader.shared.onMenu = nil } }
    private func handle(_ i: PadReader.MenuInput) {
        switch i {
        case .select: if let f = focus, let it = items[f] { it.action() } else { focus = initial ?? items.keys.sorted().first }
        case .back: back?()
        case .start: start?()
        case .tabLeft: tabs?(-1)
        case .tabRight: tabs?(1)
        case .left, .right:
            if let f = focus, let a = items[f]?.adjust { a(i == .right ? 1 : -1); AudioEngine.shared.play(.ui, 0.3) } else { move(i == .right ? CGVector(dx: 1, dy: 0) : CGVector(dx: -1, dy: 0)) }
        case .up: move(CGVector(dx: 0, dy: -1))
        case .down: move(CGVector(dx: 0, dy: 1))
        }
    }
    private func move(_ d: CGVector) {
        guard let f = focus, let from = items[f]?.frame else { focus = initial ?? items.keys.sorted().first; return }
        var best: String?, bs = CGFloat.infinity
        for (k, v) in items where k != f {
            let dx = v.frame.midX - from.midX, dy = v.frame.midY - from.midY, along = dx * d.dx + dy * d.dy, across = abs(dx * d.dy) + abs(dy * d.dx)
            // Overlap on the cross axis counts as aligned, so wide rows lead to narrow buttons and back
            let overlap = d.dx != 0 ? v.frame.minY < from.maxY - 2 && v.frame.maxY > from.minY + 2 : v.frame.minX < from.maxX - 2 && v.frame.maxX > from.minX + 2
            guard along > 6 else { continue }
            let s = along + across * (overlap ? 0.35 : 2.4)
            if s < bs { bs = s; best = k }
        }
        if let b = best { focus = b; AudioEngine.shared.play(.ui, 0.25) }
    }
}

struct NavItem: ViewModifier {
    @EnvironmentObject var nav: NavModel
    @ObservedObject var pad = PadReader.shared
    let id: String, radius: CGFloat, action: () -> Void
    var adjust: ((Int) -> Void)?
    func body(content: Content) -> some View {
        content
            .overlay { if pad.controller != nil && nav.focus == id { RoundedRectangle(cornerRadius: radius + 4, style: .continuous).stroke(Ink.sun, lineWidth: 4).padding(-5).shadow(color: .black.opacity(0.4), radius: 2) } }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { nav.items[id] = .init(frame: $0, action: action, adjust: adjust) }
            .onAppear { if nav.items[id] != nil { nav.items[id]!.action = action; nav.items[id]!.adjust = adjust } }
            .onDisappear { nav.items[id] = nil }
            .id(id)
    }
}
extension View {
    func nav(_ id: String, radius: CGFloat = 14, adjust: ((Int) -> Void)? = nil, _ action: @escaping () -> Void) -> some View { modifier(NavItem(id: id, radius: radius, action: action, adjust: adjust)) }
}

struct ToyButton: View {
    let id: String, title: String
    var symbol: String?, color = Ink.orange, ink = Color.white, size: CGFloat = 17, wide = false
    let action: () -> Void
    var body: some View {
        let go = { AudioEngine.shared.play(.ui, 0.6); action() }
        Button(action: go) {
            HStack(spacing: 8) { if let s = symbol { Image(systemName: s).font(.system(size: size * 0.9, weight: .black)) }; Text(title).font(.toy(size)).lineLimit(1).minimumScaleFactor(0.7) }
                .foregroundStyle(ink).padding(.horizontal, size).padding(.vertical, size * 0.55).frame(maxWidth: wide ? .infinity : nil).frame(minHeight: 44).dieCut(color, radius: 14)
        }.buttonStyle(Press()).nav(id, go)
    }
}
struct Press: ButtonStyle { func makeBody(configuration c: Configuration) -> some View { c.label.offset(y: c.isPressed ? 3 : 0).brightness(c.isPressed ? -0.06 : 0) } }

/// Wraps a menu screen: owns focus, claims the controller, handles Back.
struct NavScreen<C: View>: View {
    @StateObject private var nav = NavModel()
    let initial: String
    var back: (() -> Void)?, start: (() -> Void)?
    var tabs: ((Int) -> Void)?
    @ViewBuilder let content: () -> C
    var body: some View {
        content().environmentObject(nav)
            .onAppear { nav.initial = initial; nav.back = back; nav.start = start; nav.tabs = tabs; nav.activate() }
            .onDisappear { nav.deactivate() }
    }
}
