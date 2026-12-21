import XCTest

final class QuickCullUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - Load

    func testCleanupScreenLoadsAfterPermissionGrant() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        XCTAssertTrue(element(app, "photo.card").waitForExistence(timeout: 5))
        XCTAssertTrue(element(app, "progress.reviewed").exists)
    }

    // MARK: - Decisions

    func testSwipeLeftMarksPhotoForDeletion() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        element(app, "photo.card").swipeLeft()

        XCTAssertTrue(
            waitForLabel(element(app, "progress.delete"), "1"),
            "Delete count did not become 1 after swiping left"
        )
    }

    func testSwipeRightMarksPhotoForDeletion() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        element(app, "photo.card").swipeRight()

        XCTAssertTrue(
            waitForLabel(element(app, "progress.delete"), "1"),
            "Delete count did not become 1 after swiping right"
        )
    }

    func testSwipeUpMarksPhotoAsKept() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        element(app, "photo.card").swipeUp()

        XCTAssertTrue(
            waitForLabel(element(app, "progress.keep"), "1"),
            "Keep count did not become 1 after swiping up"
        )
    }

    // MARK: - Favorites (PRD 5.5)

    /// Favorites are written to the system photo library, not to the clean-up session, so the
    /// photo keeps no keep or delete mark and the counts stay at zero.
    func testDoubleTapFavoritesCurrentPhoto() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        let card = element(app, "photo.card")
        let favoriteBadge = element(app, "photo.favoriteBadge")
        XCTAssertTrue(clearFavoriteOnCurrentPhoto(app), "Could not clear a leftover favorite")

        card.doubleTap()

        XCTAssertTrue(
            favoriteBadge.waitForExistence(timeout: 10),
            "No favorite badge appeared after double tapping the photo"
        )
        XCTAssertEqual(favoriteBadge.label, "已收藏")
        XCTAssertFalse(
            element(app, "photo.decisionBadge").exists,
            "Favoriting the photo also marked it as kept or deleted"
        )
        XCTAssertEqual(element(app, "progress.keep").label, "0")
        XCTAssertEqual(element(app, "progress.delete").label, "0")

        // Put the simulator's photo library back the way it was found.
        card.doubleTap()
        XCTAssertTrue(
            favoriteBadge.waitForNonExistence(timeout: 10),
            "Double tapping again did not remove the favorite"
        )
    }

    // MARK: - Undo

    func testMultiStepUndoWalksBackEachDecision() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        let card = element(app, "photo.card")
        let deleteCount = element(app, "progress.delete")

        for expected in ["1", "2", "3"] {
            card.swipeLeft()
            XCTAssertTrue(
                waitForLabel(deleteCount, expected),
                "Delete count did not reach \(expected)"
            )
        }

        let undo = button(app, "toolbar.undo")
        for expected in ["2", "1", "0"] {
            XCTAssertTrue(undo.waitForExistence(timeout: 5))
            undo.tap()
            XCTAssertTrue(
                waitForLabel(deleteCount, expected),
                "Undo did not bring the delete count back to \(expected)"
            )
        }
    }

    // MARK: - Delete review

    func testDeleteReviewSheetListsMarkedPhotos() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        let card = element(app, "photo.card")
        let deleteCount = element(app, "progress.delete")

        card.swipeLeft()
        XCTAssertTrue(waitForLabel(deleteCount, "1"))
        card.swipeLeft()
        XCTAssertTrue(waitForLabel(deleteCount, "2"))

        button(app, "toolbar.deleteReview").tap()

        let summary = element(app, "deleteReview.count")
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertEqual(summary.label, "2 张照片待删除")

        button(app, "deleteReview.done").tap()
        XCTAssertTrue(element(app, "progress.reviewed").waitForExistence(timeout: 5))
    }

    func testDeleteReviewButtonIsDisabledUntilSomethingIsMarked() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        let reviewButton = button(app, "toolbar.deleteReview")
        XCTAssertTrue(
            reviewButton.waitForExistence(timeout: 5),
            "The delete review button should stay in the toolbar even with nothing marked"
        )
        XCTAssertFalse(reviewButton.isEnabled, "It should be disabled while the count is zero")

        let card = element(app, "photo.card")
        card.swipeLeft()
        XCTAssertTrue(waitForLabel(element(app, "progress.delete"), "1"))

        XCTAssertTrue(
            waitForEnabled(reviewButton),
            "Marking a photo should enable the delete review button"
        )
    }

    func testDeleteReviewFullImageOpensAndCloses() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        let card = element(app, "photo.card")
        card.swipeLeft()
        XCTAssertTrue(waitForLabel(element(app, "progress.delete"), "1"))

        button(app, "toolbar.deleteReview").tap()

        let summary = element(app, "deleteReview.count")
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertTrue(
            element(app, "deleteReview.notice").waitForExistence(timeout: 5),
            "The 最近删除 notice should be pinned to the bottom of the sheet"
        )

        app.buttons["deleteReview.thumbnail"].firstMatch.tap()
        XCTAssertTrue(
            element(app, "deleteReview.fullImage").waitForExistence(timeout: 5),
            "Tapping a thumbnail should open the full-size overlay"
        )

        button(app, "deleteReview.fullImage.close").tap()
        XCTAssertTrue(
            summary.waitForExistence(timeout: 5),
            "Closing the overlay should return to the grid"
        )
        XCTAssertEqual(summary.label, "1 张照片待删除")

        button(app, "deleteReview.done").tap()
        XCTAssertTrue(element(app, "progress.reviewed").waitForExistence(timeout: 5))
    }

    func testDeleteReviewFullImageCanUnmark() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        let card = element(app, "photo.card")
        card.swipeLeft()
        XCTAssertTrue(waitForLabel(element(app, "progress.delete"), "1"))
        card.swipeLeft()
        XCTAssertTrue(waitForLabel(element(app, "progress.delete"), "2"))

        button(app, "toolbar.deleteReview").tap()

        let summary = element(app, "deleteReview.count")
        XCTAssertTrue(summary.waitForExistence(timeout: 5))

        app.buttons["deleteReview.thumbnail"].firstMatch.tap()
        XCTAssertTrue(element(app, "deleteReview.fullImage").waitForExistence(timeout: 5))

        button(app, "deleteReview.fullImage.unmark").tap()

        XCTAssertTrue(
            waitForLabel(summary, "1 张照片待删除"),
            "Unmarking from the full image should drop the photo and return to the grid"
        )
    }
}

extension XCTestCase {
    /// Clears a favorite left on the photo on screen, so a test starts from a known state.
    ///
    /// Favorites are saved to the simulator's photo library and outlive the app, unlike the marks
    /// and flags that launch arguments reset. Without this, a favorite left behind by an earlier
    /// test would make the next test's double tap clear it instead of setting it.
    ///
    /// - Returns: true when there was no favorite to clear, or the cleared favorite disappeared.
    @discardableResult
    func clearFavoriteOnCurrentPhoto(_ app: XCUIApplication) -> Bool {
        let badge = element(app, "photo.favoriteBadge")
        guard badge.exists else { return true }
        element(app, "photo.card").doubleTap()
        return badge.waitForNonExistence(timeout: 10)
    }
}
