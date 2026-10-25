import AppKit
import MacPulseCore
import SwiftUI

/// The Dashboard window. Its content exists only while it's open, and while open it samples like the
/// popover's System page (power and sensors), so powermetrics runs.
@MainActor
final class DashboardWindowController: NSWindowController, NSWindowDelegate {
    private let store: MetricsStore
    private let settings: AppSettings

    init(store: MetricsStore, settings: AppSettings) {
        self.store = store
        self.settings = settings
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1_120, height: 820),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: true
        )
        window.title = "MacPulse Dashboard"
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        observeChanges { [weak window] in window?.appearance = settings.appearance.nsAppearance }
    }

    private static let frameName = "Dashboard"

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// `page` and `range` replace an open window's view; by default an open window is left as it is.
    func show(page: DashboardView.Page? = nil, range: HistoryRange = .hour) {
        guard let window else { return }
        if window.contentViewController == nil || page != nil {
            let controller = NSHostingController(rootView: UnitsScope(settings: settings) {
                DashboardView(store: store, page: page ?? .charts, range: range)
            })
            controller.sceneBridgingOptions = [.toolbars, .title]
            let replacing = window.contentViewController != nil
            let frame = window.frame
            window.contentViewController = controller
            if replacing {
                // A new content view resizes the window to its minimum; keep the size the user chose.
                window.setFrame(frame, display: true)
            } else {
                // Restore before turning autosave on, or the content's minimum size is saved over the user's frame.
                if !window.setFrameUsingName(Self.frameName) {
                    window.setContentSize(NSSize(width: 1_120, height: 820))
                    window.center()
                }
                window.setFrameAutosaveName(Self.frameName)
            }
        }
        store.dashboardDetail = [.power, .sensors]
        // An agent app has to ask to come forward; macOS 14 treats activation as a request.
        NSApp.activate()
        showWindow(nil)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        store.dashboardDetail = []
        window?.contentViewController = nil
    }
}
