import Photos
import SwiftUI

@Observable
final class VideoCleanupViewModel {
    let session: CullSession
    let photoLibraryService: PhotoLibraryService
    private(set) var isLoaded = false
    var showDeleteReview = false
    @ObservationIgnored private var libraryObserver: PhotoLibraryObserver?

    init(session: CullSession, photoLibraryService: PhotoLibraryService) {
        self.session = session
        self.photoLibraryService = photoLibraryService
    }

    func loadVideos() {
        guard !isLoaded else { return }
        let result = photoLibraryService.fetchAllVideos()
        session.assets = result
        isLoaded = true
        startObservingLibrary()
    }

    /// Keeps the session in step with the photo library, so videos deleted elsewhere leave the list.
    private func startObservingLibrary() {
        guard libraryObserver == nil else { return }
        libraryObserver = PhotoLibraryObserver { [weak self] change in
            Task { @MainActor in
                self?.session.applyLibraryChange(change)
            }
        }
    }

    /// Caller must confirm first when the session holds marks, because this clears them.
    func applyScope(_ assets: PHFetchResult<PHAsset>, title: String) {
        session.applyScope(assets, title: title)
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
