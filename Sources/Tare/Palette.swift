import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

/// A pink enamel kitchen scale by day, a plum one by night. Tomato always means "weighed".
struct Palette {
    var shell: Color, ink: Color, face: Color, alert: Color

    static let tomato = Color(hex: 0xD92B1A)
    static let paper = Color(hex: 0xFCFAFB)
    static let print = Color(hex: 0x2A1019)

    init(dark: Bool) {
        shell = Color(hex: dark ? 0x45122E : 0xF7A9C4)
        ink = Color(hex: dark ? 0xFFDCE8 : 0x2A0714)
        face = Color(hex: dark ? 0x260817 : 0xFFFFFF)
        alert = Color(hex: dark ? 0xFFA595 : 0x86100A)
    }
}
