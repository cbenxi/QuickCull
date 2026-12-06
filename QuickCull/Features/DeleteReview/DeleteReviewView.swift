import SwiftUI
import Photos

struct DeleteReviewView: View {
    let session: CullSession
    @Environment(\.dismiss) private var dismiss
    @State private var isDeleting = false

    var body: some View {
        NavigationStack {
            Group {
                if session.deletedAssets.isEmpty {
                    emptyState
                } else {
                    deleteGrid
                }
            }
            .navigationTitle("Review Deletions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("deleteReview.done")
                }
                ToolbarItem(placement: .destructiveAction) {
                    if !session.deletedAssets.isEmpty {
                        Button("Delete All") {
                            deleteMarkedPhotos()
                        }
                        .foregroundStyle(.red)
                        .disabled(isDeleting)
                        .accessibilityIdentifier("deleteReview.confirm")
                    }
                }
            }
        }
    }

    private var deleteGrid: some View {
        ScrollView {
            LazyVGrid(columns: [
                GridItem(.adaptive(minimum: 100), spacing: 2)
            ], spacing: 2) {
                ForEach(session.deletedAssets, id: \.localIdentifier) { asset in
                    DeleteReviewThumbnail(asset: asset) {
                        session.setDecision(.undecided, for: asset)
                    }
                }
            }
            .padding(2)

            Text("\(session.deleteCount) photos marked for deletion")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding()
                .accessibilityIdentifier("deleteReview.count")
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 48))
                .foregroundStyle(.green)
            Text("No Photos to Delete")
                .font(.title3)
            Text("You haven't marked any photos for deletion yet.")
                .font(.body)
                .foregroundStyle(.secondary)
        }
    }

    private func deleteMarkedPhotos() {
        let assets = session.deletedAssets
        guard !assets.isEmpty else { return }

        isDeleting = true
        let assetArray = assets as [PHAsset]

        PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(assetArray as NSFastEnumeration)
        } completionHandler: { success, _ in
            DispatchQueue.main.async {
                isDeleting = false
                if success {
                    let ids = Set(assetArray.map(\.localIdentifier))
                    session.removeDeletedAssets(ids)
                    dismiss()
                }
            }
        }
    }
}

private struct DeleteReviewThumbnail: View {
    let asset: PHAsset
    let onUnmark: () -> Void
    @State private var image: UIImage?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 100, maxHeight: 100)
                    .clipped()
            } else {
                Rectangle()
                    .fill(Color(.systemGray5))
                    .frame(minHeight: 100)
            }

            Button {
                onUnmark()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.white)
                    .background(Circle().fill(.black.opacity(0.5)))
            }
            .padding(4)
        }
        .onAppear {
            ImageLoadingService.shared.requestImage(
                for: asset,
                targetSize: CGSize(width: 200, height: 200),
                contentMode: .aspectFill
            ) { loaded in
                image = loaded
            }
        }
    }
}
