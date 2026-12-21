import Photos
import Testing
@testable import QuickCull

/// Stands in for the system photo library's favorite flag. Never touches PhotoKit: calling
/// `PHPhotoLibrary.performChanges` from a `@MainActor` suite deadlocks, because its completion
/// handler also needs the main thread.
@MainActor
private final class FakePhotoFavoriter: PhotoFavoriting {
    /// Identifiers the library currently marks as favorites, standing in for `PHAsset.isFavorite`.
    var favorites: Set<String>
    /// What the library answers for writes. False models a refused write, as under limited access.
    var succeeds: Bool
    private(set) var requestedIdentifiers: [String] = []
    private(set) var requestedValues: [Bool] = []

    init(favorites: Set<String> = [], succeeds: Bool = true) {
        self.favorites = favorites
        self.succeeds = succeeds
    }

    func isFavorite(identifier: String) -> Bool {
        favorites.contains(identifier)
    }

    func setFavorite(_ isFavorite: Bool, forIdentifier identifier: String) async -> Bool {
        requestedIdentifiers.append(identifier)
        requestedValues.append(isFavorite)
        guard succeeds else { return false }
        if isFavorite {
            favorites.insert(identifier)
        } else {
            favorites.remove(identifier)
        }
        return true
    }
}

@Suite("PhotoCleanupViewModel")
@MainActor
struct PhotoCleanupViewModelTests {

    private func makeViewModel(
        _ count: Int = 3,
        favoriter: FakePhotoFavoriter? = nil
    ) -> PhotoCleanupViewModel {
        let session = CullSession(fixedIdentifiers: (0..<count).map { "asset-\($0)" })
        return PhotoCleanupViewModel(
            session: session,
            photoLibraryService: PhotoLibraryService(),
            tagStore: TagStore(userDefaults: nil),
            favoriter: favoriter ?? FakePhotoFavoriter()
        )
    }

    // MARK: - Swipes and undo

    @Test func swipeLeftMarksCurrentPhotoForDeletion() {
        let viewModel = makeViewModel()
        viewModel.handleSwipe(.left)

        #expect(viewModel.session.decision(forIdentifier: "asset-0") == .delete)
        #expect(viewModel.session.deleteCount == 1)
    }

    @Test func swipeRightAlsoMarksPhotoForDeletion() {
        let viewModel = makeViewModel()
        viewModel.handleSwipe(.right)

        #expect(viewModel.session.decision(forIdentifier: "asset-0") == .delete)
    }

    @Test func swipeUpKeepsCurrentPhoto() {
        let viewModel = makeViewModel()
        viewModel.handleSwipe(.up)

        #expect(viewModel.session.decision(forIdentifier: "asset-0") == .keep)
        #expect(viewModel.session.keepCount == 1)
        #expect(viewModel.session.deleteCount == 0)
    }

    @Test func swipeDownAlsoKeepsCurrentPhoto() {
        let viewModel = makeViewModel()
        viewModel.handleSwipe(.down)

        #expect(viewModel.session.decision(forIdentifier: "asset-0") == .keep)
    }

    @Test func swipeAdvancesToTheNextUndecidedPhoto() {
        let viewModel = makeViewModel()
        viewModel.handleSwipe(.left)

        #expect(viewModel.session.currentIndex == 1)
        #expect(viewModel.session.currentIdentifier == "asset-1")
    }

    @Test func swipeWithNoPhotosIsIgnored() {
        let viewModel = makeViewModel(0)
        viewModel.handleSwipe(.left)

        #expect(viewModel.session.decisions.isEmpty)
        #expect(viewModel.session.canUndo == false)
    }

    @Test func undoRevertsLastSwipeAndItsPosition() {
        let viewModel = makeViewModel()
        viewModel.handleSwipe(.left)

        viewModel.undo()

        #expect(viewModel.session.deleteCount == 0)
        #expect(viewModel.session.currentIndex == 0)
        #expect(viewModel.session.canUndo == false)
    }

    @Test func undoAfterKeepSwipeRevertsOnlyTheDelete() {
        let viewModel = makeViewModel()
        viewModel.handleSwipe(.left)
        viewModel.handleSwipe(.up)

        viewModel.undo()

        #expect(viewModel.session.decision(forIdentifier: "asset-0") == .undecided)
        #expect(viewModel.session.decision(forIdentifier: "asset-1") == .keep)
        #expect(viewModel.session.currentIndex == 0)
    }

    @Test func undoOnEmptyHistoryIsNoOp() {
        let viewModel = makeViewModel()
        viewModel.undo()

        #expect(viewModel.session.decisions.isEmpty)
        #expect(viewModel.session.currentIndex == 0)
    }

    // MARK: - Favorites in the system photo library (PRD 5.5)

    @Test func favoriteWritesToTheSystemLibrary() async {
        let favoriter = FakePhotoFavoriter()
        let viewModel = makeViewModel(favoriter: favoriter)

        await viewModel.toggleFavorite()

        #expect(favoriter.requestedIdentifiers == ["asset-0"])
        #expect(favoriter.requestedValues == [true])
        #expect(favoriter.isFavorite(identifier: "asset-0"))
        #expect(viewModel.isCurrentPhotoFavorite)
        #expect(viewModel.favoriteFailure == nil)
    }

    @Test func secondDoubleTapRemovesTheFavorite() async {
        let favoriter = FakePhotoFavoriter()
        let viewModel = makeViewModel(favoriter: favoriter)

        await viewModel.toggleFavorite()
        await viewModel.toggleFavorite()

        #expect(favoriter.requestedValues == [true, false])
        #expect(favoriter.isFavorite(identifier: "asset-0") == false)
        #expect(viewModel.isCurrentPhotoFavorite == false)
    }

    /// A photo favorited in the system Photos app has to show as favorited on arrival (PRD 5.5).
    @Test func photoAlreadyFavoritedInTheSystemLibraryIsShownAsFavorited() {
        let favoriter = FakePhotoFavoriter(favorites: ["asset-0"])
        let viewModel = makeViewModel(favoriter: favoriter)

        #expect(viewModel.isCurrentPhotoFavorite)
    }

    /// Double tapping a photo that was already favorited clears the favorite instead of setting
    /// it again, or the user would have to tap twice to undo nothing.
    @Test func photoAlreadyFavoritedIsUnfavoritedByFirstDoubleTap() async {
        let favoriter = FakePhotoFavoriter(favorites: ["asset-0"])
        let viewModel = makeViewModel(favoriter: favoriter)

        await viewModel.toggleFavorite()

        #expect(favoriter.requestedValues == [false])
        #expect(favoriter.isFavorite(identifier: "asset-0") == false)
        #expect(viewModel.isCurrentPhotoFavorite == false)
        #expect(viewModel.favoriteAnimationTrigger == 0)
    }

    @Test func favoriteWithNoPhotosIsIgnored() async {
        let favoriter = FakePhotoFavoriter()
        let viewModel = makeViewModel(0, favoriter: favoriter)

        await viewModel.toggleFavorite()

        #expect(favoriter.requestedIdentifiers.isEmpty)
        #expect(viewModel.favoriteFailure == nil)
        #expect(viewModel.isCurrentPhotoFavorite == false)
    }

    @Test func swipingToTheNextPhotoShowsItsOwnFavoriteState() {
        let favoriter = FakePhotoFavoriter(favorites: ["asset-1"])
        let viewModel = makeViewModel(favoriter: favoriter)

        #expect(viewModel.isCurrentPhotoFavorite == false)

        viewModel.handleSwipe(.left)

        #expect(viewModel.session.currentIdentifier == "asset-1")
        #expect(viewModel.isCurrentPhotoFavorite)
    }

    // MARK: - Failure reporting (limited access)

    @Test func refusedFavoriteKeepsTheStateAndReportsFailure() async {
        let favoriter = FakePhotoFavoriter(succeeds: false)
        let viewModel = makeViewModel(favoriter: favoriter)

        await viewModel.toggleFavorite()

        #expect(favoriter.requestedValues == [true])
        #expect(favoriter.isFavorite(identifier: "asset-0") == false)
        #expect(viewModel.isCurrentPhotoFavorite == false)
        #expect(viewModel.favoriteFailure == .favorite)
    }

    @Test func refusedUnfavoriteKeepsTheFavoriteAndReportsFailure() async {
        let favoriter = FakePhotoFavoriter(favorites: ["asset-0"], succeeds: false)
        let viewModel = makeViewModel(favoriter: favoriter)

        await viewModel.toggleFavorite()

        #expect(favoriter.requestedValues == [false])
        #expect(viewModel.isCurrentPhotoFavorite)
        #expect(viewModel.favoriteFailure == .unfavorite)
    }

    @Test func clearingTheFailureDismissesTheAlert() async {
        let viewModel = makeViewModel(favoriter: FakePhotoFavoriter(succeeds: false))
        await viewModel.toggleFavorite()
        #expect(viewModel.favoriteFailure != nil)

        viewModel.clearFavoriteFailure()

        #expect(viewModel.favoriteFailure == nil)
    }

    @Test func aSuccessfulRetryClearsTheFailure() async {
        let favoriter = FakePhotoFavoriter(succeeds: false)
        let viewModel = makeViewModel(favoriter: favoriter)
        await viewModel.toggleFavorite()
        #expect(viewModel.favoriteFailure == .favorite)

        favoriter.succeeds = true
        await viewModel.toggleFavorite()

        #expect(viewModel.favoriteFailure == nil)
        #expect(viewModel.isCurrentPhotoFavorite)
        #expect(favoriter.isFavorite(identifier: "asset-0"))
    }

    // MARK: - Visual feedback

    @Test func favoritingBumpsTheAnimationTriggerAndUnfavoritingDoesNot() async {
        let viewModel = makeViewModel()

        await viewModel.toggleFavorite()
        #expect(viewModel.favoriteAnimationTrigger == 1)

        await viewModel.toggleFavorite()
        #expect(viewModel.favoriteAnimationTrigger == 1)
    }

    // MARK: - Independent of clean-up decisions

    @Test func favoriteLeavesSessionMarksCountsAndUndoUntouched() async {
        let viewModel = makeViewModel()

        await viewModel.toggleFavorite()

        #expect(viewModel.session.decisions.isEmpty)
        #expect(viewModel.session.keepCount == 0)
        #expect(viewModel.session.deleteCount == 0)
        #expect(viewModel.session.markCount == 0)
        #expect(viewModel.session.reviewedCount == 0)
        #expect(viewModel.session.canUndo == false)
        #expect(ScopeSwitchPolicy.needsConfirmation(viewModel.session) == false)
    }

    @Test func favoritingAPhotoMarkedForDeletionKeepsTheDeleteMark() async {
        let favoriter = FakePhotoFavoriter()
        let viewModel = makeViewModel(favoriter: favoriter)
        viewModel.session.setDecision(.delete, forIdentifier: "asset-0")

        await viewModel.toggleFavorite()

        #expect(viewModel.session.decision(forIdentifier: "asset-0") == .delete)
        #expect(viewModel.session.deleteCount == 1)
        #expect(viewModel.session.keepCount == 0)
        #expect(viewModel.session.markCount == 1)
        #expect(viewModel.session.undoStack.count == 1)
        #expect(favoriter.isFavorite(identifier: "asset-0"))
    }

    @Test func favoritingAPhotoMarkedAsKeptKeepsTheKeepMark() async {
        let viewModel = makeViewModel()
        viewModel.session.setDecision(.keep, forIdentifier: "asset-0")

        await viewModel.toggleFavorite()

        #expect(viewModel.session.decision(forIdentifier: "asset-0") == .keep)
        #expect(viewModel.session.keepCount == 1)
        #expect(viewModel.session.deleteCount == 0)
        #expect(viewModel.isCurrentPhotoFavorite)
    }

    @Test func markingAFavoritedPhotoForDeletionKeepsTheSystemFavorite() async {
        let favoriter = FakePhotoFavoriter()
        let viewModel = makeViewModel(favoriter: favoriter)

        await viewModel.toggleFavorite()
        viewModel.handleSwipe(.left)

        #expect(viewModel.session.decision(forIdentifier: "asset-0") == .delete)
        #expect(favoriter.isFavorite(identifier: "asset-0"))
        #expect(viewModel.session.currentIdentifier == "asset-1")
        #expect(viewModel.isCurrentPhotoFavorite == false)
    }

    @Test func favoriteDoesNotEnterUndoHistory() async {
        let viewModel = makeViewModel()
        viewModel.handleSwipe(.left)
        let undoCount = viewModel.session.undoStack.count

        await viewModel.toggleFavorite()

        #expect(viewModel.session.undoStack.count == undoCount)
        #expect(viewModel.session.undoStack.last?.assetIdentifier == "asset-0")
        #expect(viewModel.session.decision(forIdentifier: "asset-1") == .undecided)
        #expect(viewModel.isCurrentPhotoFavorite)
    }

    @Test func undoAfterFavoriteLeavesTheFavoriteInTheSystemLibrary() async {
        let favoriter = FakePhotoFavoriter()
        let viewModel = makeViewModel(favoriter: favoriter)
        viewModel.handleSwipe(.left)
        await viewModel.toggleFavorite()

        viewModel.undo()

        #expect(viewModel.session.decision(forIdentifier: "asset-0") == .undecided)
        #expect(favoriter.isFavorite(identifier: "asset-1"))
        #expect(viewModel.session.currentIndex == 0)
        #expect(viewModel.session.canUndo == false)
        #expect(viewModel.isCurrentPhotoFavorite == false)
    }

    @Test func undoBringsBackTheCurrentPhotosFavoriteState() async {
        let favoriter = FakePhotoFavoriter()
        let viewModel = makeViewModel(favoriter: favoriter)
        await viewModel.toggleFavorite()
        #expect(viewModel.isCurrentPhotoFavorite)

        viewModel.handleSwipe(.left)
        #expect(viewModel.session.currentIdentifier == "asset-1")
        #expect(viewModel.isCurrentPhotoFavorite == false)

        viewModel.undo()

        #expect(viewModel.session.currentIdentifier == "asset-0")
        #expect(viewModel.isCurrentPhotoFavorite)
    }
}
