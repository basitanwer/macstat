import MacPulseCore
import SwiftUI

/// One bar per core: performance cores first, then efficiency cores in a lighter tint.
struct CoreBars: View {
    let perCore: [Double]
    let kinds: [CoreKind]

    var body: some View {
        VStack(spacing: 3) {
            // One row so every bar gets the same width; a wider gap separates the clusters.
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(groups.enumerated()), id: \.element.kind) { index, group in
                    if index > 0 { Color.clear.frame(width: 5) }
                    ForEach(Array(group.loads.enumerated()), id: \.offset) { _, load in
                        bar(load, tint: group.kind == .efficiency ? Color.accentColor.opacity(0.5) : .accentColor)
                    }
                }
            }
            .frame(height: 22)

            HStack {
                ForEach(groups, id: \.kind) { group in
                    Text(caption(group))
                    if group.kind != groups.last?.kind { Spacer() }
                }
            }
            .font(.system(size: 10))
            .foregroundStyle(.tertiary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Per-core load")
        .accessibilityValue(groups.map { "\(caption($0)): \(MetricFormat.percent(average($0.loads)))" }.joined(separator: ", "))
    }

    private func bar(_ load: Double, tint: Color) -> some View {
        GeometryReader { geometry in
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 2).fill(.quaternary)
                RoundedRectangle(cornerRadius: 2).fill(tint)
                    .frame(height: max(2, geometry.size.height * min(max(load, 0), 1)))
            }
        }
    }

    private var groups: [CoreGroup] {
        CoreGroup.grouping(perCore, kinds: kinds)
    }

    private func caption(_ group: CoreGroup) -> String {
        switch group.kind {
        case .performance: "Performance cores · \(group.loads.count)"
        case .efficiency: "Efficiency · \(group.loads.count)"
        case .unknown: "Cores · \(group.loads.count)"
        }
    }

    private func average(_ loads: [Double]) -> Double {
        loads.isEmpty ? 0 : loads.reduce(0, +) / Double(loads.count)
    }
}
