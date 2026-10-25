import AppKit
import SwiftUI

extension Color {
    /// State colours for text and badges. The system green and orange are about 2:1 on a light background, so light
    /// mode uses darker shades that stay readable on the translucent popover (about 4:1 even over grey).
    static let statusGreen = dynamic(light: 0x13692C, dark: 0x30D158)
    static let statusOrange = dynamic(light: 0x8F4700, dark: 0xFF9F0A)

    /// A colour that switches between two sRGB hex values with the appearance.
    static func dynamic(light: Int, dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}
