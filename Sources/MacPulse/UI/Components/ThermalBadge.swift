import MacPulseCore
import SwiftUI

/// Pill showing the official macOS thermal state.
struct ThermalBadge: View {
    let level: ThermalLevel

    var body: some View {
        HStack(spacing: 5) {
            Circle().frame(width: 6, height: 6)
            Text(label)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(color)
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background(color.opacity(0.16), in: Capsule())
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
        case .nominal: .green
        case .fair: .orange
        case .serious, .critical: .red
        }
    }
}
