import Photos
import SwiftUI

@Observable
final class PhotoCleanupViewModel {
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
    /// the photo library first: photos deleted while the app was closed lose their marks.
    func loadPhotos() {
        guard !isLoaded else { return }
        let restorer = CullProgressRestorer(photoLibraryService: photoLibraryService)
        let outcome = restorer.restore(progressStore?.load()?[.photos], kind: .photos)
        session.adoptRestored(
            assets: outcome.assets,
            scope: outcome.scope,
            sortOrder: outcome.sortOrder,
            marks: outcome.marks,
            positionAnchors: outcome.positionAnchors
        )
        isLoaded = true
        startObservingLibrary()
        updateCacheWindow()
    }

    /// Keeps the session in step with the photo library, so photos deleted elsewhere leave the list.
    private func startObservingLibrary() {
        guard libraryObserver == nil else { return }
        libraryObserver = PhotoLibraryObserver { [weak self] change in
            Task { @MainActor in
                guard let self else { return }
                let removed = self.session.applyLibraryChange(change)
                self.tagStore.removeTags(forIdentifiers: removed)
                self.updateCacheWindow()
            }
        }
    }

    /// Caller must confirm first when the session holds marks, because this clears them.
    func applyScope(_ assets: PHFetchResult<PHAsset>, scope: CullScope) {
        session.applyScope(assets, scope: scope, sortOrder: session.sortOrder)
        updateCacheWindow()
    }

    /// Re-fetches the scope already in effect under a new order, keeping every mark (PRD 16.2).
    ///
    /// A scope that can no longer be fetched — a deleted album — leaves the list as it is. The
    /// order shown will be stale, but emptying the page over a sort change would be worse.
    func applySortOrder(_ order: CullSortOrder) {
        guard order != session.sortOrder, let scope = session.scope else { return }
        let restorer = CullProgressRestorer(photoLibraryService: photoLibraryService)
        let assets = restorer.fetchResult(for: scope, kind: .photos, sortOrder: order)
        session.applySortOrder(order, assets: assets)
        updateCacheWindow()
    }

    func handleSwipe(_ direction: SwipeDirection) {
        guard let identifier = session.currentIdentifier else { return }

        let decision: CullDecision
        switch direction {
        case .left, .right:
            decision = .delete
        case .up, .down:
            decision = .keep
        }

        session.setDecision(decision, forIdentifier: identifier)
        session.advanceToNextUndecided()
        updateCacheWindow()
    }

    func undo() {
        _ = session.undo()
        updateCacheWindow()
    }

    func toggleFavorite() {
        guard let identifier = session.currentIdentifier else { return }
        let isFavorited = session.decision(forIdentifier: identifier) == .favorited
        session.setDecision(isFavorited ? .undecided : .favorited, forIdentifier: identifier)
    }

    private func updateCacheWindow() {
        guard let assets = session.assets else { return }
        let screenSize = UIScreen.main.bounds.size
        let scale = UIScreen.main.scale
        let targetSize = CGSize(width: screenSize.width * scale, height: screenSize.height * scale)
        ImageLoadingService.shared.updateCacheWindow(
            around: session.currentIndex,
            in: assets,
            targetSize: targetSize
        )
    }
}
