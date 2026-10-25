import SwiftUI

/// Area + line chart of recent values scaled to `0...maxValue`, with a faint midline.
struct Sparkline: View {
    let values: [Double]
    let maxValue: Double
    var capacity = 30

    var body: some View {
        GeometryReader { geometry in
            let points = Self.points(values, maxValue: maxValue, in: geometry.size, capacity: capacity)
            ZStack {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: geometry.size.height / 2))
                    path.addLine(to: CGPoint(x: geometry.size.width, y: geometry.size.height / 2))
                }
                .stroke(.quaternary, lineWidth: 1)

                if points.count > 1 {
                    Path { path in
                        path.addLines(points)
                        path.addLine(to: CGPoint(x: points[points.count - 1].x, y: geometry.size.height))
                        path.addLine(to: CGPoint(x: points[0].x, y: geometry.size.height))
                        path.closeSubpath()
                    }
                    .fill(Color.accentColor.opacity(0.15))

                    Path { $0.addLines(points) }
                        .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                }
            }
        }
    }

    /// Newest value sits at the right edge; a partly filled history starts mid-chart rather than stretching.
    static func points(_ values: [Double], maxValue: Double, in size: CGSize, capacity: Int) -> [CGPoint] {
        guard maxValue > 0, capacity > 1 else { return [] }
        let step = size.width / CGFloat(capacity - 1)
        let offset = CGFloat(capacity - values.count)
        return values.enumerated().map { index, value in
            let ratio = min(max(value / maxValue, 0), 1)
            return CGPoint(x: (offset + CGFloat(index)) * step, y: size.height - CGFloat(ratio) * (size.height - 2) - 1)
        }
    }
}
