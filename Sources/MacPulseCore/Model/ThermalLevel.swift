import Foundation

/// The official, coarse macOS thermal state.
public enum ThermalLevel: String, Sendable, Equatable, CaseIterable, Comparable {
    case nominal
    case fair
    case serious
    case critical

    public init(_ state: ProcessInfo.ThermalState) {
        switch state {
        case .nominal: self = .nominal
        case .fair: self = .fair
        case .serious: self = .serious
        case .critical: self = .critical
        // A future state is treated as elevated rather than reported as nominal.
        @unknown default: self = .serious
        }
    }
}

extension ThermalLevel {
    public static func < (lhs: ThermalLevel, rhs: ThermalLevel) -> Bool {
        allCases.firstIndex(of: lhs) ?? 0 < allCases.firstIndex(of: rhs) ?? 0
    }
}
