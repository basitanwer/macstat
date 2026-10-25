import MacPulseCore
import SwiftUI

/// The Dashboard window: history charts or the Diagnostics table.
struct DashboardView: View {
    enum Page: String, CaseIterable {
        case charts = "Charts"
        case diagnostics = "Diagnostics"
    }

    let store: MetricsStore
    @State private var page: Page
    @State private var range: HistoryRange
    @State private var hover: Date?
    /// Rebuilt only when the time crosses a chart bucket, not on every sample.
    @State private var tracks: DashboardTracks?
    @Environment(\.units) private var units

    init(store: MetricsStore, page: Page = .charts, range: HistoryRange = .hour) {
        self.store = store
        _page = State(initialValue: page)
        _range = State(initialValue: range)
    }

    /// Changes once per chart bucket (10 s in the 1-hour view, 1 minute in the 24-hour view).
    private struct RefreshKey: Equatable {
        var range: HistoryRange
        var slot: Int
    }

    var body: some View {
        // Read on every sample for the toolbar time; the charts follow the cached tracks.
        let now = store.snapshot?.date ?? .now
        ScrollView {
            Group {
                switch page {
                case .charts:
                    if let tracks {
                        DashboardChartsView(
                            tracks: tracks, range: range,
                            context: DashboardContext(snapshot: store.snapshot, machine: store.machine, interval: store.interval),
                            units: units, hover: $hover
                        )
                        .equatable()
                    }
                case .diagnostics:
                    DiagnosticsView(rows: diagnosticRows, date: now)
                        .frame(minHeight: 520)
                }
            }
            .padding(16)
        }
        .frame(minWidth: 900, minHeight: 600)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("View", selection: $page) {
                    ForEach(Page.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .focusable(false)
            }
            ToolbarItem(placement: .primaryAction) {
                if page == .charts {
                    Picker("Range", selection: $range) {
                        Text("1 hour").tag(HistoryRange.hour)
                        Text("24 hours").tag(HistoryRange.day)
                    }
                    .pickerStyle(.segmented)
                    .focusable(false)
                }
            }
        }
        // In the subtitle rather than the toolbar, where every item gets a button-like background.
        .navigationTitle("MacPulse Dashboard")
        .navigationSubtitle(page == .charts ? subtitle(now: now) : "")
        .task(id: refreshKey(now: now)) {
            tracks = DashboardTracks(history: store.history, range: range, now: now)
        }
        .onChange(of: range) { hover = nil }
        .onChange(of: page) { hover = nil }
    }

    private func subtitle(now: Date) -> String {
        hover.map { "at \($0.formatted(date: .omitted, time: .shortened))" } ?? "now \(now.formatted(date: .omitted, time: .shortened))"
    }

    private func refreshKey(now: Date) -> RefreshKey {
        let step = range == .hour ? 10.0 : 60.0
        return RefreshKey(range: range, slot: Int(now.timeIntervalSinceReferenceDate / step))
    }

    private var diagnosticRows: [DiagnosticRow] {
        guard let snapshot = store.snapshot else { return [] }
        return Diagnostics.rows(snapshot: snapshot, machine: store.machine, publicAddresses: store.publicAddresses, units: units)
    }
}
