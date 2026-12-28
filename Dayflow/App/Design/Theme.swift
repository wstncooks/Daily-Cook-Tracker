import SwiftData
import SwiftUI

extension ShapeStyle where Self == Color {
    static var page: Color { Color(light: "FFFFFF", dark: "0B0B0C") }
    static var sidebar: Color { Color(light: "F6F6F7", dark: "131315") }
    static var card: Color { Color(light: "FFFFFF", dark: "1B1B1E") }
    static var hairline: Color { .primary.opacity(0.09) }
}

/// Black, white and grey. Weight and fill carry the meaning that color would.
enum Theme {
    /// Black on white, white on black.
    static let accent = Color(light: "111113", dark: "F5F5F7")
    static let onAccent = Color(light: "FFFFFF", dark: "0B0B0C")
    /// Mid grey for system switches, whose knob is always white.
    static let control = Color("AccentColor")
    static let hour: CGFloat = 52

    /// Each calendar keeps its own shade of grey.
    static func shade(_ hex: String) -> Color {
        let shades = [Color(light: "2F3136", dark: "E6E6EA"), Color(light: "7B7E86", dark: "A2A4AC"), Color(light: "ABADB4", dark: "6E7078")]
        return shades[hex.unicodeScalars.reduce(0) { $0 + Int($1.value) } % shades.count]
    }
}

extension Color {
    init(light: String, dark: String) {
        #if os(iOS)
        self.init(uiColor: UIColor { UIColor(Color(hex: $0.userInterfaceStyle == .dark ? dark : light)) })
        #else
        self.init(nsColor: NSColor(name: nil) { NSColor(Color(hex: $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light)) })
        #endif
    }
}

extension Priority {
    var tint: Color { self == .high ? Theme.accent : .secondary }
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

struct SolidButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.subheadline.weight(.semibold)).lineLimit(1).foregroundStyle(Theme.onAccent)
            .padding(.horizontal, 14).frame(height: 34)
            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .opacity(!isEnabled ? 0.3 : configuration.isPressed ? 0.7 : 1).contentShape(Rectangle())
    }
}
extension ButtonStyle where Self == SolidButtonStyle { static var solid: SolidButtonStyle { SolidButtonStyle() } }

/// A small switch between two or more choices.
struct Segments<Value: Hashable>: View {
    var options: [Value]
    @Binding var selection: Value
    var label: (Value) -> String
    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { o in
                let on = o == selection
                Button { withAnimation(.snappy) { selection = o } } label: {
                    Text(label(o)).font(.subheadline.weight(on ? .semibold : .medium)).lineLimit(1).foregroundStyle(on ? Theme.onAccent : .secondary)
                        .padding(.horizontal, 8).frame(maxWidth: .infinity).frame(height: 26)
                        .background { if on { RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.accent) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2).background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

/// Applies the chosen black or white look.
struct AppLook: ViewModifier {
    @Query private var preferences: [AppPreferences]
    func body(content: Content) -> some View { content.preferredColorScheme(scheme) }
    private var scheme: ColorScheme? {
        switch Appearance(rawValue: preferences.max { $0.updatedAt < $1.updatedAt }?.appearance ?? "") ?? .dark {
        case .dark: .dark
        case .light: .light
        case .system: nil
        }
    }
}

/// One tap between the white and black backgrounds.
struct LookButton: View {
    @Environment(Planner.self) private var planner
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Button(scheme == .dark ? "White background" : "Black background", systemImage: scheme == .dark ? "sun.max" : "moon") {
            planner.updatePreferences { $0.appearance = (scheme == .dark ? Appearance.light : .dark).rawValue }
        }
    }
}
