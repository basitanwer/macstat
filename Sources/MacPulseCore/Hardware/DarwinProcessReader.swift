import Darwin

/// Reads per-process CPU time, memory footprint and energy with libproc. Works without admin rights
/// for the user's own processes; root-owned ones (WindowServer, launchd, …) are counted as hidden.
public struct DarwinProcessReader: ProcessReading {
    /// `ri_user_time`/`ri_system_time` are Mach ticks (125/3 ns each on Apple Silicon), not nanoseconds.
    private let nanosecondsPerTick: Double
    /// `responsibility_get_pid_responsible_for_pid`: undocumented, exported by libsystem. It's what attributes a
    /// browser's helpers to the browser and terminal commands to the terminal. Missing → each process stands alone.
    private let responsiblePid: (@convention(c) (pid_t) -> pid_t)?

    public init() {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        nanosecondsPerTick = timebase.denom == 0 ? 1 : Double(timebase.numer) / Double(timebase.denom)
        responsiblePid = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
            .map { unsafeBitCast($0, to: (@convention(c) (pid_t) -> pid_t).self) }
    }

    public func scan() -> ProcessScan {
        let estimate = proc_listallpids(nil, 0)
        guard estimate > 0 else { return ProcessScan(processes: [], hiddenCount: 0) }
        // Headroom for processes started between the two calls; the size argument is in bytes.
        var pids = [Int32](repeating: 0, count: Int(estimate) + 64)
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<Int32>.stride))

        var processes: [ProcessCounters] = []
        processes.reserveCapacity(Int(max(count, 0)))
        var hidden = 0
        for pid in pids.prefix(Int(max(count, 0))) where pid > 0 {
            var info = rusage_info_v6()
            let result = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) }
            }
            guard result == 0 else {
                // ESRCH means it exited after listing; only permission failures are hidden processes.
                if errno == EPERM { hidden += 1 }
                continue
            }
            let responsible = responsiblePid?(pid) ?? pid
            processes.append(ProcessCounters(
                pid: pid,
                startTime: info.ri_proc_start_abstime,
                responsiblePid: responsible > 0 ? responsible : pid,
                cpuNanoseconds: UInt64(Double(info.ri_user_time + info.ri_system_time) * nanosecondsPerTick),
                footprintBytes: info.ri_phys_footprint,
                energyNanojoules: info.ri_energy_nj
            ))
        }
        return ProcessScan(processes: processes, hiddenCount: hidden)
    }

    public func responsiblePid(of pid: Int32) -> Int32 {
        let responsible = responsiblePid?(pid) ?? pid
        return responsible > 0 ? responsible : pid
    }

    public func name(of pid: Int32) -> String? {
        var buffer = [CChar](repeating: 0, count: 64)
        guard proc_name(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        let name = Self.string(buffer)
        var path = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let executable = proc_pidpath(pid, &path, UInt32(path.count)) > 0 ? Self.string(path) : nil
        return Self.displayName(processName: name, executablePath: executable)
    }

    /// The kernel's process name is cut to 15–16 characters, but the executable's file name can be a
    /// version number (tools installed under `versions/2.1.310`). Use the path only to undo truncation.
    static func displayName(processName: String, executablePath: String?) -> String {
        guard processName.count >= 15,
              let file = executablePath?.split(separator: "/").last.map(String.init),
              file.hasPrefix(processName), file.count > processName.count else { return processName }
        return file
    }

    private static func string(_ buffer: [CChar]) -> String {
        String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }
}
