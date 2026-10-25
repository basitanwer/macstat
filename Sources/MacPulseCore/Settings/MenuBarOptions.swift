public enum CPUStyle: String, Sendable, CaseIterable {
    /// Per-core bars, performance and efficiency cores grouped.
    case bars
    case graph
    case number
    case hidden
}

public enum MemoryStyle: String, Sendable, CaseIterable {
    case pie
    case number
    case hidden
}

public enum NetworkStyle: String, Sendable, CaseIterable {
    case graphAndRates
    case graph
    case rates
    case hidden
}

/// Text readings after the graphs. Each one is read on every sample while it's on, even with the popover closed.
public struct MenuBarExtras: OptionSet, Sendable, Hashable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let chipTemperature = MenuBarExtras(rawValue: 1 << 0)
    public static let fanSpeed = MenuBarExtras(rawValue: 1 << 1)
    public static let chipPower = MenuBarExtras(rawValue: 1 << 2)
}

/// What the menu bar item shows. At least one of CPU, memory and network stays visible.
public struct MenuBarOptions: Sendable, Equatable {
    public var cpu: CPUStyle
    public var memory: MemoryStyle
    public var network: NetworkStyle
    public var extras: MenuBarExtras

    public init(cpu: CPUStyle = .bars, memory: MemoryStyle = .pie, network: NetworkStyle = .graphAndRates, extras: MenuBarExtras = []) {
        self.cpu = cpu
        self.memory = memory
        self.network = network
        self.extras = extras
    }

    var visibleParts: Int {
        [cpu != .hidden, memory != .hidden, network != .hidden].filter { $0 }.count
    }

    /// Hidden is offered for a part only while another part stays visible.
    public var canHideCPU: Bool { cpu == .hidden || visibleParts > 1 }
    public var canHideMemory: Bool { memory == .hidden || visibleParts > 1 }
    public var canHideNetwork: Bool { network == .hidden || visibleParts > 1 }

    /// Stored options that hide everything (edited by hand) fall back to showing CPU.
    public var normalised: MenuBarOptions {
        guard visibleParts == 0 else { return self }
        var options = self
        options.cpu = .bars
        return options
    }

    /// Readings the extras need on every sample.
    public var sampleDetail: SampleDetail {
        var detail: SampleDetail = []
        if !extras.isDisjoint(with: [.chipTemperature, .fanSpeed]) { detail.insert(.sensors) }
        if extras.contains(.chipPower) { detail.insert(.power) }
        return detail
    }
}
