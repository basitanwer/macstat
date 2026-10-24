/// A measurement that may be missing. The reason is shown to the user instead of a substitute value.
public enum Reading<Value: Sendable>: Sendable {
    case value(Value)
    case unavailable(reason: String)

    public var value: Value? {
        if case .value(let value) = self { return value }
        return nil
    }

    public var unavailableReason: String? {
        if case .unavailable(let reason) = self { return reason }
        return nil
    }
}

extension Reading: Equatable where Value: Equatable {}
