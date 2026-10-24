import Darwin
import Foundation

/// Reads CPU, memory and thermal counters through public Mach, sysctl and Foundation APIs.
public struct DarwinSystemReader: SystemReading {
    private let host: mach_port_t

    public init() {
        host = mach_host_self()
    }

    public func cpuTicks() throws -> [CoreTicks] {
        var cpuCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        let result = host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &cpuCount, &info, &infoCount)
        guard result == KERN_SUCCESS, let info else {
            throw HardwareError.kernelCall("host_processor_info", result)
        }
        defer {
            let size = vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)
            vm_deallocate(task_self_trap(), vm_address_t(UInt(bitPattern: info)), size)
        }

        let stride = Int(CPU_STATE_MAX)
        return (0..<Int(cpuCount)).map { cpu in
            let base = cpu * stride
            func ticks(_ state: Int32) -> UInt32 { UInt32(bitPattern: info[base + Int(state)]) }
            return CoreTicks(
                user: ticks(CPU_STATE_USER),
                system: ticks(CPU_STATE_SYSTEM),
                idle: ticks(CPU_STATE_IDLE),
                nice: ticks(CPU_STATE_NICE)
            )
        }
    }

    public func memoryCounters() throws -> MemoryCounters {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { throw HardwareError.kernelCall("host_statistics64", result) }

        var pageSize: vm_size_t = 0
        let pageResult = host_page_size(host, &pageSize)
        guard pageResult == KERN_SUCCESS else { throw HardwareError.kernelCall("host_page_size", pageResult) }
        guard let total = Sysctl.value("hw.memsize", as: UInt64.self) else { throw HardwareError.sysctl("hw.memsize") }

        let swap = Sysctl.value("vm.swapusage", as: xsw_usage.self)
        let pressure = Sysctl.value("kern.memorystatus_vm_pressure_level", as: Int32.self) ?? 1

        return MemoryCounters(
            pageSize: UInt64(pageSize),
            internalPages: UInt64(stats.internal_page_count),
            purgeablePages: UInt64(stats.purgeable_count),
            externalPages: UInt64(stats.external_page_count),
            wiredPages: UInt64(stats.wire_count),
            compressedPages: UInt64(stats.compressor_page_count),
            totalBytes: total,
            swapUsedBytes: swap?.xsu_used ?? 0,
            pressure: MemoryPressure(kernelLevel: pressure)
        )
    }

    public func thermalLevel() -> ThermalLevel {
        ThermalLevel(ProcessInfo.processInfo.thermalState)
    }

    public func loadAverage() -> LoadAverage? {
        var values = [Double](repeating: 0, count: 3)
        guard getloadavg(&values, 3) == 3 else { return nil }
        return LoadAverage(one: values[0], five: values[1], fifteen: values[2])
    }

    public func uptime(now: Date) -> TimeInterval? {
        guard let boot = Sysctl.value("kern.boottime", as: timeval.self) else { return nil }
        let bootDate = Date(timeIntervalSince1970: TimeInterval(boot.tv_sec) + TimeInterval(boot.tv_usec) / 1_000_000)
        return max(0, now.timeIntervalSince(bootDate))
    }
}
