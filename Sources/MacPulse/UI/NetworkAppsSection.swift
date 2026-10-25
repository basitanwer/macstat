import MacPulseCore
import SwiftUI

/// Top five apps by download or upload, each with the processes it's responsible for.
struct NetworkAppsSection: View {
    @Environment(\.units) private var units
    let apps: Reading<NetworkAppList>
    @State private var sort = Sort.download

    enum Sort: String, CaseIterable {
        case download = "Download"
        case upload = "Upload"
    }

    var body: some View {
        PopoverSection(title: "Apps using the network", trailing: nil, trailingView: picker) {
            switch apps {
            case .value(let list):
                let rows = sort == .download ? list.byDownload : list.byUpload
                if rows.isEmpty {
                    Text("No traffic right now").font(.system(size: 12)).foregroundStyle(.tertiary)
                } else {
                    VStack(spacing: 4) {
                        ForEach(rows, id: \.pid) { app in
                            AppRow(pid: app.pid, name: app.name, processCount: app.processCount) { rates(app) }
                        }
                    }
                }
                Text("From nettop, grouped by app. Runs only while this page is showing.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            case .unavailable(let reason):
                Text("—").font(.system(size: 12)).foregroundStyle(.tertiary).help(reason)
            }
        }
    }

    /// The sorted direction first; the other one smaller beside it.
    private func rates(_ app: AppTraffic) -> some View {
        let download = Text("↓ ").foregroundStyle(.red) + Text(units.throughput(app.downloadBytesPerSecond)).foregroundStyle(.secondary)
        let upload = Text("↑ \(units.throughput(app.uploadBytesPerSecond))").foregroundStyle(.secondary)
        return HStack(spacing: 6) {
            if sort == .download {
                download
                upload.font(.system(size: 10.5)).foregroundStyle(.tertiary)
            } else {
                upload
                download.font(.system(size: 10.5))
            }
        }
    }

    private var picker: some View {
        Picker("Sort by", selection: $sort) {
            ForEach(Sort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.mini)
        .fixedSize()
        .focusable(false)
    }
}
