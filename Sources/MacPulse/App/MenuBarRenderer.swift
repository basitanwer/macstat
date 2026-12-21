import AppKit
import MacPulseCore

/// Draws the menu bar item from the parts the user chose: CPU, memory, network, then the extras.
///
/// Not a template image, because template images are one colour and download is drawn in red. The caller
/// passes colours resolved for the menu bar's current appearance and redraws when it changes.
@MainActor
enum MenuBarRenderer {
    struct Palette: Equatable {
        /// The menu bar's text colour: CPU, memory, upload and the rate text.
        var ink: NSColor
        /// Download.
        var down: NSColor
    }

    /// One drawn element: its width, and a closure that draws it with its left edge at `x`.
    private struct Part {
        var width: CGFloat
        var draw: (_ x: CGFloat) -> Void
    }

    private static let height: CGFloat = 18
    private static let barWidth: CGFloat = 2.5
    private static let barSpacing: CGFloat = 1.5
    private static let groupSpacing: CGFloat = 3
    private static let barHeight: CGFloat = 15
    private static let itemSpacing: CGFloat = 7
    private static let pieDiameter: CGFloat = 15
    private static let cpuGraphWidth: CGFloat = 30
    private static let graphWidth: CGFloat = 28
    private static let graphRatesSpacing: CGFloat = 4
    private static let rateFont = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .semibold)
    private static let cellLabelFont = NSFont.systemFont(ofSize: 7.5, weight: .semibold)
    private static let valueFont = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)

    /// An image that redraws whenever it's drawn, for the Settings preview.
    static func image(for content: MenuBarContent, palette: Palette) -> NSImage {
        let (size, draw) = layout(content, palette: palette)
        let image = NSImage(size: size, flipped: false) { _ in
            draw()
            return true
        }
        image.accessibilityDescription = content.accessibilityLabel
        return image
    }

    /// Drawn once into a bitmap at `scale` pixels per point, for the status item's layer.
    static func bitmap(for content: MenuBarContent, palette: Palette, scale: CGFloat) -> NSImage {
        let (size, draw) = layout(content, palette: palette)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0
        )?.retagging(with: .sRGB) else {
            return image(for: content, palette: palette)
        }
        // Set before the context is made: the context takes its points-to-pixels scale from it. Set after,
        // drawing lands in points as pixels, so a 2x item came out half size in the bottom-left corner.
        rep.size = size
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else {
            return image(for: content, palette: palette)
        }
        let image = NSImage(size: size)
        image.accessibilityDescription = content.accessibilityLabel
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        draw()
        NSGraphicsContext.restoreGraphicsState()
        image.addRepresentation(rep)
        return image
    }

    /// The image's size and a closure that draws every part left to right.
    private static func layout(_ content: MenuBarContent, palette: Palette) -> (NSSize, () -> Void) {
        let parts = parts(for: content, palette: palette)
        let width = ceil(parts.reduce(0) { $0 + $1.width } + CGFloat(max(parts.count - 1, 0)) * itemSpacing)
        return (NSSize(width: max(width, 1), height: height), {
            var x: CGFloat = 0
            for part in parts {
                part.draw(x)
                x += part.width + itemSpacing
            }
        })
    }

    private static func parts(for content: MenuBarContent, palette: Palette) -> [Part] {
        let ink = palette.ink
        var parts: [Part] = []
        switch content.options.cpu {
        case .bars:
            if let groups = content.coreGroups {
                parts.append(Part(width: barsWidth(groups)) { drawBars(groups, at: $0, ink: ink) })
            } else {
                parts.append(text("—", font: .menuBarFont(ofSize: 0), ink: ink))
            }
        case .graph:
            parts.append(Part(width: cpuGraphWidth) { drawCPUGraph(content.cpuColumns, capacity: content.columnCapacity, at: $0, ink: ink) })
        case .number:
            parts.append(cell(label: "CPU", value: content.cpuTotal.map(MetricFormat.percent), widest: "100%", ink: ink))
        case .hidden:
            break
        }
        switch content.options.memory {
        case .pie:
            if let fraction = content.memoryFraction {
                parts.append(Part(width: pieDiameter) { drawPie(fraction: fraction, at: $0, ink: ink) })
            } else {
                parts.append(text("—", font: .menuBarFont(ofSize: 0), ink: ink))
            }
        case .number:
            parts.append(cell(label: "MEM", value: content.memoryFraction.map(MetricFormat.percent), widest: "100%", ink: ink))
        case .hidden:
            break
        }
        let graph = Part(width: graphWidth) { drawGraph(content, at: $0, palette: palette) }
        let rates = rates(content, palette: palette)
        switch content.options.network {
        case .graphAndRates:
            parts.append(Part(width: graphWidth + graphRatesSpacing + rates.width) { x in
                graph.draw(x)
                rates.draw(x + graphWidth + graphRatesSpacing)
            })
        case .graph:
            parts.append(graph)
        case .rates:
            parts.append(rates)
        case .hidden:
            break
        }
        let extras = content.options.extras
        if extras.contains(.chipTemperature) {
            let widest = content.units.temperature == .celsius ? "99°" : "199°"
            parts.append(extra(label: nil, value: content.chipTemperature.map(content.units.temperature), widest: widest, ink: ink))
        }
        if extras.contains(.fanSpeed) {
            let value = content.fanRPM.map { $0 < 1 ? "Off" : MetricFormat.rpmDigits($0) }
            parts.append(extra(label: "FAN", value: value, widest: "8,888", ink: ink))
        }
        if extras.contains(.chipPower) {
            parts.append(extra(label: nil, value: content.chipPower.map(MetricFormat.watts), widest: "88.8 W", ink: ink))
        }
        return parts
    }

    private static func text(_ string: String, font: NSFont, ink: NSColor) -> Part {
        let text = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: ink])
        return Part(width: text.size().width) { text.draw(at: NSPoint(x: $0, y: (height - text.size().height) / 2)) }
    }

    /// A small label over a value, e.g. "CPU" over "23%". Fixed width, so the item doesn't shift as the value changes.
    private static func cell(label: String, value: String?, widest: String, ink: NSColor) -> Part {
        let labelText = NSAttributedString(string: label, attributes: [.font: cellLabelFont, .foregroundColor: ink.withAlphaComponent(0.75)])
        let valueText = NSAttributedString(string: value ?? "—", attributes: [.font: valueFont, .foregroundColor: ink])
        let width = max(labelText.size().width, NSAttributedString(string: widest, attributes: [.font: valueFont]).size().width)
        // Baselines chosen so the label's caps and the value's digits both fit the 18 pt item, like CSS line-height 1.
        let valueBaseline: CGFloat = 1.5
        let labelBaseline = valueBaseline + valueFont.capHeight + 1.8
        return Part(width: ceil(width)) { x in
            // `draw(at:)` positions the line's bottom-left; move it so each baseline lands where intended.
            labelText.draw(at: NSPoint(x: x, y: labelBaseline + cellLabelFont.descender))
            valueText.draw(at: NSPoint(x: x, y: valueBaseline + valueFont.descender))
        }
    }

    /// Text after the graphs, optionally led by a small label ("FAN"). Left-aligned in a fixed width, so the spare
    /// room falls at the item's edge rather than as a gap after the network rates.
    private static func extra(label: String?, value: String?, widest: String, ink: NSColor) -> Part {
        let text = NSMutableAttributedString()
        if let label {
            text.append(NSAttributedString(string: label + " ", attributes: [.font: cellLabelFont, .foregroundColor: ink.withAlphaComponent(0.6)]))
        }
        let valueStart = text.length
        text.append(NSAttributedString(string: value ?? "—", attributes: [.font: valueFont, .foregroundColor: ink]))
        let widestText = NSMutableAttributedString(attributedString: text)
        widestText.replaceCharacters(in: NSRange(location: valueStart, length: widestText.length - valueStart), with: widest)
        let width = ceil(max(text.size().width, widestText.size().width))
        return Part(width: width) { x in
            let size = text.size()
            text.draw(at: NSPoint(x: x, y: (height - size.height) / 2))
        }
    }

    private static func barsWidth(_ groups: [CoreGroup]) -> CGFloat {
        let bars = CGFloat(groups.reduce(0) { $0 + $1.loads.count })
        return bars * barWidth + (bars - CGFloat(groups.count)) * barSpacing + CGFloat(groups.count - 1) * groupSpacing
    }

    private static func drawBars(_ groups: [CoreGroup], at startX: CGFloat, ink: NSColor) {
        let baseY = (height - barHeight) / 2
        let track = ink.withAlphaComponent(ink.alphaComponent * 0.2)
        var x = startX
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

    /// Total CPU over the last minute as a filled line, newest on the right, 0–100 %.
    private static func drawCPUGraph(_ columns: [Double], capacity: Int, at x: CGFloat, ink: NSColor) {
        let baseY = (height - barHeight) / 2
        let rect = NSRect(x: x, y: baseY, width: cpuGraphWidth, height: barHeight)
        // A faint baseline, so an idle CPU still shows where the graph is.
        ink.withAlphaComponent(ink.alphaComponent * 0.35).setFill()
        NSRect(x: rect.minX, y: baseY, width: rect.width, height: 0.5).fill()
        guard columns.count > 1 else { return }
        let step = cpuGraphWidth / CGFloat(max(capacity, columns.count) - 1)
        let start = rect.maxX - CGFloat(columns.count - 1) * step
        let points = columns.enumerated().map { offset, load in
            NSPoint(x: start + CGFloat(offset) * step, y: baseY + barHeight * min(max(load, 0), 1))
        }
        let line = NSBezierPath()
        line.move(to: points[0])
        points.dropFirst().forEach { line.line(to: $0) }
        guard let area = line.copy() as? NSBezierPath else { return }
        area.line(to: NSPoint(x: rect.maxX, y: baseY))
        area.line(to: NSPoint(x: start, y: baseY))
        area.close()
        ink.withAlphaComponent(ink.alphaComponent * 0.3).setFill()
        area.fill()
        line.lineWidth = 1.2
        ink.setStroke()
        line.stroke()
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

    /// Upload rises from the centre line, download hangs below it, each a filled line. Newest on the right.
    private static func drawGraph(_ content: MenuBarContent, at x: CGFloat, palette: Palette) {
        let mid = height / 2
        let columns = max(content.uploadColumns.count, content.downloadColumns.count, 1)
        let step = graphWidth / CGFloat(max(columns, content.columnCapacity))
        let start = x + graphWidth - CGFloat(columns) * step
        drawHalf(content.uploadColumns, start: start, step: step, mid: mid, direction: 1, color: palette.ink)
        drawHalf(content.downloadColumns, start: start, step: step, mid: mid, direction: -1, color: palette.down)
        palette.ink.withAlphaComponent(palette.ink.alphaComponent * 0.35).setFill()
        NSRect(x: x, y: mid - 0.25, width: graphWidth, height: 0.5).fill()
    }

    /// One half of the network graph, split into separate lines wherever a sample is missing.
    private static func drawHalf(_ columns: [Double?], start: CGFloat, step: CGFloat, mid: CGFloat, direction: CGFloat, color: NSColor) {
        let half = mid - 0.5
        var segments: [[NSPoint]] = [[]]
        for (offset, fraction) in columns.enumerated() {
            guard let fraction else {
                segments.append([])
                continue
            }
            let x = start + (CGFloat(offset) + 0.5) * step
            segments[segments.count - 1].append(NSPoint(x: x, y: mid + direction * half * min(max(fraction, 0), 1)))
        }
        for points in segments where !points.isEmpty {
            // A lone sample gets a short flat line, so it stays visible.
            let ends = points.count == 1
                ? [NSPoint(x: points[0].x - step / 2, y: points[0].y), NSPoint(x: points[0].x + step / 2, y: points[0].y)]
                : points
            let line = NSBezierPath()
            line.move(to: ends[0])
            ends.dropFirst().forEach { line.line(to: $0) }
            if let area = line.copy() as? NSBezierPath, let first = ends.first, let last = ends.last {
                area.line(to: NSPoint(x: last.x, y: mid))
                area.line(to: NSPoint(x: first.x, y: mid))
                area.close()
                color.withAlphaComponent(color.alphaComponent * 0.3).setFill()
                area.fill()
            }
            line.lineWidth = 1.2
            line.lineJoinStyle = .round
            color.setStroke()
            line.stroke()
        }
    }

    /// Measured once per unit: text measurement on every redraw showed up in the idle cost.
    private static var ratesWidths: [ThroughputUnit: CGFloat] = [:]

    private static func ratesWidth(_ unit: ThroughputUnit) -> CGFloat {
        if let width = ratesWidths[unit] { return width }
        let width = ceil(DisplayUnits(throughput: unit).widestThroughputSamples
            .map { NSAttributedString(string: "↑ " + $0, attributes: [.font: rateFont]).size().width }
            .max() ?? 0)
        ratesWidths[unit] = width
        return width
    }

    /// Upload over download, the arrow coloured like its half of the graph. Fixed width: the widest text a rate can produce.
    private static func rates(_ content: MenuBarContent, palette: Palette) -> Part {
        let width = ratesWidth(content.units.throughput)
        return Part(width: width) { x in
            let capHeight = rateFont.capHeight
            let gap = height - 2 * capHeight
            let lines: [(arrow: String, value: Double?, color: NSColor, baseline: CGFloat)] = [
                ("↑", content.upload, palette.ink, gap * 2 / 3 + capHeight),
                ("↓", content.download, palette.down, gap / 3),
            ]
            for line in lines {
                let text = NSMutableAttributedString(string: line.arrow + " ", attributes: [.font: rateFont, .foregroundColor: line.color])
                text.append(NSAttributedString(
                    string: line.value.map(content.units.throughput) ?? "—",
                    attributes: [.font: rateFont, .foregroundColor: palette.ink]
                ))
                // `draw(at:)` positions the line's bottom-left; move it so the baseline lands where intended.
                text.draw(at: NSPoint(x: x, y: line.baseline + rateFont.descender))
            }
        }
    }
}
