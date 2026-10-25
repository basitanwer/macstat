import MacPulseCore
import SwiftUI

/// Pill showing the official macOS thermal state.
struct ThermalBadge: View {
    let level: ThermalLevel

    var body: some View {
        // The dot and tint carry the state; coloured text was unreadable over the translucent popover.
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label).foregroundStyle(.primary)
        }
        .font(.system(size: 11, weight: .semibold))
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background(color.opacity(0.22), in: Capsule())
        .help("macOS thermal state")
        .accessibilityLabel("Thermal state \(label)")
    }

    private var label: String {
        switch level {
        case .nominal: "Nominal"
        case .fair: "Fair"
        case .serious: "Serious"
        case .critical: "Critical"
        }
    }

    private var color: Color {
        switch level {
        case .nominal: .statusGreen
        case .fair: .statusOrange
        case .serious, .critical: .red
        }
    }
}
