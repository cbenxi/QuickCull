import XCTest

/// Covers gestures that QuickCullUITests does not reach: the downward keep swipe, the single tap
/// that hides the controls, and which decisions can be undone.
final class GestureUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testSwipeDownMarksPhotoAsKept() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        element(app, "photo.card").swipeDown()

        XCTAssertTrue(
            waitForLabel(element(app, "progress.keep"), "1"),
            "Keep count did not become 1 after swiping down"
        )
    }

    /// Keep marks are not undoable (PRD 5.4). Undo after a keep must revert only the earlier delete
    /// and leave the keep in place.
    func testUndoAfterKeepOnlyRevertsTheDelete() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        let card = element(app, "photo.card")
        let deleteCount = element(app, "progress.delete")
        let keepCount = element(app, "progress.keep")

        card.swipeLeft()
        XCTAssertTrue(waitForLabel(deleteCount, "1"), "The swipe left did not mark the photo")

        card.swipeUp()
        XCTAssertTrue(waitForLabel(keepCount, "1"), "The swipe up did not keep the next photo")

        let undo = button(app, "toolbar.undo")
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "No undo button after a delete")
        undo.tap()

        XCTAssertTrue(
            waitForLabel(deleteCount, "0"),
            "Undo did not revert the delete mark"
        )
        XCTAssertTrue(
            waitForLabel(keepCount, "1"),
            "Undo changed the keep mark, which is not in the undo history"
        )
    }

    /// Favorites are not undoable, so a favorite alone leaves no undo button.
    func testFavoriteDoesNotEnterUndoHistory() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        let card = element(app, "photo.card")
        let favoriteBadge = element(app, "photo.favoriteBadge")
        XCTAssertTrue(clearFavoriteOnCurrentPhoto(app), "Could not clear a leftover favorite")

        card.doubleTap()

        XCTAssertTrue(favoriteBadge.waitForExistence(timeout: 10), "No favorite badge appeared")
        XCTAssertEqual(favoriteBadge.label, "已收藏")

        XCTAssertFalse(
            button(app, "toolbar.undo").exists,
            "An undo button appeared after a favorite, which is not in the undo history"
        )
        XCTAssertFalse(
            element(app, "photo.decisionBadge").exists,
            "Favoriting the photo also marked it as kept or deleted"
        )

        // Put the simulator's photo library back the way it was found.
        card.doubleTap()
        XCTAssertTrue(
            favoriteBadge.waitForNonExistence(timeout: 10),
            "Double tapping again did not remove the favorite"
        )
    }

    /// A single tap hides the progress bar, the bottom bar and the toolbar. A second tap brings
    /// them back.
    func testSingleTapTogglesFullscreenControls() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        let card = element(app, "photo.card")
        let reviewed = element(app, "progress.reviewed")
        let settings = button(app, "toolbar.settings")
        XCTAssertTrue(reviewed.waitForExistence(timeout: 5))
        XCTAssertTrue(settings.waitForExistence(timeout: 5))

        card.tap()

        XCTAssertTrue(
            reviewed.waitForNonExistence(timeout: 5),
            "The progress bar stayed visible after a single tap"
        )
        XCTAssertFalse(settings.isHittable, "The toolbar stayed visible in fullscreen")
        XCTAssertFalse(
            element(app, "bottom.scope").exists,
            "The bottom bar stayed visible in fullscreen"
        )

        card.tap()

        XCTAssertTrue(
            reviewed.waitForExistence(timeout: 5),
            "The progress bar did not come back after a second tap"
        )
        XCTAssertTrue(
            settings.waitForExistence(timeout: 5) && settings.isHittable,
            "The toolbar did not come back after a second tap"
        )
    }
}
