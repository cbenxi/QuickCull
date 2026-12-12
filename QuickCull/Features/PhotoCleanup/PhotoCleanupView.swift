import SwiftUI
import Photos

struct PhotoCleanupView: View {
    let session: CullSession
    let photoLibraryService: PhotoLibraryService
    let permissionManager: PhotoPermissionManager
    let tagStore: TagStore
    @State private var viewModel: PhotoCleanupViewModel?
    @State private var isFullscreen = false
    @State private var showSwipeHint = false
    @State private var swipeHintColor: Color = .clear
    @State private var swipeHintIcon: String = ""
    @State private var showScopeSelection = false
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color(.systemBackground)
                    .ignoresSafeArea()

                if let vm = viewModel {
                    if vm.isLoaded, session.totalCount > 0 {
                        photoContent(vm: vm)
                    } else if vm.isLoaded {
                        emptyState
                    } else {
                        ProgressView("正在加载照片…")
                    }
                }

                // Swipe direction hint overlay
                if showSwipeHint {
                    swipeHintOverlay
                }
            }
            .toolbar(isFullscreen ? .hidden : .automatic, for: .navigationBar)
            .navigationTitle(isFullscreen ? "" : "QuickCull")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 12) {
                        if session.canUndo {
                            Button {
                                viewModel?.undo()
                            } label: {
                                Image(systemName: "arrow.uturn.backward")
                            }
                            .accessibilityLabel("撤销")
                            .accessibilityIdentifier("toolbar.undo")
                        }

                        Button {
                            showScopeSelection = true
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
                                ShareHelper.share(asset: asset)
                            } label: {
                                Image(systemName: "square.and.arrow.up")
                            }
                            .accessibilityLabel("分享")
                            .accessibilityIdentifier("toolbar.share")
                        }

                        if session.deleteCount > 0 {
                            Button {
                                viewModel?.showDeleteReview = true
                            } label: {
                                Label("\(session.deleteCount)", systemImage: "trash")
                            }
                            .accessibilityLabel("待删除 \(session.deleteCount) 张")
                            .accessibilityIdentifier("toolbar.deleteReview")
                        }

                        Button {
                            showSettings = true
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
                DeleteReviewView(session: session)
            }
            .sheet(isPresented: $showScopeSelection) {
                ScopeSelectionSheet(photoLibraryService: photoLibraryService) { result in
                    session.reset()
                    session.assets = result
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView(permissionManager: permissionManager)
            }
        }
        .task {
            let vm = PhotoCleanupViewModel(
                session: session,
                photoLibraryService: photoLibraryService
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
                    decision: session.decisionFor(asset)
                )
                .id(asset.localIdentifier)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("photo.card")
                .onSwipeGesture { direction in
                    showSwipeDirectionHint(direction)
                    vm.handleSwipe(direction)
                }
                .onTapGesture(count: 2) {
                    vm.toggleFavorite()
                }
                .onTapGesture(count: 1) {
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
                    hint: "左右滑删除 · 上下滑保留 · 双击收藏"
                )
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
