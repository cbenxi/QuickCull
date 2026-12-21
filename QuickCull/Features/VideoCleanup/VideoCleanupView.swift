import SwiftUI
import Photos

struct VideoCleanupView: View {
    let session: CullSession
    let photoLibraryService: PhotoLibraryService
    let tagStore: TagStore
    let progressStore: CullProgressStoring?
    let catalogStore: ScopeCatalogStore
    let deletionQuota: DeletionQuota
    let onboardingFlags: OnboardingFlags
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var viewModel: VideoCleanupViewModel?
    @State private var isFullscreen = false
    @State private var isPlaying = true
    @State private var showScopeSelection = false
    @State private var shareErrorMessage: String?
    /// The player's frame in window coordinates, so the first-tap catcher can leave touches that
    /// land on the video to the player's own gestures.
    @State private var playerFrame: CGRect = .null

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

            // Same flag as the photo page: the swipes are identical, so seeing it on either page
            // counts for both (R6).
            if showsGestureHint {
                GestureHintOverlay()
            }
        }
        // Same rule as the photo page: while the hint is up, the first tap anywhere dismisses it
        // (AC2), and the catcher lets drags through and leaves the player to the player's own
        // gestures, so the first swipe still reaches it and counts (AC3).
        .catchingFirstTap(
            isActive: showsGestureHint,
            ignoring: playerFrame,
            onTap: dismissGestureHint
        )
        .toolbar(chrome.showsNavigationBar ? .automatic : .hidden, for: .navigationBar)
        .navigationTitle(chrome.showsNavigationBar ? "视频清理" : "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(chrome.showsTabBar ? .automatic : .hidden, for: .tabBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if session.canUndo {
                    Button {
                        unlessHintShowing { viewModel?.undo() }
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
                            unlessHintShowing {
                                ShareHelper.share(asset: asset) { message in
                                    shareErrorMessage = message
                                }
                            }
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel("分享")
                        .accessibilityIdentifier("video.toolbar.share")
                    }

                    // Always present, disabled at zero, so the toolbar does not reshuffle as the
                    // user marks and unmarks videos.
                    Button {
                        unlessHintShowing { viewModel?.showDeleteReview = true }
                    } label: {
                        Label("\(session.deleteCount)", systemImage: "trash")
                    }
                    .disabled(session.deleteCount == 0)
                    .accessibilityLabel("待删除 \(session.deleteCount) 个")
                    .accessibilityIdentifier("video.toolbar.deleteReview")
                }
            }
        }
        .sheet(isPresented: Binding(
            get: { viewModel?.showDeleteReview ?? false },
            set: { viewModel?.showDeleteReview = $0 }
        )) {
            DeleteReviewView(
                session: session,
                deleter: SystemPhotoDeleter(),
                quota: deletionQuota
            )
        }
        .scopeSwitch(
            isPresented: $showScopeSelection,
            session: session,
            photoLibraryService: photoLibraryService,
            catalogStore: catalogStore,
            sessionKind: .videos,
            onApply: { assets, scope in
                viewModel?.applyScope(assets, scope: scope)
            },
            onSortOrder: { order in
                viewModel?.applySortOrder(order)
            }
        )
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
                photoLibraryService: photoLibraryService,
                tagStore: tagStore,
                progressStore: progressStore
            )
            self.viewModel = vm
            vm.loadVideos()
        }
    }

    private var chrome: VideoChrome {
        VideoChrome.resolve(
            isFullscreen: isFullscreen,
            isCompactHeight: verticalSizeClass == .compact,
            hasVideos: viewModel?.isLoaded == true && session.totalCount > 0
        )
    }

    private func dismissGestureHint() {
        guard !onboardingFlags.hasSeenGestureHint else { return }
        withAnimation(.easeInOut(duration: 0.2)) {
            onboardingFlags.markGestureHintSeen()
        }
    }

    /// Runs a control's action, or dismisses the first-run hint instead of acting.
    ///
    /// While the hint is showing, the first interaction only dismisses it — the same rule the
    /// player's tap follows — so a toolbar or bottom-bar button does not act on the tap that
    /// dismisses the hint.
    private func unlessHintShowing(_ action: () -> Void) {
        guard !showsGestureHint else {
            dismissGestureHint()
            return
        }
        action()
    }

    /// Only over a loaded page that actually has a video on it.
    private var showsGestureHint: Bool {
        guard let viewModel, viewModel.isLoaded else { return false }
        return !onboardingFlags.hasSeenGestureHint && session.totalCount > 0
    }

    @ViewBuilder
    private func videoContent(vm: VideoCleanupViewModel) -> some View {
        VStack(spacing: 0) {
            if chrome.showsProgressAndBottomBar {
                progressBar
            }

            if let asset = session.currentAsset {
                VideoPlayerView(asset: asset, isPlaying: $isPlaying)
                    // Measured before the swipe modifier: the catcher must ignore the area the
                    // player's gestures cover, and only that.
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .global)
                    } action: { frame in
                        playerFrame = frame
                    }
                    .id(asset.localIdentifier)
                    .onSwipeGesture { direction in
                        // The swipe both dismisses the hint and counts: the overlay takes no
                        // touches and the tap catcher lets drags through, so this fires either
                        // way (AC3).
                        dismissGestureHint()
                        isPlaying = false
                        vm.handleSwipe(direction)
                        // Auto-play next video
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            isPlaying = true
                        }
                    }
                    .onTapGesture {
                        // While the hint is up, a tap only dismisses it rather than also hiding
                        // the chrome the user has not looked at yet.
                        guard onboardingFlags.hasSeenGestureHint else {
                            dismissGestureHint()
                            return
                        }
                        withAnimation(.easeInOut(duration: 0.2)) {
                            isFullscreen.toggle()
                        }
                    }
            }

            if chrome.showsProgressAndBottomBar {
                CullBottomBar(
                    identifier: session.currentIdentifier,
                    tagStore: tagStore,
                    scopeTitle: scopeTitle,
                    onScopeTap: { unlessHintShowing { showScopeSelection = true } }
                )
                // While the hint is up, the first tap that lands here only dismisses it: the
                // catcher sits above the bar, so its tag and scope buttons never see that tap —
                // the same rule the player's tap follows.
                .overlay {
                    if showsGestureHint {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { dismissGestureHint() }
                            .accessibilityHidden(true)
                    }
                }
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
