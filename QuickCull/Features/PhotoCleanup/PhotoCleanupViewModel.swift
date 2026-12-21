import Photos
import SwiftUI

/// A favorite change the photo library refused, kept so the page can tell the user (PRD 5.5).
///
/// PhotoKit answers a refused write with a plain `false` and no reason. Under limited access the
/// usual cause is a photo the user has not granted access to.
///
/// A pure value, so it is `nonisolated`: the project's default `MainActor` isolation would
/// otherwise make its synthesized `Equatable` conformance main-actor isolated, which swift-testing
/// `#expect` cannot use when comparing failure states.
nonisolated enum FavoriteFailure: Equatable {
    /// The user was trying to add a favorite.
    case favorite
    /// The user was trying to remove a favorite.
    case unfavorite
}

@Observable
final class PhotoCleanupViewModel {
    let session: CullSession
    let photoLibraryService: PhotoLibraryService
    let tagStore: TagStore
    private(set) var isLoaded = false
    var showDeleteReview = false
    /// Whether the system photo library marks the photo on screen as a favorite (PRD 5.5).
    ///
    /// Derived from the library rather than from session state: a photo already favorited in the
    /// system Photos app has to show as favorited here, or double tapping it would set the flag
    /// it already has instead of clearing it.
    private(set) var isCurrentPhotoFavorite = false
    /// Bumped each time a favorite is added, so the card can play its heart animation. A count
    /// rather than the flag: the flag also changes when the library is re-read, which should not
    /// replay the animation.
    private(set) var favoriteAnimationTrigger = 0
    /// The last favorite change the photo library refused. The page shows it and then clears it.
    private(set) var favoriteFailure: FavoriteFailure?
    /// True while a favorite write is in flight, so a second double tap cannot start another.
    private(set) var isUpdatingFavorite = false
    @ObservationIgnored private let progressStore: CullProgressStoring?
    @ObservationIgnored private let favoriter: PhotoFavoriting
    @ObservationIgnored private var libraryObserver: PhotoLibraryObserver?

    init(
        session: CullSession,
        photoLibraryService: PhotoLibraryService,
        tagStore: TagStore,
        progressStore: CullProgressStoring? = nil,
        favoriter: PhotoFavoriting
    ) {
        self.session = session
        self.photoLibraryService = photoLibraryService
        self.tagStore = tagStore
        self.progressStore = progressStore
        self.favoriter = favoriter
        // The app's session points at no photo until `loadPhotos()` runs, and that refreshes this
        // state. Seeding covers a session that already has a current photo, as in tests.
        if let identifier = session.currentIdentifier {
            isCurrentPhotoFavorite = favoriter.isFavorite(identifier: identifier)
        }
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
        syncDisplayedPhoto()
    }

    /// Keeps the session in step with the photo library, so photos deleted elsewhere leave the list.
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
                self.syncDisplayedPhoto()
            }
        }
    }

    /// Caller must confirm first when the session holds marks, because this clears them.
    func applyScope(_ assets: PHFetchResult<PHAsset>, scope: CullScope) {
        session.applyScope(assets, scope: scope, sortOrder: session.sortOrder)
        syncDisplayedPhoto()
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
        syncDisplayedPhoto()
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
        syncDisplayedPhoto()
    }

    func undo() {
        _ = session.undo()
        syncDisplayedPhoto()
    }

    /// Toggles the favorite flag of the photo on screen in the system photo library (PRD 5.5).
    ///
    /// A favorite is a statement about the photo itself, not a clean-up decision, so this never
    /// touches `session`: it cannot overwrite a keep or delete mark, is not undone by `undo()`,
    /// and is never counted as a mark a scope switch would clear.
    ///
    /// The state to toggle is read from the library first, not taken from `isCurrentPhotoFavorite`,
    /// so a photo favorited elsewhere is cleared on the first double tap instead of re-favorited.
    func toggleFavorite() async {
        guard let identifier = session.currentIdentifier, !isUpdatingFavorite else { return }
        let currentlyFavorite = favoriter.isFavorite(identifier: identifier)
        let target = !currentlyFavorite
        isUpdatingFavorite = true
        defer { isUpdatingFavorite = false }

        let saved = await favoriter.setFavorite(target, forIdentifier: identifier)
        guard saved else {
            // Never swallow a refused write: under limited access this is how an unauthorized
            // photo fails. Leave the photo showing the library's real state and tell the user.
            favoriteFailure = target ? .favorite : .unfavorite
            if session.currentIdentifier == identifier {
                isCurrentPhotoFavorite = currentlyFavorite
            }
            return
        }

        favoriteFailure = nil
        // The user may have swiped to another photo while the write was in flight; only update
        // the display when this photo is still the one on screen.
        guard session.currentIdentifier == identifier else { return }
        isCurrentPhotoFavorite = target
        if target {
            favoriteAnimationTrigger += 1
        }
    }

    /// Drops the recorded favorite failure once the user has seen it.
    func clearFavoriteFailure() {
        favoriteFailure = nil
    }

    /// Brings everything derived from the photo on screen up to date. Called whenever the session's
    /// current photo may have changed.
    private func syncDisplayedPhoto() {
        refreshFavoriteState()
        updateCacheWindow()
    }

    /// Re-reads the favorite flag of the photo on screen from the system photo library.
    private func refreshFavoriteState() {
        guard let identifier = session.currentIdentifier else {
            isCurrentPhotoFavorite = false
            return
        }
        isCurrentPhotoFavorite = favoriter.isFavorite(identifier: identifier)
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
