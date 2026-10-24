/// The 80-byte structure exchanged with the AppleSMC user client, built with explicit offsets
/// (verified against the C layout with `offsetof`) rather than relying on Swift struct layout.
struct SMCRequest {
    enum Command: UInt8 {
        case readBytes = 5
        case keyFromIndex = 8
        case keyInfo = 9
    }

    static let size = 80
    static let keyOffset = 0
    static let dataSizeOffset = 28
    static let dataTypeOffset = 32
    static let resultOffset = 40
    static let commandOffset = 42
    static let indexOffset = 44
    static let bytesOffset = 48
    static let maxBytes = 32

    private(set) var raw: [UInt8]

    init(command: Command, key: SMCKey = SMCKey(code: 0), dataSize: UInt32 = 0, index: UInt32 = 0) {
        raw = [UInt8](repeating: 0, count: Self.size)
        // Multi-byte fields are native (little-endian) integers, including the key's four-character code.
        write(key.code, at: Self.keyOffset)
        write(dataSize, at: Self.dataSizeOffset)
        write(index, at: Self.indexOffset)
        raw[Self.commandOffset] = command.rawValue
    }

    init(raw: [UInt8]) {
        self.raw = raw
    }

    var key: SMCKey { SMCKey(code: read(at: Self.keyOffset)) }
    var dataSize: UInt32 { read(at: Self.dataSizeOffset) }
    var dataType: SMCKey { SMCKey(code: read(at: Self.dataTypeOffset)) }
    /// Non-zero when the SMC rejected the request (132 means the key doesn't exist).
    var result: UInt8 { raw[Self.resultOffset] }

    func bytes(count: Int) -> [UInt8] {
        Array(raw[Self.bytesOffset..<Self.bytesOffset + min(max(count, 0), Self.maxBytes)])
    }

    private mutating func write(_ value: UInt32, at offset: Int) {
        for byte in 0..<4 {
            raw[offset + byte] = UInt8(truncatingIfNeeded: value >> (8 * byte))
        }
    }

    private func read(at offset: Int) -> UInt32 {
        (0..<4).reduce(0) { $0 | UInt32(raw[offset + $1]) << (8 * $1) }
    }
}
