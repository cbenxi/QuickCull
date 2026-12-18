import Photos
import Testing
@testable import QuickCull

@Suite("PhotoCleanupViewModel")
struct PhotoCleanupViewModelTests {

    private func makeViewModel(_ count: Int = 3) -> PhotoCleanupViewModel {
        let session = CullSession(fixedIdentifiers: (0..<count).map { "asset-\($0)" })
        return PhotoCleanupViewModel(
            session: session,
            photoLibraryService: PhotoLibraryService(),
            tagStore: TagStore(userDefaults: nil)
        )
    }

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

    @Test func favoriteTogglesOnAndOff() {
        let viewModel = makeViewModel()
        viewModel.toggleFavorite()
        #expect(viewModel.session.decision(forIdentifier: "asset-0") == .favorited)
        #expect(viewModel.session.keepCount == 1)

        viewModel.toggleFavorite()
        #expect(viewModel.session.decision(forIdentifier: "asset-0") == .undecided)
        #expect(viewModel.session.keepCount == 0)
    }

    @Test func favoriteWithNoPhotosIsIgnored() {
        let viewModel = makeViewModel(0)
        viewModel.toggleFavorite()

        #expect(viewModel.session.decisions.isEmpty)
    }

    @Test func undoRevertsLastSwipeAndItsPosition() {
        let viewModel = makeViewModel()
        viewModel.handleSwipe(.left)

        viewModel.undo()

        #expect(viewModel.session.deleteCount == 0)
        #expect(viewModel.session.currentIndex == 0)
        #expect(viewModel.session.canUndo == false)
    }

    @Test func undoAfterFavoriteKeepsTheFavorite() {
        let viewModel = makeViewModel()
        viewModel.handleSwipe(.left)
        viewModel.toggleFavorite()

        viewModel.undo()

        #expect(viewModel.session.decision(forIdentifier: "asset-0") == .undecided)
        #expect(viewModel.session.decision(forIdentifier: "asset-1") == .favorited)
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
}
