/// A four-character SMC key or data type code, such as `F0Ac` or `flt `.
public struct SMCKey: Hashable, Sendable, CustomStringConvertible, ExpressibleByStringLiteral {
    public let code: UInt32

    public init(code: UInt32) {
        self.code = code
    }

    public init?(_ name: String) {
        let bytes = Array(name.utf8)
        guard bytes.count == 4, bytes.allSatisfy({ $0 >= 0x20 && $0 < 0x7f }) else { return nil }
        code = bytes.reduce(0) { $0 << 8 | UInt32($1) }
    }

    /// For compile-time constants only; an invalid literal is a programming error.
    public init(stringLiteral name: String) {
        guard let key = SMCKey(name) else { preconditionFailure("Invalid SMC key literal \(name)") }
        self = key
    }

    public var description: String {
        String(decoding: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: code >> $0) }, as: UTF8.self)
    }

    public func hasPrefix(_ prefix: String) -> Bool {
        description.hasPrefix(prefix)
    }
}
