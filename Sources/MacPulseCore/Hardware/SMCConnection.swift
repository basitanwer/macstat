import IOKit

/// A read-only connection to the AppleSMC user client (undocumented; works without admin rights).
public final class SMCConnection: SMCReading, @unchecked Sendable {
    // The connection handle is immutable after init; IOKit calls on it are thread-safe.
    private let connection: io_connect_t
    private static let structMethod: UInt32 = 2

    public init() throws {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != IO_OBJECT_NULL else { throw HardwareError.smc("AppleSMC service not found") }
        defer { IOObjectRelease(service) }

        var connection: io_connect_t = 0
        let result = IOServiceOpen(service, task_self_trap(), 0, &connection)
        guard result == KERN_SUCCESS else { throw HardwareError.kernelCall("IOServiceOpen(AppleSMC)", result) }
        self.connection = connection
    }

    deinit {
        IOServiceClose(connection)
    }

    public func keyCount() throws -> Int {
        let key: SMCKey = "#KEY"
        let bytes = try bytes(for: key, info: try info(for: key))
        guard bytes.count == 4 else { throw HardwareError.smc("#KEY has \(bytes.count) bytes") }
        return Int(bytes.reduce(UInt32(0)) { $0 << 8 | UInt32($1) })
    }

    public func key(at index: Int) throws -> SMCKey {
        try call(SMCRequest(command: .keyFromIndex, index: UInt32(index)), describing: "key #\(index)").key
    }

    public func info(for key: SMCKey) throws -> SMCKeyInfo {
        let reply = try call(SMCRequest(command: .keyInfo, key: key), describing: key.description)
        return SMCKeyInfo(size: reply.dataSize, type: reply.dataType)
    }

    public func bytes(for key: SMCKey, info: SMCKeyInfo) throws -> [UInt8] {
        let reply = try call(SMCRequest(command: .readBytes, key: key, dataSize: info.size), describing: key.description)
        return reply.bytes(count: Int(info.size))
    }

    private func call(_ request: SMCRequest, describing name: String) throws -> SMCRequest {
        var input = request.raw
        var output = [UInt8](repeating: 0, count: SMCRequest.size)
        var outputSize = SMCRequest.size
        let result = IOConnectCallStructMethod(connection, Self.structMethod, &input, input.count, &output, &outputSize)
        guard result == KERN_SUCCESS else { throw HardwareError.kernelCall("SMC read \(name)", result) }
        let reply = SMCRequest(raw: output)
        // The call can succeed while the SMC itself reports an error.
        guard reply.result == 0 else { throw HardwareError.smc("SMC key \(name) unavailable (\(reply.result))") }
        return reply
    }
}
