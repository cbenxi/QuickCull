import SwiftUI
import Photos

struct VideoCleanupView: View {
    let session: CullSession
    let photoLibraryService: PhotoLibraryService
    @State private var viewModel: VideoCleanupViewModel?
    @State private var isFullscreen = false
    @State private var isPlaying = true

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let vm = viewModel {
                if vm.isLoaded, session.totalCount > 0 {
                    videoContent(vm: vm)
                } else if vm.isLoaded {
                    emptyState
                } else {
                    ProgressView("Loading videos...")
                        .foregroundStyle(.white)
                }
            }
        }
        .toolbar(isFullscreen ? .hidden : .automatic, for: .navigationBar)
        .navigationTitle(isFullscreen ? "" : "Video Cleanup")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if session.canUndo {
                    Button {
                        viewModel?.undo()
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                if session.deleteCount > 0 {
                    Button {
                        viewModel?.showDeleteReview = true
                    } label: {
                        Label("\(session.deleteCount)", systemImage: "trash")
                    }
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { viewModel?.showDeleteReview ?? false },
            set: { viewModel?.showDeleteReview = $0 }
        )) {
            DeleteReviewView(session: session)
        }
        .supportedOrientations(.all)
        .task {
            let vm = VideoCleanupViewModel(
                session: session,
                photoLibraryService: photoLibraryService
            )
            self.viewModel = vm
            vm.loadVideos()
        }
    }

    @ViewBuilder
    private func videoContent(vm: VideoCleanupViewModel) -> some View {
        VStack(spacing: 0) {
            if !isFullscreen {
                progressBar
            }

            if let asset = session.currentAsset {
                VideoPlayerView(asset: asset, isPlaying: $isPlaying)
                    .id(asset.localIdentifier)
                    .onSwipeGesture { direction in
                        isPlaying = false
                        vm.handleSwipe(direction)
                        // Auto-play next video
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            isPlaying = true
                        }
                    }
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            isFullscreen.toggle()
                        }
                    }
            }

            if !isFullscreen {
                bottomInfo
            }
        }
    }

    private var progressBar: some View {
        VStack(spacing: 4) {
            ProgressView(value: Double(session.reviewedCount), total: Double(max(1, session.totalCount)))
                .tint(.blue)

            HStack {
                Label("\(session.keepCount)", systemImage: "checkmark.circle")
                    .foregroundStyle(.green)
                    .font(.caption)

                Spacer()

                Text("\(session.reviewedCount) / \(session.totalCount)")
                    .font(.caption)
                    .foregroundStyle(.gray)

                Spacer()

                Label("\(session.deleteCount)", systemImage: "trash.circle")
                    .foregroundStyle(.red)
                    .font(.caption)
            }
        }
        .padding(.horizontal)
        .padding(.top, 4)
    }

    private var bottomInfo: some View {
        HStack(spacing: 32) {
            VStack {
                Image(systemName: "arrow.left.arrow.right")
                    .foregroundStyle(.red)
                Text("Delete")
                    .font(.caption2)
                    .foregroundStyle(.gray)
            }

            VStack {
                Image(systemName: "arrow.up.arrow.down")
                    .foregroundStyle(.green)
                Text("Keep")
                    .font(.caption2)
                    .foregroundStyle(.gray)
            }
        }
        .padding(.bottom, 8)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "video.slash")
                .font(.system(size: 48))
                .foregroundStyle(.gray)
            Text("No Videos Found")
                .font(.title3)
                .foregroundStyle(.white)
            Text("Your photo library has no videos.")
                .font(.body)
                .foregroundStyle(.gray)
        }
    }
}

// Orientation support modifier
struct SupportedOrientationsModifier: ViewModifier {
    let orientations: UIInterfaceOrientationMask

    func body(content: Content) -> some View {
        content
            .onAppear {
                OrientationManager.shared.supportedOrientations = orientations
            }
            .onDisappear {
                OrientationManager.shared.supportedOrientations = .portrait
            }
    }
}

extension View {
    func supportedOrientations(_ orientations: UIInterfaceOrientationMask) -> some View {
        modifier(SupportedOrientationsModifier(orientations: orientations))
    }
}

@Observable
final class OrientationManager {
    static let shared = OrientationManager()
    var supportedOrientations: UIInterfaceOrientationMask = .portrait
}
