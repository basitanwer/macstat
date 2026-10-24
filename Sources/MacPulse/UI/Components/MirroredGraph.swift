import MacPulseCore
import SwiftUI

/// Upload columns rising from a centre line and download columns hanging below it, newest on the right.
/// Each half scales to its own peak; a missing sample is an empty column.
struct MirroredGraph: View {
    let upload: [Double?]
    let download: [Double?]
    var capacity = 30

    var body: some View {
        Canvas { context, size in
            let mid = size.height / 2
            let half = mid - 0.5
            let step = size.width / CGFloat(capacity)
            func draw(_ fractions: [Double?], color: Color, upward: Bool) {
                let start = CGFloat(capacity - fractions.count) * step
                for (index, fraction) in fractions.enumerated() {
                    guard let fraction else { continue }
                    let height = max(0.5, half * fraction)
                    let rect = CGRect(x: start + CGFloat(index) * step, y: upward ? mid - height : mid,
                                      width: max(0.5, step - 0.5), height: height)
                    context.fill(Path(rect), with: .color(color))
                }
            }
            draw(ThroughputScale.fractions(upload), color: .primary, upward: true)
            draw(ThroughputScale.fractions(download), color: .red, upward: false)
            context.fill(Path(CGRect(x: 0, y: mid - 0.25, width: size.width, height: 0.5)), with: .color(.secondary.opacity(0.5)))
        }
    }
}
