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
            Task { @MainActor in
                guard let self else { return }
                let removed = self.session.applyLibraryChange(change)
                self.tagStore.removeTags(forIdentifiers: removed)
            }
        }
    }

    /// Caller must confirm first when the session holds marks, because this clears them.
    ///
    /// The scope sheet fetches with the default sort order, so that is what gets recorded. When the
    /// sort switch arrives (PRD section 16.2), the chosen order travels with the fetch result here.
    func applyScope(_ assets: PHFetchResult<PHAsset>, scope: CullScope) {
        session.applyScope(assets, scope: scope, sortOrder: .default)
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
