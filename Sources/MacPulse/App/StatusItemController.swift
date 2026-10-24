import AppKit
import MacPulseCore
import SwiftUI

/// Owns the menu bar item: left-click toggles the popover, right-click shows a small menu.
@MainActor
final class StatusItemController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let store: MetricsStore
    private let navigation = PopoverNavigation()
    private var lastContent: MenuBarContent?
    private var appearanceObservation: NSKeyValueObservation?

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
        // The image bakes in colours for one appearance, so redraw when the menu bar turns light or dark.
        appearanceObservation = button.observe(\.effectiveAppearance) { [weak self] _, _ in
            MainActor.assumeIsolated {
                self?.lastContent = nil
                self?.refresh()
            }
        }
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
    }

    /// The SwiftUI content exists only while the popover is open, so a hidden popover costs nothing.
    private func makePopoverContent() -> NSViewController {
        let controller = NSHostingController(rootView: PopoverView(store: store, navigation: navigation, onQuit: { NSApp.terminate(nil) }))
        controller.sizingOptions = .preferredContentSize
        return controller
    }

    private func refresh() {
        let content = MenuBarContent(store: store)
        guard content != lastContent, let button = statusItem.button else { return }
        lastContent = content
        button.image = MenuBarRenderer.image(for: content, palette: palette(for: button.effectiveAppearance))
        button.setAccessibilityLabel(content.accessibilityLabel)
    }

    /// Colours resolved under the menu bar's appearance. Opaque, matching how macOS tints template images there.
    private func palette(for appearance: NSAppearance) -> MenuBarRenderer.Palette {
        var palette = MenuBarRenderer.Palette(ink: .black, down: .systemRed)
        appearance.performAsCurrentDrawingAppearance {
            palette = MenuBarRenderer.Palette(
                ink: (NSColor.labelColor.usingColorSpace(.sRGB) ?? .black).withAlphaComponent(1),
                down: NSColor.systemRed.usingColorSpace(.sRGB) ?? .red
            )
        }
        return palette
    }

    @objc private func handleClick(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showMenu()
            return
        }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            // Always opens on System (owner's choice); the switch under the header shows Network.
            navigation.page = .system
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
        store.visibleDetail = []
        popover.contentViewController = nil
    }
}
