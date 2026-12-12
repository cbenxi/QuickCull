import SwiftUI

/// Tag chips for the current photo or video, with an inline field for adding a new tag.
struct TagView: View {
    let tags: [String]
    let onAddTag: (String) -> Void
    let onRemoveTag: (String) -> Void

    @State private var newTagText = ""
    @State private var isAddingTag = false
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(tags, id: \.self) { tag in
                    tagChip(tag)
                }

                if isAddingTag {
                    tagInput
                } else {
                    addButton
                }
            }
            .padding(.horizontal)
        }
    }

    private func tagChip(_ tag: String) -> some View {
        HStack(spacing: 4) {
            Text(tag)
                .font(.caption)
                .accessibilityIdentifier("tag.chip")

            Button {
                onRemoveTag(tag)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.caption2)
            }
            .accessibilityLabel("删除标签 \(tag)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.blue.opacity(0.15), in: Capsule())
        .foregroundStyle(.blue)
    }

    private var tagInput: some View {
        HStack(spacing: 4) {
            TextField("标签名", text: $newTagText)
                .font(.caption)
                .textFieldStyle(.plain)
                .frame(width: 90)
                .focused($isFieldFocused)
                .submitLabel(.done)
                .onSubmit {
                    addTag()
                }
                .accessibilityIdentifier("tag.field")

            Button {
                addTag()
            } label: {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption)
            }
            .accessibilityLabel("确定")
            .accessibilityIdentifier("tag.submit")

            Button {
                cancelAdding()
            } label: {
                Image(systemName: "xmark.circle")
                    .font(.caption)
            }
            .accessibilityLabel("取消")
            .accessibilityIdentifier("tag.cancel")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.gray.opacity(0.15), in: Capsule())
    }

    private var addButton: some View {
        Button {
            isAddingTag = true
            isFieldFocused = true
        } label: {
            Label("添加标签", systemImage: "plus")
                .font(.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.gray.opacity(0.15), in: Capsule())
        }
        .accessibilityIdentifier("tag.add")
    }

    private func addTag() {
        let trimmed = newTagText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            cancelAdding()
            return
        }
        onAddTag(trimmed)
        cancelAdding()
    }

    private func cancelAdding() {
        newTagText = ""
        isAddingTag = false
        isFieldFocused = false
    }
}
