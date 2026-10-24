import Darwin

enum Sysctl {
    static func value<T: BitwiseCopyable>(_ name: String, as type: T.Type) -> T? {
        let expected = MemoryLayout<T>.size
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: expected, alignment: MemoryLayout<T>.alignment)
        defer { buffer.deallocate() }
        var size = expected
        guard sysctlbyname(name, buffer, &size, nil, 0) == 0, size == expected else { return nil }
        return buffer.load(as: T.self)
    }

    static func string(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(name, &bytes, &size, nil, 0) == 0 else { return nil }
        return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }
}
