import SwiftUI

/// A titled block in the popover with an optional trailing note.
struct PopoverSection<Trailing: View, Content: View>: View {
    let title: String
    let trailing: Trailing
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(title.uppercased())
                    .font(.system(size: 11, weight: .semibold))
                    .kerning(0.6)
                    .foregroundStyle(.secondary)
                Spacer()
                trailing
            }
            content
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}

extension PopoverSection where Trailing == AnyView {
    init(title: String, trailing: String?, @ViewBuilder content: () -> Content) {
        self.title = title
        self.trailing = AnyView(
            trailing.map {
                Text($0).font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
            }
        )
        self.content = content()
    }
}

extension PopoverSection {
    init(title: String, trailing: String?, trailingView: Trailing, @ViewBuilder content: () -> Content) {
        self.title = title
        self.trailing = trailingView
        self.content = content()
    }
}
