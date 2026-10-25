import AppKit
import MacPulseCore
import SwiftUI

/// Series colours, checked with the dataviz palette validator in light and dark (see docs/plan.md).
enum SeriesColor {
    static let cpu = Color.dynamic(light: 0x007AFF, dark: 0x0A84FF)
    static let gpu = Color.dynamic(light: 0x0F9478, dark: 0x1FA785)
    static let memory = Color.dynamic(light: 0xC66A00, dark: 0xD57800)
    static let neuralEngine = Color.dynamic(light: 0xA24BD0, dark: 0xBF5AF2)

    static func power(_ component: PowerComponent) -> Color {
        switch component {
        case .cpu: cpu
        case .gpu: gpu
        case .memory: memory
        case .neuralEngine: neuralEngine
        }
    }

}

/// Diagonal stripes for spans that weren't measured.
@MainActor
enum Hatch {
    private static let light = make(dark: false)
    private static let dark = make(dark: true)

    static func paint(dark: Bool) -> ImagePaint {
        dark ? Self.dark : light
    }

    private static func make(dark: Bool) -> ImagePaint {
        let size = NSSize(width: 6, height: 6)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor(white: dark ? 1 : 0, alpha: dark ? 0.05 : 0.04).setFill()
            rect.fill()
            let stripe = NSBezierPath()
            stripe.move(to: NSPoint(x: 0, y: 0))
            stripe.line(to: NSPoint(x: size.width, y: size.height))
            stripe.move(to: NSPoint(x: -size.width / 2, y: size.height / 2))
            stripe.line(to: NSPoint(x: size.width / 2, y: size.height * 1.5))
            stripe.move(to: NSPoint(x: size.width / 2, y: -size.height / 2))
            stripe.line(to: NSPoint(x: size.width * 1.5, y: size.height / 2))
            stripe.lineWidth = 1.2
            NSColor(white: dark ? 1 : 0, alpha: 0.14).setStroke()
            stripe.stroke()
            return true
        }
        return ImagePaint(image: Image(nsImage: image))
    }
}
