import Darwin

public enum HardwareError: Error, Equatable, CustomStringConvertible {
    case kernelCall(String, kern_return_t)
    case sysctl(String)

    public var description: String {
        switch self {
        case .kernelCall(let name, let code): "\(name) failed (\(code))"
        case .sysctl(let name): "sysctl \(name) unavailable"
        }
    }
}
