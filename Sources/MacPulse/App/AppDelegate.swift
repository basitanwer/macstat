import AppKit
import MacPulseCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: MetricsStore?
    private var statusItem: StatusItemController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let machine = MachineInfo.current()
        let store = MetricsStore(machine: machine, sampler: Sampler(
            reader: DarwinSystemReader(), energyReader: IOReportEnergyReader(),
            privilegedPower: PowermetricsMonitor(), openSMC: { try SMCConnection() },
            processReader: DarwinProcessReader(), coreKinds: machine.coreKinds
        ))
        statusItem = StatusItemController(store: store)
        store.start()
        self.store = store
    }

    func applicationWillTerminate(_ notification: Notification) {
        store?.stop()
    }
}
