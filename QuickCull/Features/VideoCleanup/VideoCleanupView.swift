import SwiftUI
import Photos

struct VideoCleanupView: View {
    let session: CullSession
    let photoLibraryService: PhotoLibraryService
    let tagStore: TagStore
    @State private var viewModel: VideoCleanupViewModel?
    @State private var isFullscreen = false
    @State private var isPlaying = true
    @State private var showScopeSelection = false
    @State private var shareErrorMessage: String?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let vm = viewModel {
                if vm.isLoaded, session.totalCount > 0 {
                    videoContent(vm: vm)
                } else if vm.isLoaded {
                    emptyContent
                } else {
                    ProgressView("正在加载视频…")
                        .foregroundStyle(.white)
                }
            }
        }
        .toolbar(isFullscreen ? .hidden : .automatic, for: .navigationBar)
        .navigationTitle(isFullscreen ? "" : "视频清理")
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
                    .accessibilityLabel("撤销")
                    .accessibilityIdentifier("video.toolbar.undo")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 12) {
                    if let asset = session.currentAsset {
                        Button {
                            ShareHelper.share(asset: asset) { message in
                                shareErrorMessage = message
                            }
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel("分享")
                        .accessibilityIdentifier("video.toolbar.share")
                    }

                    if session.deleteCount > 0 {
                        Button {
                            viewModel?.showDeleteReview = true
                        } label: {
                            Label("\(session.deleteCount)", systemImage: "trash")
                        }
                        .accessibilityLabel("待删除 \(session.deleteCount) 个")
                        .accessibilityIdentifier("video.toolbar.deleteReview")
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
        .scopeSwitch(
            isPresented: $showScopeSelection,
            session: session,
            photoLibraryService: photoLibraryService,
            videoOnly: true
        ) { assets, title in
            viewModel?.applyScope(assets, title: title)
        }
        .supportedOrientations(.all)
        .alert("无法分享", isPresented: Binding(
            get: { shareErrorMessage != nil },
            set: { if !$0 { shareErrorMessage = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(shareErrorMessage ?? "")
        }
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
                CullBottomBar(
                    identifier: session.currentIdentifier,
                    tagStore: tagStore,
                    hint: "左右滑删除 · 上下滑保留 · 点击画面隐藏控制",
                    scopeTitle: scopeTitle,
                    onScopeTap: { showScopeSelection = true }
                )
            }
        }
    }

    /// Shown when the chosen scope has no videos. The video page has no top-left scope button,
    /// so the bottom bar stays here to let the user pick another scope.
    private var emptyContent: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            emptyState
            Spacer(minLength: 0)
            CullBottomBar(
                identifier: nil,
                tagStore: tagStore,
                hint: nil,
                scopeTitle: scopeTitle,
                onScopeTap: { showScopeSelection = true }
            )
        }
    }

    private var scopeTitle: String {
        session.scopeTitle ?? "所有视频"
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

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "video.slash")
                .font(.system(size: 48))
                .foregroundStyle(.gray)
            Text("没有找到视频")
                .font(.title3)
                .foregroundStyle(.white)
            Text("你的照片库里还没有视频。")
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
