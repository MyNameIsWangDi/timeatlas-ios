import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

enum Palette {
    static let bgTop = Color(hex: 0x0A0D1F)
    static let bgMid = Color(hex: 0x111433)
    static let bgBottom = Color(hex: 0x06070F)
    static let card = Color(hex: 0x151A36)
    static let cyan = Color(hex: 0x6FE3FF)
    static let violet = Color(hex: 0x8F7BFF)
}
