import SwiftUI

struct TagView: View {
    let tags: [String]
    let onAddTag: (String) -> Void
    let onRemoveTag: (String) -> Void

    @State private var newTagText = ""
    @State private var isAddingTag = false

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

            Button {
                onRemoveTag(tag)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.caption2)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.blue.opacity(0.15), in: Capsule())
        .foregroundStyle(.blue)
    }

    private var tagInput: some View {
        HStack(spacing: 4) {
            TextField("Tag", text: $newTagText)
                .font(.caption)
                .textFieldStyle(.plain)
                .frame(width: 80)
                .onSubmit {
                    addTag()
                }

            Button {
                addTag()
            } label: {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption)
            }

            Button {
                isAddingTag = false
                newTagText = ""
            } label: {
                Image(systemName: "xmark.circle")
                    .font(.caption)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.gray.opacity(0.15), in: Capsule())
    }

    private var addButton: some View {
        Button {
            isAddingTag = true
        } label: {
            Label("Tag", systemImage: "plus.circle")
                .font(.caption)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.gray.opacity(0.15), in: Capsule())
        }
    }

    private func addTag() {
        let trimmed = newTagText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        onAddTag(trimmed)
        newTagText = ""
        isAddingTag = false
    }
}
