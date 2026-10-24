import MacPulseCore
import SwiftUI

struct PowerSection: View {
    let power: ChipPower

    var body: some View {
        PopoverSection(title: "Power", trailing: power.total.map { "chip \(MetricFormat.watts($0))" }) {
            ForEach(Self.rows, id: \.component) { row in
                PowerRow(label: row.label, reading: power[row.component], source: power.sources[row.component])
            }
        }
    }

    private static let rows: [(component: PowerComponent, label: String)] = [
        (.cpu, "CPU"), (.gpu, "GPU"), (.memory, "Memory"), (.neuralEngine, "Neural Eng."),
    ]
}

private struct PowerRow: View {
    /// Bar scale. Chosen to fit this chip class's sustained power, not a measured maximum.
    private static let fullScaleWatts = 40.0

    let label: String
    let reading: Reading<Double>
    let source: PowerSource?

    var body: some View {
        switch reading {
        case .value(let watts):
            MeterRow(label: label, fraction: watts / Self.fullScaleWatts, value: MetricFormat.watts(watts))
                .help(sourceNote)
        case .unavailable(let reason):
            HStack(spacing: 8) {
                Text(label).foregroundStyle(.secondary).frame(width: 74, alignment: .leading)
                MeterBar(fraction: 0, tint: .clear).frame(height: 5)
                Text("—").foregroundStyle(.tertiary).frame(width: 52, alignment: .trailing)
            }
            .font(.system(size: 12))
            .help("\(reason) CPU power on macOS 27 needs the optional admin rule (docs/admin-power.md).")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(label) power unavailable: \(reason)")
        }
    }

    private var sourceNote: String {
        switch source {
        case .powermetrics: "From Apple's powermetrics, via the optional admin rule."
        case .ioReport, nil: "From IOReport energy counters, an undocumented macOS interface."
        }
    }
}
