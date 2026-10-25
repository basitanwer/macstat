import SwiftUI

struct PopoverFooter: View {
    struct Actions {
        var dashboard: () -> Void
        var settings: () -> Void
        var quit: () -> Void
    }

    let actions: Actions

    var body: some View {
        HStack(spacing: 14) {
            Button("Dashboard…", action: actions.dashboard)
            Button("Settings…", action: actions.settings)
                .keyboardShortcut(",")
            Spacer()
            Button("Quit", action: actions.quit)
                .keyboardShortcut("q")
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .focusable(false)
        .font(.system(size: 12))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}
