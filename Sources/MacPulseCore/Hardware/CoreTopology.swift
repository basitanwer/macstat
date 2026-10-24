import Foundation
import IOKit

/// Reads each logical CPU's cluster type ("E"/"P") from the IODeviceTree `cpus` node.
enum CoreTopology {
    static func detect(cpuCount: Int) -> [CoreKind] {
        kinds(from: deviceTreeEntries(), cpuCount: cpuCount)
    }

    /// Builds a per-index kind list. Any index without an entry is `.unknown`, so missing data is never guessed.
    static func kinds(from entries: [(logicalID: Int, clusterType: String)], cpuCount: Int) -> [CoreKind] {
        var kinds = [CoreKind](repeating: .unknown, count: cpuCount)
        for entry in entries where kinds.indices.contains(entry.logicalID) {
            switch entry.clusterType {
            case "P": kinds[entry.logicalID] = .performance
            case "E": kinds[entry.logicalID] = .efficiency
            default: break
            }
        }
        return kinds
    }

    private static func deviceTreeEntries() -> [(logicalID: Int, clusterType: String)] {
        let cpus = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus")
        guard cpus != MACH_PORT_NULL else { return [] }
        defer { IOObjectRelease(cpus) }

        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(cpus, kIODeviceTreePlane, &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }

        var entries: [(logicalID: Int, clusterType: String)] = []
        while case let child = IOIteratorNext(iterator), child != MACH_PORT_NULL {
            defer { IOObjectRelease(child) }
            guard let id = property(child, "logical-cpu-id").flatMap(integer),
                  let type = property(child, "cluster-type").flatMap(bytes).flatMap(cString) else { continue }
            entries.append((id, type))
        }
        return entries
    }

    private static func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    private static func bytes(_ value: Any) -> [UInt8]? {
        (value as? Data).map { [UInt8]($0) }
    }

    /// Device-tree integers arrive either as a CFNumber or as raw little-endian bytes.
    static func integer(_ value: Any) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        return bytes(value).flatMap(littleEndianInt)
    }

    static func littleEndianInt(_ bytes: [UInt8]) -> Int? {
        guard (1...8).contains(bytes.count) else { return nil }
        return bytes.reversed().reduce(0) { $0 << 8 | Int($1) }
    }

    static func cString(_ bytes: [UInt8]) -> String? {
        let text = String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        return text.isEmpty ? nil : text
    }
}
