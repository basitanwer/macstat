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

    public func map<T: Sendable>(_ transform: (Value) -> T) -> Reading<T> {
        switch self {
        case .value(let value): .value(transform(value))
        case .unavailable(let reason): .unavailable(reason: reason)
        }
    }

    public func flatMap<T: Sendable>(_ transform: (Value) -> Reading<T>) -> Reading<T> {
        switch self {
        case .value(let value): transform(value)
        case .unavailable(let reason): .unavailable(reason: reason)
        }
    }
}

extension Reading: Equatable where Value: Equatable {}
