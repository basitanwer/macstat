import AppKit
import SwiftUI

/// An app or service with its icon, name and a trailing value.
struct AppRow<Value: View>: View {
    let pid: Int32
    let name: String
    let processCount: Int
    @ViewBuilder let value: Value

    var body: some View {
        // Only the five visible rows look up their app; NSRunningApplication returns nil for non-app processes.
        let app = NSRunningApplication(processIdentifier: pid)
        HStack(spacing: 8) {
            Group {
                if let icon = app?.icon {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "gearshape").resizable().scaledToFit().padding(1).foregroundStyle(.secondary)
                }
            }
            .frame(width: 16, height: 16)
            Text(app?.localizedName ?? name).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            value.monospacedDigit()
        }
        .font(.system(size: 12))
        .help(processCount == 1 ? "\(name) · pid \(pid)" : "\(name) and \(processCount - 1) helper processes")
        .accessibilityElement(children: .combine)
    }
}
