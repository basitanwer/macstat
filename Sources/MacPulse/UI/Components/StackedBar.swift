import SwiftUI

/// Horizontal bar split into coloured segments, each sized by its share of `total`.
struct StackedBar: View {
    struct Segment {
        let bytes: UInt64
        let color: Color
    }

    let total: UInt64
    let segments: [Segment]

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                    Rectangle()
                        .fill(segment.color)
                        .frame(width: total == 0 ? 0 : geometry.size.width * min(1, CGFloat(segment.bytes) / CGFloat(total)))
                }
                Spacer(minLength: 0)
            }
            .background(.quaternary)
            .clipShape(Capsule())
        }
    }
}

struct LegendItem: View {
    let color: Color
    let text: String

    var body: some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 7, height: 7)
            Text(text)
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .monospacedDigit()
        .lineLimit(1)
    }
}
