/// Decodes SMC values. `flt ` is little-endian on Apple Silicon; the integer and fixed-point types are big-endian.
enum SMCValueDecoder {
    static func decode(_ bytes: [UInt8], type: SMCKey) -> Double? {
        switch type.description {
        case "flt ":
            guard bytes.count == 4 else { return nil }
            let bits = bytes.reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
            let value = Double(Float(bitPattern: bits))
            return value.isFinite ? value : nil
        case "ui8 ", "ui16", "ui32":
            guard (1...4).contains(bytes.count) else { return nil }
            return Double(bigEndian(bytes))
        case "sp78":
            guard bytes.count == 2 else { return nil }
            return Double(Int16(bitPattern: UInt16(bigEndian(bytes)))) / 256
        case "fpe2":
            guard bytes.count == 2 else { return nil }
            return Double(bigEndian(bytes)) / 4
        default:
            return nil
        }
    }

    private static func bigEndian(_ bytes: [UInt8]) -> UInt32 {
        bytes.reduce(0) { $0 << 8 | UInt32($1) }
    }
}
