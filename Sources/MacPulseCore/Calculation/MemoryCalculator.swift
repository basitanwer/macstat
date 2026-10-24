public enum MemoryCalculator {
    /// Activity Monitor's breakdown: app = anonymous minus purgeable, cached = file-backed plus purgeable.
    public static func usage(from counters: MemoryCounters) -> MemoryUsage {
        let page = counters.pageSize
        let purgeable = min(counters.purgeablePages, counters.internalPages)
        return MemoryUsage(
            total: counters.totalBytes,
            app: (counters.internalPages - purgeable) * page,
            wired: counters.wiredPages * page,
            compressed: counters.compressedPages * page,
            cached: (counters.externalPages + purgeable) * page,
            swapUsed: counters.swapUsedBytes,
            pressure: counters.pressure
        )
    }
}
