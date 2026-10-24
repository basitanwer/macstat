import SwiftUI

struct BigValue: View {
    let value: String
    let unit: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 1) {
            Text(value).font(.system(size: 28, weight: .semibold))
            Text(unit).font(.system(size: 15, weight: .medium)).foregroundStyle(.secondary)
        }
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize()
    }
}
