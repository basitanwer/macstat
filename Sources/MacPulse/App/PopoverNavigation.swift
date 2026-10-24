import MacPulseCore
import Observation

enum PopoverPage: String, CaseIterable {
    case system = "System"
    case network = "Network"

    /// The costlier readings this page shows; only these are sampled while it's open.
    var detail: SampleDetail {
        switch self {
        case .system: [.power, .sensors, .processes]
        case .network: .network
        }
    }
}

/// Which popover page is showing. The status item resets it to System on open; the page switch changes it.
@MainActor
@Observable
final class PopoverNavigation {
    var page = PopoverPage.system
}
