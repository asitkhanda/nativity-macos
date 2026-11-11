import SwiftUI

private func dyn(_ light: UInt32, _ dark: UInt32) -> Color { dynamicColor(light: light, dark: dark) }

extension Color {
    static let accent600 = Color(red: 0x3C / 255, green: 0x40 / 255, blue: 0xC6 / 255)
    static let nvBg = dyn(0xFFFFFF, 0x0B0B0F)
    static let nvInk = dyn(0x111114, 0xF5F5F7)
    static let nvMuted = dyn(0x6B6B76, 0x9A9AA6)
    static let nvSurface = dyn(0xF7F7F9, 0x15151A)
    static let nvControl = dyn(0xF2F2F4, 0x1C1C22)
    static let nvLine = dyn(0xE4E4E8, 0x26262D)
    static let nvTint = dyn(0xECECF9, 0x1B1D3F)
    static let nvAccentText = dyn(0x3C40C6, 0x8387EC)
    static let nvDanger = Color(red: 0xD9 / 255, green: 0x2D / 255, blue: 0x20 / 255)
    static let nvDangerTint = dyn(0xFEF3F2, 0x2A1513)
    static let nvDangerText = dyn(0xB42318, 0xF97066)
}

/// The glow's blues: deep at the valleys, lighter at the peaks.
enum Glow {
    static let baseBottom = Color(red: 0x1F / 255, green: 0x2C / 255, blue: 1)
    static let baseLow = Color(red: 0x3A / 255, green: 0x47 / 255, blue: 1)
    static let baseMid = Color(red: 0x6F / 255, green: 0x7C / 255, blue: 1)
    static let valley = [Color(red: 6 / 255, green: 82 / 255, blue: 221 / 255), Color(red: 60 / 255, green: 64 / 255, blue: 198 / 255)]
    static let peak = [Color(red: 55 / 255, green: 66 / 255, blue: 250 / 255), Color(red: 112 / 255, green: 111 / 255, blue: 211 / 255)]
}
