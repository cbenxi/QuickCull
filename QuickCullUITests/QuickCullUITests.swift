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

    func testDoubleTapFavoritesCurrentPhoto() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        element(app, "photo.card").doubleTap()

        let badge = element(app, "photo.decisionBadge")
        XCTAssertTrue(
            badge.waitForExistence(timeout: 10),
            "No favorite badge appeared after double tapping the photo"
        )
        XCTAssertEqual(badge.label, "Favorited")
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
        XCTAssertEqual(summary.label, "2 photos marked for deletion")

        button(app, "deleteReview.done").tap()
        XCTAssertTrue(element(app, "progress.reviewed").waitForExistence(timeout: 5))
    }
}
