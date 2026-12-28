import SwiftUI

extension ShapeStyle where Self == Color {
    static var page: Color { Color(light: "F7F7F5", dark: "0E0F12") }
    static var card: Color { Color(light: "FFFFFF", dark: "1A1C21") }
    static var hairline: Color { .primary.opacity(0.08) }
}

enum Theme {
    static let accent = Color("AccentColor")
    static let accentHex = "FF7A59"
    static let hour: CGFloat = 64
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
