import MacPulseCore
import SwiftUI

/// A titled chart with its current readings on the right and a legend underneath.
struct ChartCard<Read: View, ChartContent: View, Legend: View>: View {
    let title: String
    @ViewBuilder let read: Read
    @ViewBuilder let chart: ChartContent
    @ViewBuilder let legend: Legend

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.system(size: 12.5, weight: .semibold))
                Spacer(minLength: 8)
                HStack(spacing: 0) { read }
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            chart
            HStack(spacing: 12) { legend }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(minHeight: 15)
        }
        .padding(EdgeInsets(top: 10, leading: 12, bottom: 6, trailing: 12))
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator, lineWidth: 0.5))
    }
}

/// A value in bold, or "—" with the reason on hover.
struct ReadingText: View {
    let reading: Reading<Double>
    let format: (Double) -> String

    init(_ reading: Reading<Double>, format: @escaping (Double) -> String) {
        self.reading = reading
        self.format = format
    }

    var body: some View {
        switch reading {
        case .value(let value): Text(format(value)).fontWeight(.semibold).foregroundStyle(.primary)
        case .unavailable(let reason): Text("—").foregroundStyle(.tertiary).help(reason)
        }
    }
}

struct ChartLegendItem: View {
    /// `nil` draws the hatch used for unmeasured spans.
    let color: Color?
    let label: String
    var square = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 5) {
            if let color {
                RoundedRectangle(cornerRadius: square ? 2 : 1).fill(color).frame(width: square ? 8 : 12, height: square ? 8 : 2.5)
            } else {
                RoundedRectangle(cornerRadius: 2).fill(Hatch.paint(dark: colorScheme == .dark)).frame(width: 12, height: 8)
            }
            Text(label)
        }
    }
}

struct SummaryTile {
    var title: String
    var value: Reading<String>
    var unit: String
    var detail: String
}

struct SummaryTiles: View {
    let tiles: [SummaryTile]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(tiles, id: \.title) { tile in
                VStack(alignment: .leading, spacing: 2) {
                    Text(tile.title).font(.system(size: 11)).foregroundStyle(.secondary)
                    switch tile.value {
                    case .value(let value):
                        (Text(value).font(.system(size: 19, weight: .semibold))
                            + Text(tile.unit).font(.system(size: 11.5, weight: .medium)).foregroundStyle(.secondary))
                            .monospacedDigit()
                            .lineLimit(1)
                    case .unavailable(let reason):
                        Text("—").font(.system(size: 19, weight: .semibold)).foregroundStyle(.tertiary).help(reason)
                    }
                    Text(tile.detail).font(.system(size: 10.5)).foregroundStyle(.tertiary).monospacedDigit().lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(EdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 10))
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator, lineWidth: 0.5))
                .accessibilityElement(children: .combine)
            }
        }
    }
}
