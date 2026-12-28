import SwiftUI

extension ShapeStyle where Self == Color {
    static var page: Color { Color(light: "FCFCFD", dark: "0E0F12") }
    static var sidebar: Color { Color(light: "EFF0F2", dark: "14161A") }
    static var card: Color { Color(light: "FFFFFF", dark: "1A1C21") }
    static var hairline: Color { .primary.opacity(0.08) }
}

enum Theme {
    static let accent = Color("AccentColor")
    /// Dark enough for white text.
    static let solidAccent = Color(hex: "D9482A")
    static let accentHex = "FF7A59"
    static let hour: CGFloat = 60
}

extension Color {
    init(light: String, dark: String) {
        #if os(iOS)
        self.init(uiColor: UIColor { UIColor(Color(hex: $0.userInterfaceStyle == .dark ? dark : light)) })
        #else
        self.init(nsColor: NSColor(name: nil) { NSColor(Color(hex: $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light)) })
        #endif
    }
    var hexString: String {
        #if os(iOS)
        Color.hex(from: UIColor(self).cgColor)
        #else
        Color.hex(from: NSColor(self).cgColor)
        #endif
    }
}

extension TaskCategory {
    var tint: Color {
        switch self {
        case .work: Color(hex: "5B8DEF")
        case .personal: Color(hex: "B58BF0")
        case .home: Color(hex: "E3A857")
        case .health: Color(hex: "4FBF8B")
        case .errands: Color(hex: "49B8C9")
        case .money: Color(hex: "D77FA1")
        }
    }
}

extension Priority {
    var tint: Color {
        switch self {
        case .high: Color(hex: "F0524F")
        case .medium: Color(hex: "E3A857")
        case .low: Color(hex: "5B8DEF")
        case .none: .secondary
        }
    }
}

struct GlassCard: ViewModifier {
    var radius: CGFloat = 20
    func body(content: Content) -> some View {
        content
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.hairline))
    }
}
extension View {
    func glassCard(_ radius: CGFloat = 20) -> some View { modifier(GlassCard(radius: radius)) }
}

/// Wraps its items onto new lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { arrange(proposal.width ?? .infinity, subviews).size }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, p) in zip(subviews, arrange(bounds.width, subviews).points) {
            view.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .init(width: bounds.width, height: nil))
        }
    }
    private func arrange(_ width: CGFloat, _ views: Subviews) -> (points: [CGPoint], size: CGSize) {
        var points: [CGPoint] = [], x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        for v in views {
            let s = v.sizeThatFits(.init(width: width.isFinite ? width : nil, height: nil))
            if x > 0, x + s.width > width { x = 0; y += row + spacing; row = 0 }
            points.append(CGPoint(x: x, y: y))
            x += s.width + spacing; row = max(row, s.height); widest = max(widest, x - spacing)
        }
        return (points, CGSize(width: widest, height: y + row))
    }
}

struct Chip: View {
    var text: String
    var symbol: String?
    var tint: Color = .secondary
    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).imageScale(.small) }
            Text(text)
        }
        .font(.caption.weight(.medium)).foregroundStyle(tint).lineLimit(1)
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(tint.opacity(0.14), in: Capsule())
    }
}

/// A sideways row that never shows a scroll bar, even with a mouse attached.
struct SideScroll<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View { ScrollView(.horizontal) { content }.scrollIndicators(.never) }
}
