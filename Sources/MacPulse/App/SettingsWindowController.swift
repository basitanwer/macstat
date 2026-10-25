import AppKit
import MacPulseCore
import SwiftUI

/// The Settings window: General, Menu Bar and Alerts as toolbar tabs, like the system's own settings windows.
@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private let onClose: () -> Void

    init(settings: AppSettings, launchAtLogin: LaunchAtLogin, notifier: AlertNotifier, coreKinds: [CoreKind], onClose: @escaping () -> Void) {
        self.onClose = onClose
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        tabs.transitionOptions = [.allowUserInteraction]
        let pages: [(String, String, AnyView)] = [
            ("General", "gearshape", AnyView(GeneralSettingsView(settings: settings, launchAtLogin: launchAtLogin))),
            ("Menu Bar", "menubar.rectangle", AnyView(MenuBarSettingsView(settings: settings, coreKinds: coreKinds))),
            ("Alerts", "bell", AnyView(AlertSettingsView(settings: settings, notifier: notifier))),
        ]
        for (title, symbol, view) in pages {
            let controller = NSHostingController(rootView: view.frame(width: 620).fixedSize(horizontal: false, vertical: true))
            controller.sizingOptions = .preferredContentSize
            controller.title = title
            let item = NSTabViewItem(viewController: controller)
            item.label = title
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
            tabs.addTabViewItem(item)
        }
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        observeChanges { [weak window] in window?.appearance = settings.appearance.nsAppearance }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func select(tab index: Int) {
        guard let tabs = window?.contentViewController as? NSTabViewController, tabs.tabViewItems.indices.contains(index) else { return }
        tabs.selectedTabViewItemIndex = index
    }

    func windowWillClose(_ notification: Notification) {
        onClose()
    }

    func show() {
        if window?.isVisible != true {
            window?.center()
        }
        // An agent app has to ask to come forward; macOS 14 treats activation as a request.
        NSApp.activate()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }
}
