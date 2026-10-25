import AppKit
import MacPulseCore
import SwiftUI

/// Rates and graph for the primary interface, its details, every address (click to copy) and the other interfaces.
struct NetworkSection: View {
    @Environment(\.units) private var units
    let throughput: Reading<NetworkThroughput>
    let uploadHistory: [Double?]
    let downloadHistory: [Double?]
    /// Samples in a full minute of history.
    let capacity: Int
    let details: Reading<NetworkDetails>
    let publicAddresses: PublicAddresses?
    @State private var showsInterfaces = false
    @State private var copied: String?

    private var primary: NetworkInterface? { details.value?.interfaces.first(where: \.isPrimary) }
    private var others: [NetworkInterface] { details.value?.interfaces.filter { !$0.isPrimary } ?? [] }

    var body: some View {
        PopoverSection(title: "Network", trailing: primary.map { "\($0.displayName) · \($0.name)" } ?? (details.value == nil ? nil : "offline")) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    RateLine(arrow: "↑", arrowColor: .primary, value: throughput.map(\.uploadBytesPerSecond))
                    RateLine(arrow: "↓", arrowColor: .red, value: throughput.map(\.downloadBytesPerSecond))
                }
                .fixedSize()
                MirroredGraph(upload: uploadHistory, download: downloadHistory, capacity: capacity)
                    .frame(height: 44)
                    .accessibilityLabel("Upload and download, last minute")
            }
            HStack {
                Text("↑ upload · ↓ download · 60 s")
                Spacer()
                if let peak = downloadHistory.compactMap({ $0 }).max() {
                    Text("peak ↓ \(units.throughput(peak))")
                }
            }
            .font(.system(size: 10))
            .foregroundStyle(.tertiary)
            .monospacedDigit()

            switch details {
            case .value(let details):
                InterfaceCard(interface: primary, wifi: details.wifi)
                addresses(details)
                if !others.isEmpty {
                    DisclosureButton(isExpanded: $showsInterfaces, collapsedTitle: "Show interfaces (\(others.count))", expandedTitle: "Hide interfaces")
                    if showsInterfaces {
                        ForEach(others, id: \.name) { OtherInterfaceCard(interface: $0) }
                    }
                }
            case .unavailable(let reason):
                Text("—").foregroundStyle(.tertiary).help(reason)
            }
        }
    }

    @ViewBuilder
    private func addresses(_ details: NetworkDetails) -> some View {
        VStack(spacing: 1) {
            if let primary {
                ForEach(primary.ipv4, id: \.self) { addressRow("Local IPv4", .value($0)) }
                ForEach(primary.ipv6, id: \.self) { addressRow("Local IPv6", .value($0)) }
            }
            if let router = details.router {
                addressRow("Router", .value(router))
            }
            ForEach(details.dnsServers, id: \.self) { addressRow("DNS", .value($0)) }
            addressRow("Public IPv4", publicAddresses?.ipv4 ?? .unavailable(reason: "Looking up…"))
            addressRow("Public IPv6", publicAddresses?.ipv6 ?? .unavailable(reason: "Looking up…"))
        }
    }

    private func addressRow(_ label: String, _ address: Reading<String>) -> some View {
        AddressRow(label: label, address: address, isCopied: address.value != nil && copied == address.value) { value in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(value, forType: .string)
            copied = value
            Task {
                try? await Task.sleep(for: .seconds(1.2))
                if copied == value { copied = nil }
            }
        }
    }
}

private struct RateLine: View {
    @Environment(\.units) private var units
    let arrow: String
    let arrowColor: Color
    let value: Reading<Double>

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(arrow).font(.system(size: 12, weight: .semibold)).foregroundStyle(arrowColor)
            switch value {
            case .value(let bytesPerSecond):
                let parts = units.throughput(bytesPerSecond).split(separator: " ", maxSplits: 1)
                Text(parts.first ?? "").font(.system(size: 19, weight: .semibold))
                Text(parts.count > 1 ? parts[1] : "").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            case .unavailable(let reason):
                Text("—").font(.system(size: 19, weight: .semibold)).foregroundStyle(.tertiary).help(reason)
            }
        }
        .monospacedDigit()
    }
}

/// The primary interface. Wi-Fi shows its link details; anything else just its kind.
private struct InterfaceCard: View {
    let interface: NetworkInterface?
    let wifi: Reading<WiFiDetails>?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(interface?.displayName ?? "Not connected").font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(interface.map { "\($0.name) · primary" } ?? "no network").font(.system(size: 10.5)).foregroundStyle(.secondary)
            }
            if interface?.kind == .wifi, let wifi {
                switch wifi {
                case .value(let wifi):
                    DetailGrid(rows: [
                        ("Standard", [wifi.standard, wifi.band, "ch \(wifi.channel)", wifi.width].compactMap { $0 }.joined(separator: " · ")),
                        ("Signal", "\(wifi.signal) dBm · noise \(wifi.noise) dBm"),
                        ("Rate", "\(Int(wifi.transmitRateMbps.rounded())) Mbps"),
                        ("Security", wifi.security ?? "—"),
                    ], signalBars: SignalBars.count(for: wifi.signal))
                case .unavailable(let reason):
                    Text(reason).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct OtherInterfaceCard: View {
    @Environment(\.units) private var units
    let interface: NetworkInterface

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(interface.displayName).font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(interface.name).font(.system(size: 10.5)).foregroundStyle(.secondary)
            }
            DetailGrid(rows: interface.ipv4.map { ("IPv4", $0) } + interface.ipv6.map { ("IPv6", $0) } + [("Traffic", traffic)])
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }

    private var traffic: String {
        guard let rate = interface.throughput.value else { return "—" }
        return "↑ \(units.throughput(rate.uploadBytesPerSecond)) · ↓ \(units.throughput(rate.downloadBytesPerSecond))"
    }
}

private struct DetailGrid: View {
    let rows: [(String, String)]
    var signalBars: Int?

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 1) {
            ForEach(rows.indices, id: \.self) { index in
                GridRow {
                    Text(rows[index].0).foregroundStyle(.secondary).frame(width: 66, alignment: .leading)
                    HStack(spacing: 4) {
                        if rows[index].0 == "Signal", let signalBars {
                            SignalBars(filled: signalBars)
                        }
                        Text(rows[index].1).textSelection(.enabled)
                    }
                }
            }
        }
        .font(.system(size: 11))
        .monospacedDigit()
    }
}

/// Four bars like the Wi-Fi menu, from the signal strength in dBm.
private struct SignalBars: View {
    let filled: Int

    static func count(for dBm: Int) -> Int {
        if dBm >= -55 { return 4 }
        if dBm >= -67 { return 3 }
        if dBm >= -75 { return 2 }
        return 1
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 1.5) {
            ForEach(0..<4, id: \.self) { bar in
                RoundedRectangle(cornerRadius: 0.5)
                    .fill(bar < filled ? Color.primary : Color.secondary.opacity(0.3))
                    .frame(width: 2.5, height: CGFloat(3 + bar * 2))
            }
        }
        .accessibilityHidden(true)
    }
}

/// One address; clicking copies it and the hint briefly says "Copied". Missing ones show "—" with the reason.
private struct AddressRow: View {
    let label: String
    let address: Reading<String>
    let isCopied: Bool
    let copy: (String) -> Void

    var body: some View {
        switch address {
        case .value(let value):
            Button {
                copy(value)
            } label: {
                row(Text(value).font(.system(size: 11, design: .monospaced)), hint: isCopied ? "Copied" : "Copy")
            }
            .buttonStyle(.plain)
            .focusable(false)
            .help("Click to copy")
        case .unavailable(let reason):
            row(Text("—").foregroundStyle(.tertiary), hint: "")
                .help(reason)
                .accessibilityLabel("\(label): unavailable, \(reason)")
        }
    }

    private func row(_ value: Text, hint: String) -> some View {
        HStack(spacing: 8) {
            Text(label).foregroundStyle(.secondary).frame(width: 74, alignment: .leading)
            value.lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            Text(hint)
                .font(.system(size: 10, weight: isCopied ? .semibold : .regular))
                .foregroundStyle(isCopied ? AnyShapeStyle(Color.statusGreen) : AnyShapeStyle(.tertiary))
        }
        .font(.system(size: 12))
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}
