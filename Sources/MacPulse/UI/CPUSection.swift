import MacPulseCore
import SwiftUI

struct CPUSection: View {
    let cpu: Reading<CPULoad>
    let history: [Double]
    /// Samples in a full minute of history.
    let capacity: Int
    let loadAverage: LoadAverage?
    let machine: MachineInfo

    var body: some View {
        PopoverSection(title: "CPU", trailing: loadAverage.map { "load \(MetricFormat.loadAverage($0))" }) {
            switch cpu {
            case .value(let load):
                HStack(alignment: .bottom, spacing: 12) {
                    BigValue(value: "\(Int((load.total * 100).rounded()))", unit: "%")
                    Sparkline(values: history, maxValue: 1, capacity: capacity)
                        .frame(height: 36)
                        .accessibilityLabel("CPU history, last minute")
                }
                CoreBars(perCore: load.perCore, kinds: machine.coreKinds)
                MeterRow(label: "User", fraction: load.user, value: MetricFormat.percent(load.user))
                MeterRow(label: "System", fraction: load.system, value: MetricFormat.percent(load.system), opacity: 0.6)
            case .unavailable(let reason):
                UnavailableValue(reason: reason)
            }
        }
    }
}
