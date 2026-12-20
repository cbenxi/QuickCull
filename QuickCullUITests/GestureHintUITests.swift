import XCTest

/// Covers the one-off swipe hint overlay (PRD section 16.1).
///
/// Every test here launches with `dismissesGestureHint: false`, since the helper's normal job is to
/// get it out of the way.
final class GestureHintUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testHintAppearsOnAFirstRun() throws {
        let app = launchQuickCull(dismissesGestureHint: false)
        try waitForCleanupScreen(app)

        XCTAssertTrue(
            element(app, "gestureHint").waitForExistence(timeout: 5),
            "The gesture hint did not appear on a first run"
        )
    }

    func testTappingDismissesTheHint() throws {
        let app = launchQuickCull(dismissesGestureHint: false)
        try waitForCleanupScreen(app)

        let hint = element(app, "gestureHint")
        XCTAssertTrue(hint.waitForExistence(timeout: 5))

        element(app, "photo.card").tap()

        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline, hint.exists {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        XCTAssertFalse(hint.exists, "Tapping did not dismiss the gesture hint")
    }

    /// The fastest way out of the hint is to do what it describes, and that swipe has to count.
    /// The overlay takes no touches at all, which is what makes this work.
    func testSwipingDismissesTheHintAndStillMarksThePhoto() throws {
        let app = launchQuickCull(dismissesGestureHint: false)
        try waitForCleanupScreen(app)

        let hint = element(app, "gestureHint")
        XCTAssertTrue(hint.waitForExistence(timeout: 5))

        element(app, "photo.card").swipeLeft()

        XCTAssertTrue(
            waitForLabel(element(app, "progress.delete"), "1"),
            "The swipe that dismissed the hint was swallowed instead of marking the photo"
        )

        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline, hint.exists {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        XCTAssertFalse(hint.exists, "Swiping did not dismiss the gesture hint")
    }

    /// One flag for both pages: the swipes are the same, so it is taught once.
    func testTheHintDoesNotReappearOnTheVideoPage() throws {
        let app = launchQuickCull(dismissesGestureHint: false)
        try waitForCleanupScreen(app)

        let hint = element(app, "gestureHint")
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
        element(app, "photo.card").tap()

        let dismissed = Date().addingTimeInterval(5)
        while Date() < dismissed, hint.exists {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        XCTAssertFalse(hint.exists)

        app.tabBars.buttons["视频"].tap()

        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        XCTAssertFalse(
            hint.exists,
            "The hint came back on the video page; both pages share one flag"
        )
    }

    /// The bottom bar no longer carries a permanent hint line — the overlay replaced it.
    func testTheBottomBarHasNoPermanentHintText() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        XCTAssertFalse(
            app.staticTexts["左右滑删除 · 上下滑保留 · 双击收藏"].exists,
            "The permanent gesture hint text is still in the bottom bar"
        )
    }
}
