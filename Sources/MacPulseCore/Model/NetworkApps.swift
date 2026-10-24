/// An app or service with the network traffic of every process it's responsible for.
public struct AppTraffic: Sendable, Equatable {
    /// The responsible process: the app itself, or the service.
    public var pid: Int32
    public var name: String
    public var processCount: Int
    public var downloadBytesPerSecond: Double
    public var uploadBytesPerSecond: Double

    public init(pid: Int32, name: String, processCount: Int, downloadBytesPerSecond: Double, uploadBytesPerSecond: Double) {
        self.pid = pid
        self.name = name
        self.processCount = processCount
        self.downloadBytesPerSecond = downloadBytesPerSecond
        self.uploadBytesPerSecond = uploadBytesPerSecond
    }
}

/// Top apps by download and by upload; apps with no traffic in that direction are left out.
public struct NetworkAppList: Sendable, Equatable {
    public var byDownload: [AppTraffic]
    public var byUpload: [AppTraffic]

    public init(byDownload: [AppTraffic], byUpload: [AppTraffic]) {
        self.byDownload = byDownload
        self.byUpload = byUpload
    }

    /// Adds up rates per responsible process. `responsible` maps a pid to its app's pid; `name` names that app.
    public static func ranking(
        _ rates: [ConnectionTrafficTracker.Rate], limit: Int = 5,
        responsible: (Int32) -> Int32, name: (Int32) -> String?
    ) -> NetworkAppList {
        var groups: [Int32: AppTraffic] = [:]
        for rate in rates {
            let owner = responsible(rate.pid)
            var group = groups[owner]
                ?? AppTraffic(pid: owner, name: "", processCount: 0, downloadBytesPerSecond: 0, uploadBytesPerSecond: 0)
            group.processCount += 1
            group.downloadBytesPerSecond += rate.downloadBytesPerSecond
            group.uploadBytesPerSecond += rate.uploadBytesPerSecond
            if owner == rate.pid { group.name = rate.name }
            groups[owner] = group
        }
        // Ties are broken by pid so the order doesn't shuffle between samples. Only the shown apps are named.
        func top(_ value: KeyPath<AppTraffic, Double>) -> [AppTraffic] {
            groups.values.filter { $0[keyPath: value] > 0 }
                .sorted { ($0[keyPath: value], $1.pid) > ($1[keyPath: value], $0.pid) }
                .prefix(limit)
                .map { group in
                    var group = group
                    group.name = name(group.pid) ?? (group.name.isEmpty ? "pid \(group.pid)" : group.name)
                    return group
                }
        }
        return NetworkAppList(byDownload: top(\.downloadBytesPerSecond), byUpload: top(\.uploadBytesPerSecond))
    }
}
