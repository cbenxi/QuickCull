import SwiftUI
import Photos
import PhotosUI

struct PhotoCardView: View {
    let asset: PHAsset
    let decision: CullDecision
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
                            Label("LIVE", systemImage: "livephoto")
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

                // Decision overlay
                decisionOverlay

                // Favorite animation
                if showFavoriteAnimation {
                    Image(systemName: "heart.fill")
                        .font(.system(size: 80))
                        .foregroundStyle(.pink)
                        .transition(.scale.combined(with: .opacity))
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
            .onDisappear {
                cancelLoad()
            }
        }
    }

    @ViewBuilder
    private var decisionOverlay: some View {
        switch decision {
        case .keep:
            overlayBadge(systemName: "checkmark.circle.fill", color: .green, label: "Kept")
        case .delete:
            overlayBadge(systemName: "trash.circle.fill", color: .red, label: "Marked for deletion")
        case .favorited:
            overlayBadge(systemName: "heart.circle.fill", color: .pink, label: "Favorited")
        case .undecided:
            EmptyView()
        }
    }

    private func overlayBadge(systemName: String, color: Color, label: String) -> some View {
        VStack {
            HStack {
                Spacer()
                Image(systemName: systemName)
                    .font(.title)
                    .foregroundStyle(color)
                    .padding(8)
                    .accessibilityElement()
                    .accessibilityLabel(label)
                    .accessibilityIdentifier("photo.decisionBadge")
            }
            Spacer()
        }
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
