import AppKit
import MacPulseCore

/// Draws the menu bar item as a template image, so macOS tints it for the menu bar appearance.
enum MenuBarRenderer {
    private static let height: CGFloat = 18
    private static let barWidth: CGFloat = 2.5
    private static let barSpacing: CGFloat = 1.5
    private static let groupSpacing: CGFloat = 3
    private static let barHeight: CGFloat = 15
    private static let itemSpacing: CGFloat = 7
    private static let pieDiameter: CGFloat = 15
    private static var placeholder: NSAttributedString {
        NSAttributedString(string: "—", attributes: [.font: NSFont.menuBarFont(ofSize: 0), .foregroundColor: NSColor.black])
    }

    static func image(for content: MenuBarContent) -> NSImage {
        let cpuWidth = content.coreGroups.map(barsWidth) ?? placeholder.size().width
        let memoryWidth = content.memoryFraction == nil ? placeholder.size().width : pieDiameter
        let size = NSSize(width: ceil(cpuWidth + itemSpacing + memoryWidth), height: height)

        let image = NSImage(size: size, flipped: false) { _ in
            if let groups = content.coreGroups {
                drawBars(groups)
            } else {
                drawPlaceholder(at: 0)
            }
            let memoryX = cpuWidth + itemSpacing
            if let fraction = content.memoryFraction {
                drawPie(fraction: fraction, at: memoryX)
            } else {
                drawPlaceholder(at: memoryX)
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = content.accessibilityLabel
        return image
    }

    private static func barsWidth(_ groups: [CoreGroup]) -> CGFloat {
        let bars = CGFloat(groups.reduce(0) { $0 + $1.loads.count })
        return bars * barWidth + (bars - CGFloat(groups.count)) * barSpacing + CGFloat(groups.count - 1) * groupSpacing
    }

    private static func drawBars(_ groups: [CoreGroup]) {
        let baseY = (height - barHeight) / 2
        let track = NSColor.black.withAlphaComponent(0.2)
        var x: CGFloat = 0
        for group in groups {
            // Efficiency cores are drawn lighter so the two clusters read apart at a glance.
            let fill = NSColor.black.withAlphaComponent(group.kind == .efficiency ? 0.55 : 1)
            for load in group.loads {
                track.setFill()
                NSBezierPath(roundedRect: NSRect(x: x, y: baseY, width: barWidth, height: barHeight), xRadius: 0.5, yRadius: 0.5).fill()
                let filled = max(1, barHeight * min(max(load, 0), 1))
                fill.setFill()
                NSBezierPath(roundedRect: NSRect(x: x, y: baseY, width: barWidth, height: filled), xRadius: 0.5, yRadius: 0.5).fill()
                x += barWidth + barSpacing
            }
            x += groupSpacing - barSpacing
        }
    }

    private static func drawPie(fraction: Double, at x: CGFloat) {
        let rect = NSRect(x: x, y: (height - pieDiameter) / 2, width: pieDiameter, height: pieDiameter)
        let center = NSPoint(x: rect.midX, y: rect.midY)

        NSColor.black.withAlphaComponent(0.14).setFill()
        NSBezierPath(ovalIn: rect).fill()

        let wedge = NSBezierPath()
        wedge.move(to: center)
        wedge.appendArc(withCenter: center, radius: pieDiameter / 2, startAngle: 90,
                        endAngle: 90 - 360 * min(max(fraction, 0), 1), clockwise: true)
        wedge.close()
        NSColor.black.setFill()
        wedge.fill()

        let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5))
        ring.lineWidth = 1
        NSColor.black.setStroke()
        ring.stroke()
    }

    private static func drawPlaceholder(at x: CGFloat) {
        let size = placeholder.size()
        placeholder.draw(at: NSPoint(x: x, y: (height - size.height) / 2))
    }
}
