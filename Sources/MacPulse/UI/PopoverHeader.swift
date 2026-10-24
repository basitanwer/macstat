import MacPulseCore
import SwiftUI

struct PopoverHeader: View {
    let machine: MachineInfo
    let snapshot: SystemSnapshot?

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 1) {
                Text("MacPulse").font(.system(size: 13, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            Spacer()
            if let thermal = snapshot?.thermal {
                ThermalBadge(level: thermal)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    private var subtitle: String {
        var parts: [String] = []
        if let chip = machine.chipName {
            parts.append(chip.replacingOccurrences(of: "Apple ", with: ""))
        }
        if let memory = machine.physicalMemory {
            parts.append(MetricFormat.gigabytes(memory, decimals: 0))
        }
        if let uptime = snapshot?.uptime {
            parts.append("up \(MetricFormat.duration(uptime))")
        }
        return parts.joined(separator: " · ")
    }
}
