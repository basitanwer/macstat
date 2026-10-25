import MacPulseCore
import SwiftUI

struct PopoverView: View {
    let store: MetricsStore
    @Bindable var navigation: PopoverNavigation
    let actions: PopoverFooter.Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PopoverHeader(machine: store.machine, snapshot: store.snapshot)
            Picker("Page", selection: $navigation.page) {
                ForEach(PopoverPage.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .focusable(false)
            .padding(.horizontal, 14)
            .padding(.bottom, 8)
            Divider()
            switch navigation.page {
            case .system: systemPage
            case .network: networkPage
            }
            Divider()
            PopoverFooter(actions: actions)
        }
        .frame(width: 340)
        // Only the visible page's costlier readings are sampled.
        .onChange(of: navigation.page, initial: true) { store.visibleDetail = navigation.page.detail }
    }

    @ViewBuilder private var systemPage: some View {
        CPUSection(
            cpu: store.snapshot?.cpu ?? .unavailable(reason: Self.collecting),
            history: store.cpuHistory.elements,
            capacity: store.cpuHistory.capacity,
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
    }

    @ViewBuilder private var networkPage: some View {
        NetworkSection(
            throughput: store.snapshot?.network ?? .unavailable(reason: Self.collecting),
            uploadHistory: store.uploadHistory.elements,
            downloadHistory: store.downloadHistory.elements,
            capacity: store.downloadHistory.capacity,
            details: store.snapshot?.networkDetails ?? .unavailable(reason: Self.collecting),
            publicAddresses: store.publicAddresses
        )
        Divider()
        NetworkAppsSection(apps: store.snapshot?.networkApps ?? .unavailable(reason: Self.collecting))
    }

    private static let collecting = "Collecting first sample"
}
