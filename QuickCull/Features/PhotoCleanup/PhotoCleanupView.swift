import SwiftUI
import Photos

struct PhotoCleanupView: View {
    let session: CullSession
    let photoLibraryService: PhotoLibraryService
    let permissionManager: PhotoPermissionManager
    let tagStore: TagStore
    let progressStore: CullProgressStoring?
    let catalogStore: ScopeCatalogStore
    let deletionQuota: DeletionQuota
    let onboardingFlags: OnboardingFlags
    @State private var viewModel: PhotoCleanupViewModel?
    @State private var isFullscreen = false
    @State private var showSwipeHint = false
    @State private var swipeHintColor: Color = .clear
    @State private var swipeHintIcon: String = ""
    @State private var showScopeSelection = false
    @State private var showSettings = false
    @State private var shareErrorMessage: String?
    /// The card's frame in window coordinates, so the first-tap catcher can leave touches that
    /// land on the card to the card's own gestures.
    @State private var cardFrame: CGRect = .null

    var body: some View {
        NavigationStack {
            ZStack {
                Color(.systemBackground)
                    .ignoresSafeArea()

                if let vm = viewModel {
                    if vm.isLoaded, session.totalCount > 0 {
                        photoContent(vm: vm)
                    } else if vm.isLoaded {
                        emptyContent
                    } else {
                        ProgressView("正在加载照片…")
                    }
                }

                // First run only, and only with a photo to swipe: an empty page has nothing to
                // demonstrate on (R5).
                if showsGestureHint {
                    GestureHintOverlay()
                }

                // Swipe direction hint overlay
                if showSwipeHint {
                    swipeHintOverlay
                }
            }
            // While the hint is up, the first tap anywhere dismisses it (AC2). The catcher lets
            // drags through and leaves the card to the card's own gestures, so the first swipe
            // still reaches the card and counts (AC3).
            .catchingFirstTap(
                isActive: showsGestureHint,
                ignoring: cardFrame,
                onTap: dismissGestureHint
            )
            .alert(
                favoriteFailureTitle,
                isPresented: favoriteFailureBinding,
                presenting: viewModel?.favoriteFailure
            ) { _ in
                Button("好", role: .cancel) {
                    viewModel?.clearFavoriteFailure()
                }
            } message: { failure in
                Text(favoriteFailureMessage(for: failure))
            }
            .toolbar(isFullscreen ? .hidden : .automatic, for: .navigationBar)
            .navigationTitle(isFullscreen ? "" : "QuickCull")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 12) {
                        if session.canUndo {
                            Button {
                                unlessHintShowing { viewModel?.undo() }
                            } label: {
                                Image(systemName: "arrow.uturn.backward")
                            }
                            .accessibilityLabel("撤销")
                            .accessibilityIdentifier("toolbar.undo")
                        }

                        Button {
                            unlessHintShowing { showScopeSelection = true }
                        } label: {
                            Image(systemName: "line.3.horizontal.decrease.circle")
                        }
                        .accessibilityLabel("选择清理范围")
                        .accessibilityIdentifier("toolbar.scope")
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
                            .accessibilityIdentifier("toolbar.share")
                        }

                        // Always present, disabled at zero, so the toolbar does not reshuffle as
                        // the user marks and unmarks photos.
                        Button {
                            unlessHintShowing { viewModel?.showDeleteReview = true }
                        } label: {
                            Label("\(session.deleteCount)", systemImage: "trash")
                        }
                        .disabled(session.deleteCount == 0)
                        .accessibilityLabel("待删除 \(session.deleteCount) 张")
                        .accessibilityIdentifier("toolbar.deleteReview")

                        Button {
                            unlessHintShowing { showSettings = true }
                        } label: {
                            Image(systemName: "gearshape")
                        }
                        .accessibilityLabel("设置")
                        .accessibilityIdentifier("toolbar.settings")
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
            .sheet(isPresented: $showSettings) {
                SettingsView(permissionManager: permissionManager)
            }
            .alert("无法分享", isPresented: Binding(
                get: { shareErrorMessage != nil },
                set: { if !$0 { shareErrorMessage = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: {
                Text(shareErrorMessage ?? "")
            }
        }
        .scopeSwitch(
            isPresented: $showScopeSelection,
            session: session,
            photoLibraryService: photoLibraryService,
            catalogStore: catalogStore,
            sessionKind: .photos,
            onApply: { assets, scope in
                viewModel?.applyScope(assets, scope: scope)
            },
            onSortOrder: { order in
                viewModel?.applySortOrder(order)
            }
        )
        .task {
            let vm = PhotoCleanupViewModel(
                session: session,
                photoLibraryService: photoLibraryService,
                tagStore: tagStore,
                progressStore: progressStore,
                favoriter: SystemPhotoFavoriter()
            )
            self.viewModel = vm
            vm.loadPhotos()
        }
    }

    @ViewBuilder
    private func photoContent(vm: PhotoCleanupViewModel) -> some View {
        VStack(spacing: 0) {
            if !isFullscreen {
                progressBar
            }

            Spacer(minLength: 0)

            if let asset = session.currentAsset {
                PhotoCardView(
                    asset: asset,
                    decision: session.decisionFor(asset),
                    isFavorite: vm.isCurrentPhotoFavorite,
                    favoriteAnimationTrigger: vm.favoriteAnimationTrigger
                )
                // Measured before the swipe modifier and the padding: the catcher must ignore the
                // area the card's gestures cover, and only that.
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .global)
                } action: { frame in
                    cardFrame = frame
                }
                .id(asset.localIdentifier)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("photo.card")
                .onSwipeGesture { direction in
                    // Doing the gesture is the fastest way past the hint, and that swipe still
                    // counts — the overlay takes no touches and the tap catcher lets drags
                    // through, so this fires either way (AC3).
                    dismissGestureHint()
                    showSwipeDirectionHint(direction)
                    vm.handleSwipe(direction)
                }
                .onTapGesture(count: 2) {
                    // Same rule as a single tap while the hint is up: the first interaction only
                    // dismisses the hint, it does not act on a photo the user has not met yet.
                    guard onboardingFlags.hasSeenGestureHint else {
                        dismissGestureHint()
                        return
                    }
                    Task { await vm.toggleFavorite() }
                }
                .onTapGesture(count: 1) {
                    // While the hint is up, a tap only dismisses it. Toggling fullscreen in the
                    // same tap would hide the bars the user has not seen yet.
                    guard onboardingFlags.hasSeenGestureHint else {
                        dismissGestureHint()
                        return
                    }
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isFullscreen.toggle()
                    }
                }
                .padding(.horizontal, isFullscreen ? 0 : 16)
            }

            Spacer(minLength: 0)

            if !isFullscreen {
                CullBottomBar(
                    identifier: session.currentIdentifier,
                    tagStore: tagStore,
                    scopeTitle: scopeTitle,
                    onScopeTap: { unlessHintShowing { showScopeSelection = true } }
                )
                // While the hint is up, the first tap that lands here only dismisses it: the
                // catcher sits above the bar, so its tag and scope buttons never see that tap —
                // the same rule the card's taps follow.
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

    private func dismissGestureHint() {
        guard !onboardingFlags.hasSeenGestureHint else { return }
        withAnimation(.easeInOut(duration: 0.2)) {
            onboardingFlags.markGestureHintSeen()
        }
    }

    /// Runs a control's action, or dismisses the first-run hint instead of acting.
    ///
    /// While the hint is showing, the first interaction only dismisses it — the same rule the
    /// card's tap gestures follow — so a toolbar or bottom-bar button does not act on the tap
    /// that dismisses the hint.
    private func unlessHintShowing(_ action: () -> Void) {
        guard !showsGestureHint else {
            dismissGestureHint()
            return
        }
        action()
    }

    // MARK: - Favorite failure

    private var favoriteFailureBinding: Binding<Bool> {
        Binding(
            get: { viewModel?.favoriteFailure != nil },
            set: { if !$0 { viewModel?.clearFavoriteFailure() } }
        )
    }

    private var favoriteFailureTitle: String {
        switch viewModel?.favoriteFailure {
        case .favorite: "无法收藏"
        case .unfavorite: "无法取消收藏"
        case nil: ""
        }
    }

    /// PhotoKit only answers success or failure, so the wording covers the usual cause — a photo
    /// the user has not granted under limited access — without claiming it is the only one.
    private func favoriteFailureMessage(for failure: FavoriteFailure) -> String {
        switch failure {
        case .favorite:
            "系统照片库未能保存这次收藏。如果你在「有限访问」模式下，请先在设置中允许访问这张照片，再重试。"
        case .unfavorite:
            "系统照片库未能取消这次收藏。如果你在「有限访问」模式下，请先在设置中允许访问这张照片，再重试。"
        }
    }

    /// Only over a loaded page that actually has a photo on it.
    private var showsGestureHint: Bool {
        guard let viewModel, viewModel.isLoaded else { return false }
        return !onboardingFlags.hasSeenGestureHint && session.totalCount > 0
    }

    /// Shown when the chosen scope has no photos. The bottom bar stays so the scope can still be changed.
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
        session.scopeTitle ?? "所有照片"
    }

    private var progressBar: some View {
        VStack(spacing: 4) {
            ProgressView(value: Double(session.reviewedCount), total: Double(max(1, session.totalCount)))
                .tint(.blue)

            HStack {
                Label("\(session.keepCount)", systemImage: "checkmark.circle")
                    .foregroundStyle(.green)
                    .font(.caption)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(session.keepCount)")
                    .accessibilityIdentifier("progress.keep")

                Spacer()

                Text("\(session.reviewedCount) / \(session.totalCount)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("progress.reviewed")

                Spacer()

                Label("\(session.deleteCount)", systemImage: "trash.circle")
                    .foregroundStyle(.red)
                    .font(.caption)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(session.deleteCount)")
                    .accessibilityIdentifier("progress.delete")
            }
        }
        .padding(.horizontal)
        .padding(.top, 4)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "photo.stack")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("没有找到照片")
                .font(.title3)
            Text("你的照片库里还没有照片。")
                .font(.body)
                .foregroundStyle(.secondary)
        }
        .accessibilityIdentifier("cleanup.empty")
    }

    @ViewBuilder
    private var swipeHintOverlay: some View {
        VStack {
            Image(systemName: swipeHintIcon)
                .font(.system(size: 64))
                .foregroundStyle(swipeHintColor)
                .transition(.scale.combined(with: .opacity))
        }
        .allowsHitTesting(false)
    }

    private func showSwipeDirectionHint(_ direction: SwipeDirection) {
        switch direction {
        case .left, .right:
            swipeHintColor = .red
            swipeHintIcon = "trash.fill"
        case .up, .down:
            swipeHintColor = .green
            swipeHintIcon = "checkmark.circle.fill"
        }

        withAnimation(.easeIn(duration: 0.15)) {
            showSwipeHint = true
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            withAnimation(.easeOut(duration: 0.2)) {
                showSwipeHint = false
            }
        }
    }
}
