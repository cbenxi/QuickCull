import Photos
import SwiftUI

@Observable
final class VideoCleanupViewModel {
    let session: CullSession
    let photoLibraryService: PhotoLibraryService
    let tagStore: TagStore
    private(set) var isLoaded = false
    var showDeleteReview = false
    @ObservationIgnored private let progressStore: CullProgressStoring?
    @ObservationIgnored private var libraryObserver: PhotoLibraryObserver?

    init(
        session: CullSession,
        photoLibraryService: PhotoLibraryService,
        tagStore: TagStore,
        progressStore: CullProgressStoring? = nil
    ) {
        self.session = session
        self.photoLibraryService = photoLibraryService
        self.tagStore = tagStore
        self.progressStore = progressStore
    }

    /// Rebuilds the scope saved by the previous run and restores its marks, reconciling them with
    /// the photo library first: videos deleted while the app was closed lose their marks.
    func loadVideos() {
        guard !isLoaded else { return }
        let restorer = CullProgressRestorer(photoLibraryService: photoLibraryService)
        let outcome = restorer.restore(progressStore?.load()?[.videos], kind: .videos)
        session.adoptRestored(
            assets: outcome.assets,
            scope: outcome.scope,
            sortOrder: outcome.sortOrder,
            marks: outcome.marks,
            positionAnchors: outcome.positionAnchors
        )
        isLoaded = true
        startObservingLibrary()
    }

    /// Keeps the session in step with the photo library, so videos deleted elsewhere leave the list.
    private func startObservingLibrary() {
        guard libraryObserver == nil else { return }
        libraryObserver = PhotoLibraryObserver { [weak self] change in
            // Resolve the weak reference before starting the task. Capturing the weak `self`
            // storage in the task's @Sendable closure is a Swift 6 concurrency error, while the
            // resolved constant is safe to hand over: the view model is main-actor isolated.
            guard let self else { return }
            Task { @MainActor in
                let removed = self.session.applyLibraryChange(change)
                self.tagStore.removeTags(forIdentifiers: removed)
            }
        }
    }

    /// Caller must confirm first when the session holds marks, because this clears them.
    func applyScope(_ assets: PHFetchResult<PHAsset>, scope: CullScope) {
        session.applyScope(assets, scope: scope, sortOrder: session.sortOrder)
    }

    /// Re-fetches the scope already in effect under a new order, keeping every mark (PRD 16.2).
    ///
    /// A scope that can no longer be fetched — a deleted album — leaves the list as it is. The
    /// order shown will be stale, but emptying the page over a sort change would be worse.
    func applySortOrder(_ order: CullSortOrder) {
        guard order != session.sortOrder, let scope = session.scope else { return }
        let restorer = CullProgressRestorer(photoLibraryService: photoLibraryService)
        let assets = restorer.fetchResult(for: scope, kind: .videos, sortOrder: order)
        session.applySortOrder(order, assets: assets)
    }

    func handleSwipe(_ direction: SwipeDirection) {
        guard let asset = session.currentAsset else { return }

        let decision: CullDecision
        switch direction {
        case .left, .right:
            decision = .delete
        case .up, .down:
            decision = .keep
        }

        session.setDecision(decision, for: asset)
        session.advanceToNextUndecided()
    }

    func undo() {
        _ = session.undo()
    }
}
