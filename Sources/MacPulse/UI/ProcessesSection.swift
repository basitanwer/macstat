import MacPulseCore
import SwiftUI

/// Top five apps (each with the processes it's responsible for) or background services, by CPU, memory or power.
struct ProcessesSection: View {
    let processes: Reading<ProcessList>
    @State private var sort = Sort.cpu

    enum Sort: String, CaseIterable {
        case cpu = "CPU"
        case memory = "Memory"
        case power = "Power"
    }

    var body: some View {
        PopoverSection(title: "Top apps", trailing: nil, trailingView: picker) {
            switch processes {
            case .value(let list):
                let rows = rows(list)
                if rows.isEmpty {
                    Text("Nothing busy right now").font(.system(size: 12)).foregroundStyle(.tertiary)
                } else {
                    VStack(spacing: 4) {
                        ForEach(rows, id: \.pid) { process in
                            AppRow(pid: process.pid, name: process.name, processCount: process.processCount) {
                                Text(value(process)).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if list.hiddenCount > 0 {
                    Text("\(list.hiddenCount) system processes not shown (they need admin access)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
            case .unavailable(let reason):
                UnavailableValue(reason: reason)
            }
        }
    }

    private var picker: some View {
        Picker("Sort by", selection: $sort) {
            ForEach(Sort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.mini)
        .fixedSize()
        .focusable(false)
        .help(sort == .cpu ? "100% is one full core, as in Activity Monitor." : sort == .power ? "Estimated by macOS for each process." : "Memory footprint, as in Activity Monitor.")
    }

    private func rows(_ list: ProcessList) -> [ProcessUsage] {
        switch sort {
        case .cpu: list.byCPU
        case .memory: list.byMemory
        case .power: list.byPower
        }
    }

    private func value(_ process: ProcessUsage) -> String {
        switch sort {
        case .cpu: MetricFormat.processCPU(process.cpu)
        case .memory: MetricFormat.bytes(process.memoryBytes)
        case .power: MetricFormat.watts(process.watts)
        }
    }
}
