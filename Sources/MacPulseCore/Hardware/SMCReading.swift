public struct SMCKeyInfo: Sendable, Equatable {
    public var size: UInt32
    public var type: SMCKey

    public init(size: UInt32, type: SMCKey) {
        self.size = size
        self.type = type
    }
}

/// Read-only access to the System Management Controller. There is deliberately no write operation.
public protocol SMCReading: Sendable {
    func keyCount() throws -> Int
    func key(at index: Int) throws -> SMCKey
    func info(for key: SMCKey) throws -> SMCKeyInfo
    func bytes(for key: SMCKey, info: SMCKeyInfo) throws -> [UInt8]
}
