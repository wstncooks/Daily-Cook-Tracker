import SwiftUI

extension Color {
    init(hex: String) {
        let v = UInt64(hex, radix: 16) ?? 0x8A8F98
        self.init(.sRGB, red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }

    static func hex(from color: CGColor?) -> String {
        guard let color, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let c = color.converted(to: space, intent: .defaultIntent, options: nil)?.components, c.count >= 3 else { return "8A8F98" }
        return c.prefix(3).map { String(format: "%02X", Int((min(max($0, 0), 1) * 255).rounded())) }.joined()
    }
}
