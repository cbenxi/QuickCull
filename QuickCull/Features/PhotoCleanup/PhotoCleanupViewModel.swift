import Photos
import SwiftUI

@Observable
final class PhotoCleanupViewModel {
    let session: CullSession
    let photoLibraryService: PhotoLibraryService
    let tagStore: TagStore
    private(set) var isLoaded = false
    var showDeleteReview = false
    @ObservationIgnored private var libraryObserver: PhotoLibraryObserver?

    init(session: CullSession, photoLibraryService: PhotoLibraryService, tagStore: TagStore) {
        self.session = session
        self.photoLibraryService = photoLibraryService
        self.tagStore = tagStore
    }

    func loadPhotos() {
        guard !isLoaded else { return }
        let result = photoLibraryService.fetchAllPhotos()
        session.assets = result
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
    func applyScope(_ assets: PHFetchResult<PHAsset>, title: String) {
        session.applyScope(assets, title: title)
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
