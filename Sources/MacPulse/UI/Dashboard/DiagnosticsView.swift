import AppKit
import MacPulseCore
import SwiftUI

/// Every reading with its value, source and how trustworthy that source is.
struct DiagnosticsView: View {
    let rows: [DiagnosticRow]
    let date: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Where each reading comes from, as of \(date.formatted(date: .omitted, time: .shortened)). \"—\" means unavailable; the Status column says why.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Copy as text") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(Diagnostics.text(rows, at: date), forType: .string)
                }
                .focusable(false)
            }
            Table(rows, columns: {
                TableColumn("Reading", value: \.name)
                    .width(min: 140, ideal: 170)
                TableColumn("Value") { row in
                    if let value = row.value.value {
                        Text(value).monospacedDigit()
                    } else {
                        Text("—").foregroundStyle(.tertiary).help(row.status)
                    }
                }
                .width(min: 90, ideal: 120)
                TableColumn("Source") { row in
                    Text(row.provenance.source).font(.system(size: 11, design: .monospaced)).help(row.provenance.source)
                }
                .width(min: 150, ideal: 220)
                TableColumn("Kind") { row in KindBadge(kind: row.provenance.kind) }
                    .width(min: 90, ideal: 100, max: 110)
                TableColumn("Detail") { row in Text(row.provenance.detail).foregroundStyle(.secondary).help(row.provenance.detail) }
                    .width(min: 120, ideal: 180)
                TableColumn("Status") { row in
                    Text(row.status).foregroundStyle(row.value.value == nil ? .secondary : .primary).help(row.status)
                }
                .width(min: 140, ideal: 220)
            })
            .tableStyle(.inset(alternatesRowBackgrounds: true))
        }
    }
}

private struct KindBadge: View {
    let kind: SourceKind

    var body: some View {
        Text(kind.rawValue)
            .font(.system(size: 10.5, weight: .semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .foregroundStyle(color)
            .background(color.opacity(0.14), in: Capsule())
            .help(explanation)
    }

    private var color: Color {
        switch kind {
        case .official: .statusGreen
        case .undocumented: .statusOrange
        case .derived: .secondary
        case .thirdParty: SeriesColor.neuralEngine
        }
    }

    private var explanation: String {
        switch kind {
        case .official: "A documented Apple API."
        case .undocumented: "Works today, but Apple doesn't document it, so a macOS update could change it."
        case .derived: "Calculated by MacPulse from other readings."
        case .thirdParty: "Fetched from an outside service."
        }
    }
}
