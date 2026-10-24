import SwiftUI

/// Placeholder for a missing reading; the reason appears on hover.
struct UnavailableValue: View {
    let reason: String

    var body: some View {
        Text("—")
            .font(.system(size: 28, weight: .semibold))
            .foregroundStyle(.tertiary)
            .help(reason)
            .accessibilityLabel("Unavailable: \(reason)")
    }
}
