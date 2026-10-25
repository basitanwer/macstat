import MacPulseCore
import SwiftUI

extension EnvironmentValues {
    /// The user's temperature and network-rate units.
    @Entry var units = DisplayUnits()
}

/// Passes the current units down and updates them when the user changes a setting.
struct UnitsScope<Content: View>: View {
    let settings: AppSettings
    @ViewBuilder let content: Content

    var body: some View {
        content.environment(\.units, settings.units)
    }
}
