import AppKit
import MacPulseCore
import SwiftUI

/// Owns the menu bar item: left-click toggles the popover, right-click shows a small menu.
@MainActor
final class StatusItemController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private let store: MetricsStore
    private let settings: AppSettings
    private let openDashboard: () -> Void
    private let openSettings: () -> Void
    private let navigation = PopoverNavigation()
    /// What the current image was drawn from, so it's redrawn only when one of them changes.
    private var lastContent: MenuBarContent?
    private var lastPalette: MenuBarRenderer.Palette?
    private var lastScale: CGFloat?
    /// Shows the drawing. Swapping a layer's contents costs far less than setting `button.image`, which made
    /// AppKit re-snapshot the item every sample (0.17 % idle CPU instead of 0.42 %, M6).
    private let contentLayer = CALayer()
    /// The size of the blank image the button keeps, so AppKit sizes and pads the item as it would for the real one.
    private var placeholderSize: NSSize?
    private var appearanceObservation: NSKeyValueObservation?

    init(store: MetricsStore, settings: AppSettings, openDashboard: @escaping () -> Void, openSettings: @escaping () -> Void) {
        self.store = store
        self.settings = settings
        self.openDashboard = openDashboard
        self.openSettings = openSettings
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
        button.wantsLayer = true
        button.layer?.addSublayer(contentLayer)
        // The image bakes in colours for one appearance, so redraw when the menu bar turns light or dark.
        // `refresh` ignores appearance changes that leave the colours the same.
        appearanceObservation = button.observe(\.effectiveAppearance) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
    }

    /// The SwiftUI content exists only while the popover is open, so a hidden popover costs nothing.
    private func makePopoverContent() -> NSViewController {
        let actions = PopoverFooter.Actions(
            dashboard: { [weak self] in self?.closePopoverThen(self?.openDashboard) },
            settings: { [weak self] in self?.closePopoverThen(self?.openSettings) },
            quit: { NSApp.terminate(nil) }
        )
        let controller = NSHostingController(rootView: UnitsScope(settings: settings) {
            PopoverView(store: store, navigation: navigation, actions: actions)
        })
        controller.sizingOptions = .preferredContentSize
        return controller
    }

    private func refresh() {
        // Read the store first: this runs under observation tracking, which only re-arms for what was read.
        let content = MenuBarContent(store: store, options: settings.menuBar, units: settings.units)
        guard let button = statusItem.button else { return }
        let palette = palette(for: button.effectiveAppearance)
        let scale = button.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        guard content != lastContent || palette != lastPalette || scale != lastScale else { return }
        lastContent = content
        lastPalette = palette
        lastScale = scale
        show(MenuBarRenderer.bitmap(for: content, palette: palette, scale: scale), in: button, scale: scale)
        button.setAccessibilityLabel(content.accessibilityLabel)
    }

    /// Centred where the button would draw an image of that size; implicit animations off so samples don't cross-fade.
    private func show(_ image: NSImage, in button: NSStatusBarButton, scale: CGFloat) {
        if placeholderSize != image.size {
            button.image = NSImage(size: image.size)
            placeholderSize = image.size
            button.layoutSubtreeIfNeeded()
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let bounds = button.bounds
        contentLayer.frame = CGRect(x: ((bounds.width - image.size.width) / 2).rounded(),
                                    y: ((bounds.height - image.size.height) / 2).rounded(),
                                    width: image.size.width, height: image.size.height)
        contentLayer.contentsScale = scale
        contentLayer.contents = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        CATransaction.commit()
    }

    /// Colours resolved under the menu bar's appearance. Opaque, matching how macOS tints template images there.
    ///
    /// The menu bar is drawn in the vibrant appearance (Vibrant Dark), while the button itself reports the plain one
    /// (Dark Aqua), and AppKit switches between the two; system red differs slightly between them. Resolving both
    /// under the vibrant one keeps the colours the menu bar showed before and avoids redrawing on each switch.
    private func palette(for appearance: NSAppearance) -> MenuBarRenderer.Palette {
        let match = appearance.bestMatch(from: [.aqua, .darkAqua, .vibrantLight, .vibrantDark])
        let isDark = match == .darkAqua || match == .vibrantDark
        let menuBar = NSAppearance(named: isDark ? .vibrantDark : .vibrantLight) ?? appearance
        var palette = MenuBarRenderer.Palette(ink: .black, down: .systemRed)
        menuBar.performAsCurrentDrawingAppearance {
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
            openPopover(on: .system)
        }
    }

    func openPopover(on page: PopoverPage) {
        guard let button = statusItem.button else { return }
        navigation.page = page
        popover.appearance = settings.appearance.nsAppearance
        popover.contentViewController = makePopoverContent()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        // Since macOS 14 activation is only a request and is often declined for a menu bar app, so also
        // make the popover's own panel key: that's what lets Escape close it.
        NSApp.activate()
        popover.contentViewController?.view.window?.makeKey()
    }

    func closePopover() {
        popover.performClose(nil)
    }

    private func closePopoverThen(_ action: (() -> Void)?) {
        closePopover()
        action?()
    }

    private func showMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: "Dashboard…", action: #selector(showDashboard), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit MacPulse", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func showDashboard() { openDashboard() }
    @objc private func showSettings() { openSettings() }
}

extension StatusItemController: NSPopoverDelegate {
    func popoverDidClose(_ notification: Notification) {
        store.visibleDetail = []
        popover.contentViewController = nil
    }
}
