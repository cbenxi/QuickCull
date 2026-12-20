import XCTest

/// Covers the free deletion allowance shown in the delete review sheet (PRD section 16.8).
///
/// Launching through `launchQuickCull()` passes `-UITestInMemoryQuota`, so every test starts with
/// the full allowance and nothing carries over between them.
///
/// Spending the allowance is not covered here. Doing so means confirming a real deletion, which
/// goes through a SpringBoard prompt and really removes the seeded photos — poisoning every later
/// test in the run. `DeleteReviewViewModelTests` covers that path against a fake deleter instead.
final class DeletionQuotaUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func openDeleteReview(_ app: XCUIApplication) throws {
        try waitForCleanupScreen(app)

        element(app, "photo.card").swipeLeft()
        XCTAssertTrue(
            waitForLabel(element(app, "progress.delete"), "1"),
            "The swipe did not mark a photo"
        )

        button(app, "toolbar.deleteReview").tap()
        XCTAssertTrue(
            element(app, "deleteReview.count").waitForExistence(timeout: 5),
            "The delete review sheet did not open"
        )
    }

    /// The allowance is on screen while the user is still deciding — not sprung on them at the
    /// moment they confirm, after the work is already done.
    func testRemainingAllowanceIsVisibleWhileReviewing() throws {
        let app = launchQuickCull()
        try openDeleteReview(app)

        let quota = element(app, "deleteReview.quota")
        XCTAssertTrue(
            quota.waitForExistence(timeout: 5),
            "The remaining allowance is not shown in the delete review sheet"
        )
        XCTAssertEqual(quota.label, "免费额度剩余 150 张")
    }

    /// The allowance sits alongside the 最近删除 notice, both pinned to the bottom.
    func testAllowanceAndRecentlyDeletedNoticeAreBothPinned() throws {
        let app = launchQuickCull()
        try openDeleteReview(app)

        XCTAssertTrue(
            element(app, "deleteReview.notice").waitForExistence(timeout: 5),
            "The 最近删除 notice is missing"
        )
        XCTAssertTrue(
            element(app, "deleteReview.quota").exists,
            "The allowance is missing from the same bottom strip"
        )
    }

    /// Marking more photos does not spend anything: the allowance tracks deletions, not marks.
    func testMarkingMorePhotosDoesNotSpendTheAllowance() throws {
        let app = launchQuickCull()
        try openDeleteReview(app)

        XCTAssertEqual(element(app, "deleteReview.quota").label, "免费额度剩余 150 张")
        button(app, "deleteReview.done").tap()

        let card = element(app, "photo.card")
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.swipeLeft()
        XCTAssertTrue(waitForLabel(element(app, "progress.delete"), "2"))

        button(app, "toolbar.deleteReview").tap()
        let quota = element(app, "deleteReview.quota")
        XCTAssertTrue(quota.waitForExistence(timeout: 5))
        XCTAssertEqual(
            quota.label,
            "免费额度剩余 150 张",
            "Marking photos spent the allowance; only deleting should"
        )
    }
}
