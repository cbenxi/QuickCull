import SwiftUI

/// Bottom strip shared by the photo and video pages: tags for the current item and a one-line gesture hint.
struct CullBottomBar: View {
    let identifier: String?
    let tagStore: TagStore
    let hint: String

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

            Text(hint)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
    }
}
