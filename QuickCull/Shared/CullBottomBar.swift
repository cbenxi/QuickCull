import SwiftUI

/// Bottom strip shared by the photo and video pages: tags for the current item, and the button
/// that opens the clean-up scope sheet.
///
/// There is no gesture hint line here any more. It went unread on the first photo — attention is
/// on the picture, not the caption — and then took up space forever once the swipes were learned.
/// `GestureHintOverlay` teaches them once instead (PRD section 16.1).
struct CullBottomBar: View {
    let identifier: String?
    let tagStore: TagStore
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
