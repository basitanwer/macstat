import Darwin

public enum HardwareError: Error, Equatable, CustomStringConvertible {
    case kernelCall(String, kern_return_t)
    case sysctl(String)
    case ioReport(String)
    case smc(String)
    case command(String)

    public var description: String {
        switch self {
        case .kernelCall(let name, let code): "\(name) failed (\(code))"
        case .sysctl(let name): "sysctl \(name) unavailable"
        case .ioReport(let message): message
        case .smc(let message): message
        case .command(let message): message
        }
    }
}
