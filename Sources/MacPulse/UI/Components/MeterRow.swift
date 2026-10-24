import SwiftUI

struct MeterRow: View {
    let label: String
    let fraction: Double
    let value: String
    var opacity: Double = 1

    var body: some View {
        HStack(spacing: 8) {
            Text(label).foregroundStyle(.secondary).frame(width: 74, alignment: .leading)
            MeterBar(fraction: fraction, tint: Color.accentColor.opacity(opacity)).frame(height: 5)
            Text(value).monospacedDigit().frame(width: 52, alignment: .trailing)
        }
        .font(.system(size: 12))
        .accessibilityElement(children: .combine)
    }
}

struct MeterBar: View {
    let fraction: Double
    let tint: Color

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(tint).frame(width: geometry.size.width * min(max(fraction, 0), 1))
            }
        }
    }
}
