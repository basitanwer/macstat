import Darwin

/// Reads exact 64-bit interface counters from the interface MIB (`net.link.generic.ifdata.<index>.general`).
///
/// `NET_RT_IFLIST2` and `getifaddrs` are not used: on macOS 27 they give unprivileged apps byte counts truncated
/// to 32 bits and rounded down to 1 KiB (see docs/feasibility.md).
public struct DarwinNetworkReader: NetworkReading {
    public init() {}

    public func counters(for interface: String) throws -> InterfaceCounters {
        let index = if_nametoindex(interface)
        guard index != 0 else { throw HardwareError.sysctl("interface \(interface) not found") }

        var mib: [Int32] = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA, Int32(index), IFDATA_GENERAL]
        var data = ifmibdata()
        var size = MemoryLayout<ifmibdata>.size
        guard sysctl(&mib, u_int(mib.count), &data, &size, nil, 0) == 0, size == MemoryLayout<ifmibdata>.size else {
            throw HardwareError.sysctl("net.link.generic.ifdata.\(index)")
        }
        return InterfaceCounters(
            name: interface, index: index,
            bytesIn: data.ifmd_data.ifi_ibytes, bytesOut: data.ifmd_data.ifi_obytes
        )
    }
}
