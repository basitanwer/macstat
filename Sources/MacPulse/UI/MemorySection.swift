import MacPulseCore
import SwiftUI

struct MemorySection: View {
    let memory: Reading<MemoryUsage>

    var body: some View {
        switch memory {
        case .value(let usage):
            PopoverSection(title: "Memory", trailing: nil, trailingView: PressureLabel(pressure: usage.pressure)) {
                BigValue(value: String(format: "%.1f", Double(usage.used) / 1_073_741_824),
                         unit: " / \(MetricFormat.gigabytes(usage.total, decimals: 0))")
                StackedBar(total: usage.total, segments: [
                    .init(bytes: usage.app, color: .accentColor),
                    .init(bytes: usage.wired, color: .orange),
                    .init(bytes: usage.compressed, color: .purple),
                ])
                .frame(height: 7)
                HStack(spacing: 12) {
                    LegendItem(color: .accentColor, text: "App \(MetricFormat.gigabytes(usage.app))")
                    LegendItem(color: .orange, text: "Wired \(MetricFormat.gigabytes(usage.wired))")
                    LegendItem(color: .purple, text: "Compressed \(MetricFormat.gigabytes(usage.compressed))")
                }
                Text("Swap \(MetricFormat.gigabytes(usage.swapUsed)) · Cached files \(MetricFormat.gigabytes(usage.cached))")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        case .unavailable(let reason):
            PopoverSection(title: "Memory", trailing: nil) {
                UnavailableValue(reason: reason)
            }
        }
    }
}

private struct PressureLabel: View {
    let pressure: MemoryPressure

    var body: some View {
        HStack(spacing: 3) {
            Text("pressure").foregroundStyle(.secondary)
            Text(label).fontWeight(.semibold).foregroundStyle(color)
        }
        .font(.system(size: 11))
    }

    private var label: String {
        switch pressure {
        case .normal: "normal"
        case .warning: "warning"
        case .critical: "critical"
        }
    }

    private var color: Color {
        switch pressure {
        case .normal: .statusGreen
        case .warning: .statusOrange
        case .critical: .red
        }
    }
}
