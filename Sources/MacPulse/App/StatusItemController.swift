import AppKit
import MacPulseCore
import SwiftUI

/// Owns the menu bar item: left-click toggles the popover, right-click shows a small menu.
@MainActor
final class StatusItemController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let store: MetricsStore
    private var lastContent: MenuBarContent?

    init(store: MetricsStore) {
        self.store = store
        super.init()
        configurePopover()
        configureButton()
        observeChanges { [weak self] in self?.refresh() }
    }

    private func configureButton() {
        guard let button = statusItem.button else { return }
        button.imagePosition = .imageOnly
        button.target = self
        button.action = #selector(handleClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
    }

    /// The SwiftUI content exists only while the popover is open, so a hidden popover costs nothing.
    private func makePopoverContent() -> NSViewController {
        let controller = NSHostingController(rootView: PopoverView(store: store, onQuit: { NSApp.terminate(nil) }))
        controller.sizingOptions = .preferredContentSize
        return controller
    }

    private func refresh() {
        let content = MenuBarContent(snapshot: store.snapshot, coreKinds: store.machine.coreKinds)
        guard content != lastContent, let button = statusItem.button else { return }
        lastContent = content
        button.image = MenuBarRenderer.image(for: content)
        button.setAccessibilityLabel(content.accessibilityLabel)
    }

    @objc private func handleClick(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showMenu()
        } else if popover.isShown {
            popover.performClose(sender)
        } else {
            store.detailVisible = true
            popover.contentViewController = makePopoverContent()
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            // Since macOS 14 activation is only a request and is often declined for a menu bar app, so also
            // make the popover's own panel key: that's what lets Escape close it.
            NSApp.activate()
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func showMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: "Quit MacPulse", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }
}

extension StatusItemController: NSPopoverDelegate {
    func popoverDidClose(_ notification: Notification) {
        store.detailVisible = false
        popover.contentViewController = nil
    }
}
