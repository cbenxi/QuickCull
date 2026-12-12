import SwiftUI
import Photos

struct DeleteReviewView: View {
    @State private var viewModel: DeleteReviewViewModel
    @Environment(\.dismiss) private var dismiss

    init(session: CullSession) {
        self.init(session: session, deleter: SystemPhotoDeleter())
    }

    init(session: CullSession, deleter: PhotoDeleting) {
        _viewModel = State(initialValue: DeleteReviewViewModel(session: session, deleter: deleter))
    }

    private var session: CullSession { viewModel.session }

    var body: some View {
        NavigationStack {
            Group {
                if session.deletedAssets.isEmpty {
                    emptyState
                } else {
                    deleteGrid
                }
            }
            .navigationTitle("待删除照片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                        .accessibilityIdentifier("deleteReview.done")
                }
                ToolbarItem(placement: .destructiveAction) {
                    if !session.deletedAssets.isEmpty {
                        Button("全部删除") {
                            Task {
                                if await viewModel.confirmDeletion() {
                                    dismiss()
                                }
                            }
                        }
                        .foregroundStyle(.red)
                        .disabled(viewModel.isDeleting)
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
                        viewModel.unmark(asset.localIdentifier)
                    }
                }
            }
            .padding(2)

            Text("\(session.deleteCount) 张照片待删除")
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
            Text("没有待删除的照片")
                .font(.title3)
            Text("你还没有标记任何待删除的照片。")
                .font(.body)
                .foregroundStyle(.secondary)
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
            .accessibilityLabel("取消待删除")
            .padding(4)
        }
        .onAppear {
            _ = ImageLoadingService.shared.requestImage(
                for: asset,
                targetSize: CGSize(width: 200, height: 200),
                contentMode: .aspectFill
            ) { loaded in
                image = loaded
            }
        }
    }
}
