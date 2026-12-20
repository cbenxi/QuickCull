import SwiftUI
import Photos

struct DeleteReviewView: View {
    @State private var viewModel: DeleteReviewViewModel
    /// The photo shown in the full-size overlay. The grid stays mounted behind it, so its scroll
    /// position survives the trip into the overlay and back.
    @State private var zoomedAsset: PHAsset?
    @Environment(\.dismiss) private var dismiss

    /// The quota is passed in rather than constructed here on purpose: one instance is shared by
    /// both pages, so the allowance a sheet shows is the one the whole app is spending.
    init(session: CullSession, deleter: PhotoDeleting, quota: DeletionQuota) {
        _viewModel = State(initialValue: DeleteReviewViewModel(
            session: session,
            deleter: deleter,
            quota: quota
        ))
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
            .safeAreaInset(edge: .bottom) {
                if !session.deletedAssets.isEmpty {
                    deletionNotice
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("完成") { dismiss() }
                        .accessibilityIdentifier("deleteReview.done")
                }
                ToolbarItem(placement: .destructiveAction) {
                    if !session.deletedAssets.isEmpty {
                        Button("全部删除") {
                            Task { await viewModel.confirmDeletion() }
                        }
                        .foregroundStyle(.red)
                        .disabled(viewModel.isDeleting)
                        .accessibilityIdentifier("deleteReview.confirm")
                    }
                }
            }
            .overlay {
                if let asset = zoomedAsset {
                    DeleteReviewFullImage(
                        asset: asset,
                        onUnmark: {
                            // Unmarking is the whole point of looking closer, so it is allowed here.
                            // The photo leaves the list, so there is nothing left to zoom into.
                            viewModel.unmark(asset.localIdentifier)
                            zoomedAsset = nil
                        },
                        onClose: { zoomedAsset = nil }
                    )
                }
            }
            // `presenting:` hands the outcome to the action closure, so the button does not have to
            // read state that dismissing the alert may already have cleared.
            .alert(outcomeTitle, isPresented: outcomeBinding, presenting: viewModel.outcome) { outcome in
                Button("好") {
                    viewModel.clearOutcome()
                    if case .succeeded = outcome { dismiss() }
                }
                .accessibilityIdentifier("deleteReview.outcome.confirm")
            } message: { outcome in
                Text(message(for: outcome))
            }
        }
    }

    private var deleteGrid: some View {
        ScrollView {
            LazyVGrid(columns: [
                GridItem(.adaptive(minimum: 100), spacing: 2)
            ], spacing: 2) {
                ForEach(session.deletedAssets, id: \.localIdentifier) { asset in
                    DeleteReviewThumbnail(
                        asset: asset,
                        onUnmark: { viewModel.unmark(asset.localIdentifier) },
                        onZoom: { zoomedAsset = asset }
                    )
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

    /// Pinned to the bottom rather than trailing the scrolling content: a user who taps "全部删除"
    /// from the top of a long list would never scroll far enough to see it otherwise.
    ///
    /// The remaining allowance sits here for the same reason. PRD section 16.8 requires it to be
    /// visible the whole time the user is marking photos — telling someone their limit only once
    /// they confirm, after they have worked through hundreds of photos and the progress is already
    /// saved, reads as holding their work hostage.
    private var deletionNotice: some View {
        VStack(spacing: 4) {
            Text("照片将移至系统「最近删除」，30 天内可恢复。删除后无法再通过 App 内的撤销恢复。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("deleteReview.notice")

            Text(viewModel.quota.statusText)
                .font(.caption)
                .foregroundStyle(viewModel.quota.hasRemaining ? .secondary : .primary)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("deleteReview.quota")
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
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

    // MARK: - Deletion outcome

    private var outcomeBinding: Binding<Bool> {
        Binding(
            get: { viewModel.outcome != nil },
            set: { if !$0 { viewModel.clearOutcome() } }
        )
    }

    private var outcomeTitle: String {
        switch viewModel.outcome {
        case .succeeded: "删除完成"
        case .failed: "照片未删除"
        case nil: ""
        }
    }

    /// The failure wording has to cover the user cancelling the system prompt, which is a normal
    /// choice rather than a malfunction.
    private func message(for outcome: DeleteOutcome) -> String {
        switch outcome {
        case let .succeeded(count):
            "已删除 \(count) 张照片，它们已移至系统「最近删除」。"
        case .failed:
            "你取消了删除，或系统未能完成这次删除。照片仍保留在待删除列表中，可以重新尝试。"
        }
    }
}

private struct DeleteReviewThumbnail: View {
    let asset: PHAsset
    let onUnmark: () -> Void
    let onZoom: () -> Void
    @State private var image: UIImage?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button(action: onZoom) {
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
            }
            .buttonStyle(.plain)
            .accessibilityLabel("放大查看")
            .accessibilityIdentifier("deleteReview.thumbnail")

            Button {
                onUnmark()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.white)
                    .background(Circle().fill(.black.opacity(0.5)))
            }
            .buttonStyle(.plain)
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

/// Full-size view of one marked photo, so the final keep-or-delete call is not made from a 100pt
/// thumbnail. Covers the grid instead of pushing a screen, which keeps the grid's scroll position.
private struct DeleteReviewFullImage: View {
    let asset: PHAsset
    let onUnmark: () -> Void
    let onClose: () -> Void
    @State private var fullImage: UIImage?
    @State private var placeholder: UIImage?

    var body: some View {
        ZStack {
            // The identifier lives on the backdrop rather than the ZStack: identifying the whole
            // container turns it into one accessibility element and hides the buttons inside it.
            Color.black
                .ignoresSafeArea()
                .accessibilityIdentifier("deleteReview.fullImage")

            // The thumbnail stands in until the full image arrives, so there is never a blank frame.
            if let image = fullImage ?? placeholder {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .ignoresSafeArea()
            } else {
                ProgressView()
                    .tint(.white)
            }

            VStack {
                HStack {
                    Button {
                        onClose()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.title3)
                            .foregroundStyle(.white)
                            .padding(12)
                            .background(Circle().fill(.black.opacity(0.5)))
                    }
                    .accessibilityLabel("关闭大图")
                    .accessibilityIdentifier("deleteReview.fullImage.close")

                    Spacer()
                }
                Spacer()
                Button {
                    onUnmark()
                } label: {
                    Label("取消待删除", systemImage: "arrow.uturn.backward")
                        .font(.body.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .background(Capsule().fill(.black.opacity(0.6)))
                }
                .accessibilityIdentifier("deleteReview.fullImage.unmark")
                .padding(.bottom, 32)
            }
            .padding()
        }
        .onAppear {
            _ = ImageLoadingService.shared.requestImage(
                for: asset,
                targetSize: CGSize(width: 200, height: 200),
                contentMode: .aspectFill
            ) { loaded in
                placeholder = loaded
            }
            _ = ImageLoadingService.shared.requestFullImage(for: asset) { loaded in
                fullImage = loaded
            }
        }
    }
}
