import SwiftUI

/// Bottom strip shared by the photo and video pages: tags for the current item, a one-line gesture
/// hint, and the button that opens the clean-up scope sheet.
struct CullBottomBar: View {
    let identifier: String?
    let tagStore: TagStore
    /// Gesture hint line. nil hides it, for states with nothing to swipe.
    let hint: String?
    /// Name of the current clean-up scope, such as 所有照片 or an album title.
    let scopeTitle: String
    let onScopeTap: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            if let identifier {
                TagView(
                    tags: tagStore.tags(for: identifier),
                    onAddTag: { tagStore.add($0, to: identifier) },
                    onRemoveTag: { tagStore.remove($0, from: identifier) }
                )
                .id(identifier)
            }

            if let hint {
                Text(hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Button(action: onScopeTap) {
                Label(scopeTitle, systemImage: "rectangle.stack")
                    .font(.caption)
                    .lineLimit(1)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .accessibilityLabel("选择清理范围")
            .accessibilityValue(scopeTitle)
            .accessibilityIdentifier("bottom.scope")
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
    }
}
