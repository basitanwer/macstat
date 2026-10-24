import MacPulseCore
import SwiftUI

struct PopoverView: View {
    let store: MetricsStore
    let onQuit: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PopoverHeader(machine: store.machine, snapshot: store.snapshot)
            Divider()
            CPUSection(
                cpu: store.snapshot?.cpu ?? .unavailable(reason: Self.collecting),
                history: store.cpuHistory.elements,
                loadAverage: store.snapshot?.loadAverage,
                machine: store.machine
            )
            Divider()
            MemorySection(memory: store.snapshot?.memory ?? .unavailable(reason: Self.collecting))
            Divider()
            PowerSection(power: store.snapshot?.power ?? .unavailable(Self.collecting))
            Divider()
            SensorsSection(sensors: store.snapshot?.sensors ?? .unavailable(Self.collecting))
            Divider()
            ProcessesSection(processes: store.snapshot?.processes ?? .unavailable(reason: Self.collecting))
            Divider()
            PopoverFooter(onQuit: onQuit)
        }
        .frame(width: 340)
    }

    private static let collecting = "Collecting first sample"
}
