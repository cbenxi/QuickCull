import SwiftUI
import Photos
import PhotosUI

struct PhotoCardView: View {
    let asset: PHAsset
    let decision: CullDecision
    /// Whether the system photo library marks this photo as a favorite (PRD 5.5). Passed in
    /// rather than read from `asset`, so the badge follows the view model's observable state.
    let isFavorite: Bool
    /// Bumped each time the user adds a favorite, to play the heart animation. A count rather
    /// than the flag itself: the flag also changes when the library is re-read, which should not
    /// replay the animation.
    let favoriteAnimationTrigger: Int
    @State private var image: UIImage?
    @State private var livePhoto: PHLivePhoto?
    @State private var isPlayingLivePhoto = false
    @State private var requestID: PHImageRequestID?
    @State private var showFavoriteAnimation = false

    private var isLivePhoto: Bool {
        asset.mediaSubtypes.contains(.photoLive)
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                if isLivePhoto, let livePhoto {
                    LivePhotoView(livePhoto: livePhoto, isPlaying: $isPlayingLivePhoto)
                        .frame(maxWidth: geometry.size.width, maxHeight: geometry.size.height)
                        .onLongPressGesture(minimumDuration: .infinity, pressing: { pressing in
                            isPlayingLivePhoto = pressing
                        }, perform: {})
                } else if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: geometry.size.width, maxHeight: geometry.size.height)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                // Live Photo badge
                if isLivePhoto {
                    VStack {
                        HStack {
                            Label("实况", systemImage: "livephoto")
                                .font(.caption2.bold())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(.ultraThinMaterial, in: Capsule())
                            Spacer()
                        }
                        Spacer()
                    }
                    .padding(8)
                }

                // Decision and favorite badges. Independent of each other: a photo can be marked
                // for deletion and favorited at the same time (PRD 5.5).
                badgesOverlay

                // Favorite animation
                if showFavoriteAnimation {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 80))
                        .foregroundStyle(.pink)
                        .transition(.scale.combined(with: .opacity))
                        .accessibilityHidden(true)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
            .onAppear {
                loadContent(size: geometry.size)
            }
            .onChange(of: asset.localIdentifier) {
                livePhoto = nil
                image = nil
                loadContent(size: geometry.size)
            }
            .onChange(of: favoriteAnimationTrigger) {
                triggerFavoriteAnimation()
            }
            .onDisappear {
                cancelLoad()
            }
        }
    }

    @ViewBuilder
    private var badgesOverlay: some View {
        VStack {
            HStack(alignment: .top) {
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    if isFavorite {
                        overlayBadge(
                            systemName: "heart.circle.fill",
                            color: .pink,
                            label: "已收藏",
                            identifier: "photo.favoriteBadge"
                        )
                    }
                    decisionBadge
                }
            }
            Spacer()
        }
    }

    @ViewBuilder
    private var decisionBadge: some View {
        switch decision {
        case .keep:
            overlayBadge(
                systemName: "checkmark.circle.fill",
                color: .green,
                label: "已保留",
                identifier: "photo.decisionBadge"
            )
        case .delete:
            overlayBadge(
                systemName: "trash.circle.fill",
                color: .red,
                label: "待删除",
                identifier: "photo.decisionBadge"
            )
        case .undecided:
            EmptyView()
        }
    }

    private func overlayBadge(
        systemName: String,
        color: Color,
        label: String,
        identifier: String
    ) -> some View {
        Image(systemName: systemName)
            .font(.title)
            .foregroundStyle(color)
            .padding(8)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityIdentifier(identifier)
    }

    func triggerFavoriteAnimation() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
            showFavoriteAnimation = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            withAnimation(.easeOut(duration: 0.3)) {
                showFavoriteAnimation = false
            }
        }
    }

    private func loadContent(size: CGSize) {
        cancelLoad()

        if isLivePhoto {
            loadLivePhoto(size: size)
        }

        let scale = UIScreen.main.scale
        let targetSize = CGSize(width: size.width * scale, height: size.height * scale)
        requestID = ImageLoadingService.shared.requestImage(
            for: asset,
            targetSize: targetSize
        ) { loadedImage in
            self.image = loadedImage
        }
    }

    private func loadLivePhoto(size: CGSize) {
        let scale = UIScreen.main.scale
        let targetSize = CGSize(width: size.width * scale, height: size.height * scale)
        let options = PHLivePhotoRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true

        PHImageManager.default().requestLivePhoto(
            for: asset,
            targetSize: targetSize,
            contentMode: .aspectFit,
            options: options
        ) { photo, _ in
            DispatchQueue.main.async {
                self.livePhoto = photo
            }
        }
    }

    private func cancelLoad() {
        if let id = requestID {
            PHImageManager.default().cancelImageRequest(id)
            requestID = nil
        }
    }
}
