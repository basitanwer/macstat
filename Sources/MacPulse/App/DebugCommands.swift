#if DEBUG
import AppKit
import MacPulseCore

/// Debug builds only: opens a window, tab or popover page on request, so UI checks can be screenshotted without
/// anyone clicking. Post the distributed notification `com.basitanwer.MacPulse.debug` with one of these objects:
/// `settings.0`–`settings.2`, `dashboard.charts.hour`, `dashboard.charts.day`, `dashboard.diagnostics`,
/// `popover.system`, `popover.network`, `close`.
@MainActor
enum DebugCommands {
    static func install(
        statusItem: StatusItemController, showDashboard: @escaping @MainActor @Sendable (DashboardView.Page, HistoryRange) -> Void,
        showSettings: @escaping @MainActor @Sendable (Int) -> Void, closeWindows: @escaping @MainActor @Sendable () -> Void
    ) {
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.basitanwer.MacPulse.debug"), object: nil, queue: .main
        ) { notification in
            let command = notification.object as? String ?? ""
            MainActor.assumeIsolated {
                let parts = command.split(separator: ".").map(String.init)
                switch parts.first {
                case "settings":
                    showSettings(parts.count > 1 ? Int(parts[1]) ?? 0 : 0)
                case "dashboard":
                    let page: DashboardView.Page = parts.count > 1 && parts[1] == "diagnostics" ? .diagnostics : .charts
                    showDashboard(page, parts.count > 2 && parts[2] == "day" ? .day : .hour)
                case "popover":
                    statusItem.openPopover(on: parts.count > 1 && parts[1] == "network" ? .network : .system)
                case "close":
                    statusItem.closePopover()
                    closeWindows()
                default:
                    break
                }
            }
        }
    }
}
#endif
