import AppKit
import MacPulseCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: MetricsStore?
    private var statusItem: StatusItemController?
    private var dashboard: DashboardWindowController?
    private var settingsWindow: SettingsWindowController?
    private let settings = AppSettings()
    private let notifier = AlertNotifier()
    private let launchAtLogin = LaunchAtLogin()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let machine = MachineInfo.current()
        let sampler = Sampler(
            reader: DarwinSystemReader(), energyReader: IOReportEnergyReader(),
            privilegedPower: PowermetricsMonitor(), openSMC: { try SMCConnection() },
            processReader: DarwinProcessReader(),
            networkReader: DarwinNetworkReader(), primaryInterface: PrimaryInterfaceMonitor(),
            networkConfiguration: DarwinNetworkConfigurationReader(), networkTraffic: NettopReader(),
            coreKinds: machine.coreKinds
        )
        let store = MetricsStore(
            machine: machine, sampler: sampler,
            publicAddressFetcher: PublicAddressFetcher(transport: URLSessionAddressTransport()),
            interval: .seconds(settings.refreshSeconds)
        )
        store.onAlert = { [notifier] in notifier.deliver($0) }
        observeChanges { [settings] in Self.apply(settings, to: store) }

        statusItem = StatusItemController(
            store: store, settings: settings,
            openDashboard: { [weak self] in self?.showDashboard(store: store) },
            openSettings: { [weak self] in self?.showSettings(coreKinds: machine.coreKinds) }
        )
        #if DEBUG
        if let statusItem {
            DebugCommands.install(
                statusItem: statusItem,
                showDashboard: { [weak self] page, range in
                    guard let self else { return }
                    let dashboard = self.dashboard ?? DashboardWindowController(store: store, settings: self.settings)
                    self.dashboard = dashboard
                    dashboard.show(page: page, range: range)
                },
                showSettings: { [weak self] tab in
                    self?.showSettings(coreKinds: machine.coreKinds)
                    self?.settingsWindow?.select(tab: tab)
                },
                closeWindows: { [weak self] in
                    self?.dashboard?.close()
                    self?.settingsWindow?.close()
                }
            )
        }
        #endif
        store.start()
        self.store = store
    }

    /// Windows are made on first use, so they cost nothing until opened.
    private func showDashboard(store: MetricsStore) {
        let dashboard = dashboard ?? DashboardWindowController(store: store, settings: settings)
        self.dashboard = dashboard
        dashboard.show()
    }

    /// Released when closed: three SwiftUI forms aren't worth keeping in memory between visits.
    private func showSettings(coreKinds: [CoreKind]) {
        let window = settingsWindow ?? SettingsWindowController(
            settings: settings, launchAtLogin: launchAtLogin, notifier: notifier, coreKinds: coreKinds,
            onClose: { [weak self] in self?.settingsWindow = nil }
        )
        settingsWindow = window
        window.show()
    }

    func applicationWillTerminate(_ notification: Notification) {
        store?.stop()
    }

    /// Copies the settings the sampling loop needs. Assigns only on change, since some setters do work.
    private static func apply(_ settings: AppSettings, to store: MetricsStore) {
        let interval = Duration.seconds(settings.refreshSeconds)
        if store.interval != interval { store.interval = interval }
        store.keepsHistoryWhileClosed = settings.keepsHistory
        store.backgroundDetail = settings.menuBar.sampleDetail
        store.alertSettings = settings.alerts
        store.units = settings.units
    }
}
