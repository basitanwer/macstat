import SwiftUI

struct PopoverFooter: View {
    let onQuit: () -> Void

    var body: some View {
        HStack {
            Spacer()
            Button("Quit", action: onQuit)
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .keyboardShortcut("q")
                .focusable(false)
        }
        .font(.system(size: 12))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}
