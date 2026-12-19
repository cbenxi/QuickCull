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
    ///
    /// The scope sheet fetches with the default sort order, so that is what gets recorded. When the
    /// sort switch arrives (PRD section 16.2), the chosen order travels with the fetch result here.
    func applyScope(_ assets: PHFetchResult<PHAsset>, scope: CullScope) {
        session.applyScope(assets, scope: scope, sortOrder: .default)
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
