import SwiftUI

/// A small "Show …" / "Hide …" toggle with a rotating chevron.
struct DisclosureButton: View {
    @Binding var isExpanded: Bool
    let collapsedTitle: String
    let expandedTitle: String

    var body: some View {
        Button {
            isExpanded.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                Text(isExpanded ? expandedTitle : collapsedTitle)
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
    }
}
