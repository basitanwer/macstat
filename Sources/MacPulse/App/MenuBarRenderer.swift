import AppKit
import MacPulseCore

/// Draws the menu bar item: per-core bars, memory pie, then the network graph and rates.
///
/// Not a template image, because template images are one colour and download is drawn in red. The caller
/// passes colours resolved for the menu bar's current appearance and redraws when it changes.
@MainActor
enum MenuBarRenderer {
    struct Palette {
        /// The menu bar's text colour: CPU, memory, upload and the rate text.
        var ink: NSColor
        /// Download.
        var down: NSColor
    }

    private static let height: CGFloat = 18
    private static let barWidth: CGFloat = 2.5
    private static let barSpacing: CGFloat = 1.5
    private static let groupSpacing: CGFloat = 3
    private static let barHeight: CGFloat = 15
    private static let itemSpacing: CGFloat = 7
    private static let pieDiameter: CGFloat = 15
    private static let graphWidth: CGFloat = 28
    private static let graphRatesSpacing: CGFloat = 4
    private static let rateFont = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .semibold)
    /// Fixed so the item doesn't change width as the rates change; the widest text a rate can produce.
    private static let ratesWidth = ceil(["999 KB/s", "9.9 MB/s", "999 MB/s", "9.9 GB/s"]
        .map { NSAttributedString(string: "↑ " + $0, attributes: [.font: rateFont]).size().width }
        .max() ?? 0)

    /// Where each part sits, in image points from the left.
    private struct Layout {
        var memoryX: CGFloat
        var graphX: CGFloat
        var ratesX: CGFloat
        var width: CGFloat
    }

    private static func layout(for content: MenuBarContent) -> Layout {
        let placeholderWidth = placeholder(ink: .black).size().width
        let cpuWidth = content.coreGroups.map(barsWidth) ?? placeholderWidth
        let memoryX = cpuWidth + itemSpacing
        let graphX = memoryX + (content.memoryFraction == nil ? placeholderWidth : pieDiameter) + itemSpacing
        let ratesX = graphX + graphWidth + graphRatesSpacing
        return Layout(memoryX: memoryX, graphX: graphX, ratesX: ratesX, width: ceil(ratesX + ratesWidth))
    }

    static func image(for content: MenuBarContent, palette: Palette) -> NSImage {
        let placeholder = placeholder(ink: palette.ink)
        let layout = layout(for: content)
        let memoryX = layout.memoryX, graphX = layout.graphX, ratesX = layout.ratesX
        let size = NSSize(width: layout.width, height: height)

        let image = NSImage(size: size, flipped: false) { _ in
            if let groups = content.coreGroups {
                drawBars(groups, ink: palette.ink)
            } else {
                placeholder.draw(at: NSPoint(x: 0, y: (height - placeholder.size().height) / 2))
            }
            if let fraction = content.memoryFraction {
                drawPie(fraction: fraction, at: memoryX, ink: palette.ink)
            } else {
                placeholder.draw(at: NSPoint(x: memoryX, y: (height - placeholder.size().height) / 2))
            }
            drawGraph(content, at: graphX, palette: palette)
            drawRates(upload: content.upload, download: content.download, at: ratesX, palette: palette)
            return true
        }
        image.accessibilityDescription = content.accessibilityLabel
        return image
    }

    private static func placeholder(ink: NSColor) -> NSAttributedString {
        NSAttributedString(string: "—", attributes: [.font: NSFont.menuBarFont(ofSize: 0), .foregroundColor: ink])
    }

    private static func barsWidth(_ groups: [CoreGroup]) -> CGFloat {
        let bars = CGFloat(groups.reduce(0) { $0 + $1.loads.count })
        return bars * barWidth + (bars - CGFloat(groups.count)) * barSpacing + CGFloat(groups.count - 1) * groupSpacing
    }

    private static func drawBars(_ groups: [CoreGroup], ink: NSColor) {
        let baseY = (height - barHeight) / 2
        let track = ink.withAlphaComponent(ink.alphaComponent * 0.2)
        var x: CGFloat = 0
        for group in groups {
            // Efficiency cores are drawn lighter so the two clusters read apart at a glance.
            let fill = ink.withAlphaComponent(ink.alphaComponent * (group.kind == .efficiency ? 0.55 : 1))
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

    private static func drawPie(fraction: Double, at x: CGFloat, ink: NSColor) {
        let rect = NSRect(x: x, y: (height - pieDiameter) / 2, width: pieDiameter, height: pieDiameter)
        let center = NSPoint(x: rect.midX, y: rect.midY)

        ink.withAlphaComponent(ink.alphaComponent * 0.14).setFill()
        NSBezierPath(ovalIn: rect).fill()

        let wedge = NSBezierPath()
        wedge.move(to: center)
        wedge.appendArc(withCenter: center, radius: pieDiameter / 2, startAngle: 90,
                        endAngle: 90 - 360 * min(max(fraction, 0), 1), clockwise: true)
        wedge.close()
        ink.setFill()
        wedge.fill()

        let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5))
        ring.lineWidth = 1
        ink.setStroke()
        ring.stroke()
    }

    /// Upload rises from the centre line, download hangs below it. One column per sample, newest on the right.
    private static func drawGraph(_ content: MenuBarContent, at x: CGFloat, palette: Palette) {
        let mid = height / 2
        let half = mid - 0.5
        let columns = max(content.uploadColumns.count, content.downloadColumns.count, 1)
        let step = graphWidth / CGFloat(max(columns, 30))
        let start = x + graphWidth - CGFloat(columns) * step

        for (offset, fraction) in content.uploadColumns.enumerated() {
            guard let fraction else { continue }
            palette.ink.setFill()
            NSRect(x: start + CGFloat(offset) * step, y: mid, width: step, height: max(0.5, half * fraction)).fill()
        }
        for (offset, fraction) in content.downloadColumns.enumerated() {
            guard let fraction else { continue }
            let columnHeight = max(0.5, half * fraction)
            palette.down.setFill()
            NSRect(x: start + CGFloat(offset) * step, y: mid - columnHeight, width: step, height: columnHeight).fill()
        }
        palette.ink.withAlphaComponent(palette.ink.alphaComponent * 0.35).setFill()
        NSRect(x: x, y: mid - 0.25, width: graphWidth, height: 0.5).fill()
    }

    /// Upload over download, the arrow coloured like its half of the graph.
    private static func drawRates(upload: Double?, download: Double?, at x: CGFloat, palette: Palette) {
        let capHeight = rateFont.capHeight
        let gap = height - 2 * capHeight
        let lines: [(arrow: String, value: Double?, color: NSColor, baseline: CGFloat)] = [
            ("↑", upload, palette.ink, gap * 2 / 3 + capHeight),
            ("↓", download, palette.down, gap / 3),
        ]
        for line in lines {
            let text = NSMutableAttributedString(string: line.arrow + " ", attributes: [.font: rateFont, .foregroundColor: line.color])
            text.append(NSAttributedString(
                string: line.value.map(MetricFormat.throughput) ?? "—",
                attributes: [.font: rateFont, .foregroundColor: palette.ink]
            ))
            // `draw(at:)` positions the line's bottom-left; move it so the baseline lands where intended.
            text.draw(at: NSPoint(x: x, y: line.baseline + rateFont.descender))
        }
    }
}
