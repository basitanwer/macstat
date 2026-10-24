import MacPulseCore
import SwiftUI

/// Chip, GPU and fan tiles, with an expandable list of individual sensor readings.
struct SensorsSection: View {
    let sensors: SensorReadings
    @State private var showsSensors = false

    private let columns = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]

    var body: some View {
        PopoverSection(title: "Temperature & fans", trailing: nil) {
            LazyVGrid(columns: columns, spacing: 6) {
                ChipTile(chip: sensors.chip, performanceCores: sensors.cpu)
                GPUTile(reading: sensors.gpu)
                switch sensors.fans {
                case .value(let fans):
                    ForEach(fans, id: \.index) { FanTile(fan: $0) }
                case .unavailable(let reason):
                    Tile(title: "Fans", value: Text("—").foregroundStyle(.tertiary), detail: nil).help(reason)
                }
            }
            if !sensors.groups.isEmpty {
                DisclosureButton(isExpanded: $showsSensors)
                if showsSensors {
                    SensorList(groups: sensors.groups)
                }
            }
        }
    }
}

private struct ChipTile: View {
    let chip: Reading<TemperatureSummary>
    let performanceCores: Reading<TemperatureSummary>

    var body: some View {
        switch chip {
        case .value(let summary):
            Tile(
                title: "Chip",
                value: Text(MetricFormat.celsius(summary.average)).foregroundStyle(TemperatureLevel(celsius: summary.average).color)
                    + Text(" avg").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary),
                detail: performanceCoresNote
            )
            .help("Average of the GPU and other die sensors, which report all the time. Performance-core sensors are shown underneath. Orange from 60 °C, red from 70 °C.")
        case .unavailable(let reason):
            Tile(title: "Chip", value: Text("—").foregroundStyle(.tertiary), detail: nil).help(reason)
        }
    }

    private var performanceCoresNote: String {
        switch performanceCores {
        case .value(let summary):
            "P-cores avg \(MetricFormat.celsius(summary.average)) · max \(MetricFormat.celsius(summary.maximum))"
        case .unavailable(let reason):
            reason == SensorReadings.performanceCoresIdleReason ? "P-cores idle" : "P-cores —"
        }
    }
}

private struct GPUTile: View {
    let reading: Reading<TemperatureSummary>

    var body: some View {
        switch reading {
        case .value(let summary):
            Tile(
                title: "GPU",
                value: Text(MetricFormat.celsius(summary.average)).foregroundStyle(TemperatureLevel(celsius: summary.average).color)
                    + Text(" avg").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary),
                detail: "hottest \(MetricFormat.celsius(summary.maximum)) · \(summary.sensorCount) sensors"
            )
        case .unavailable(let reason):
            Tile(title: "GPU", value: Text("—").foregroundStyle(.tertiary), detail: nil).help(reason)
        }
    }
}

private struct FanTile: View {
    let fan: Fan

    var body: some View {
        Tile(
            title: "Fan \(fan.index + 1)",
            value: fan.isOff ? Text("Off").foregroundStyle(.secondary) : Text(MetricFormat.rpm(fan.rpm)),
            detail: range
        )
        .help(fan.isOff ? "Apple Silicon stops the fans completely at low load." : "")
    }

    private var range: String? {
        guard let minimum = fan.minimumRPM, let maximum = fan.maximumRPM else { return nil }
        return "\(MetricFormat.rpm(minimum).replacingOccurrences(of: " rpm", with: "")) – \(MetricFormat.rpm(maximum))"
    }
}

private struct DisclosureButton: View {
    @Binding var isExpanded: Bool

    var body: some View {
        Button {
            isExpanded.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                Text(isExpanded ? "Hide sensors" : "Show sensors")
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
    }
}

/// Every plausible reading, grouped. Key names are in tooltips; the values are what matter here.
private struct SensorList: View {
    let groups: [SensorGroupReading]

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(groups, id: \.group) { group in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(title(group.group)).foregroundStyle(.secondary)
                        Spacer()
                        Text(summary(group)).foregroundStyle(.tertiary).monospacedDigit()
                    }
                    .font(.system(size: 11))
                    .help(note(group.group))

                    if !group.values.isEmpty {
                        LazyVGrid(columns: columns, alignment: .leading, spacing: 2) {
                            ForEach(group.values, id: \.key) { value in
                                Text(MetricFormat.celsius(value.celsius))
                                    .font(.system(size: 11))
                                    .monospacedDigit()
                                    .foregroundStyle(TemperatureLevel(celsius: value.celsius).color)
                                    .help(value.key)
                            }
                        }
                    }
                }
            }
        }
        .padding(.top, 2)
    }

    private func title(_ group: SensorGroup) -> String {
        switch group {
        case .performanceCores: "Performance cores"
        case .otherDie: "Other die sensors"
        case .gpu: "GPU"
        }
    }

    private func summary(_ group: SensorGroupReading) -> String {
        guard let summary = group.summary else {
            return group.group == .performanceCores ? "idle, not reporting" : "not reporting"
        }
        return "\(summary.sensorCount) · max \(MetricFormat.celsius(summary.maximum)) · avg \(MetricFormat.celsius(summary.average))"
    }

    private func note(_ group: SensorGroup) -> String {
        switch group {
        case .performanceCores: "SMC Tp keys. They only report while the performance cores are busy."
        case .otherDie: "SMC Te keys. They report at idle and follow load; Apple doesn't document where they are."
        case .gpu: "SMC Tg keys."
        }
    }
}

private struct Tile: View {
    let title: String
    let value: Text
    let detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 10.5)).foregroundStyle(.secondary)
            value.font(.system(size: 15, weight: .semibold)).monospacedDigit()
            Text(detail ?? " ").font(.system(size: 10.5)).foregroundStyle(.tertiary).monospacedDigit().lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
    }
}

private extension TemperatureLevel {
    var color: Color {
        switch self {
        case .normal: .primary
        case .warm: .orange
        case .hot: .red
        }
    }
}
