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

        XCTAssertTrue(
            waitForDisappearance(of: hint),
            "Tapping did not dismiss the gesture hint"
        )
    }

    /// AC2: the hint goes away on a tap anywhere, not only on the photo. The progress bar has no
    /// gesture of its own, so this only passes when the first tap is caught page-wide.
    func testTappingTheProgressBarDismissesTheHint() throws {
        let app = launchQuickCull(dismissesGestureHint: false)
        try waitForCleanupScreen(app)

        let hint = element(app, "gestureHint")
        XCTAssertTrue(hint.waitForExistence(timeout: 5))

        let reviewed = element(app, "progress.reviewed")
        XCTAssertTrue(reviewed.waitForExistence(timeout: 5))
        reviewed.tap()

        XCTAssertTrue(
            waitForDisappearance(of: hint),
            "Tapping the progress bar did not dismiss the gesture hint"
        )
        // A single tap on the photo toggles fullscreen; the tap that dismissed the hint must not
        // have done the same.
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        XCTAssertTrue(
            element(app, "progress.reviewed").exists,
            "The tap that dismissed the hint also hid the progress bar"
        )
    }

    /// AC2: the bottom bar is part of "anywhere", and a tap on one of its controls follows the
    /// same rule as a tap on the photo — the first interaction only dismisses the hint. The scope
    /// sheet must wait for the next tap.
    func testTappingTheBottomBarDismissesTheHintWithoutOpeningTheScopeSheet() throws {
        let app = launchQuickCull(dismissesGestureHint: false)
        try waitForCleanupScreen(app)

        let hint = element(app, "gestureHint")
        XCTAssertTrue(hint.waitForExistence(timeout: 5))

        let scope = button(app, "bottom.scope")
        XCTAssertTrue(scope.waitForExistence(timeout: 5), "The bottom scope button is missing")

        // While the hint is up a tap catcher covers the bottom bar, so tap the spot directly: a
        // coordinate tap lands under the finger regardless of what sits on top of the bar.
        scope.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        XCTAssertTrue(
            waitForDisappearance(of: hint),
            "Tapping the bottom bar did not dismiss the gesture hint"
        )

        // Give a sheet that should not open time to present before ruling it out.
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        XCTAssertFalse(
            app.navigationBars["选择清理范围"].exists,
            "The tap that dismissed the hint also opened the scope sheet"
        )

        // The bottom bar works again once the hint is gone.
        XCTAssertTrue(
            waitForHittable(button(app, "bottom.scope")),
            "The bottom scope button stayed out of reach"
        )
        button(app, "bottom.scope").tap()
        XCTAssertTrue(
            app.navigationBars["选择清理范围"].waitForExistence(timeout: 5),
            "The scope button stopped working after the hint was dismissed"
        )
    }

    /// AC2: the toolbar is part of "anywhere" too. A tap on a toolbar button while the hint is up
    /// only dismisses the hint; the settings sheet waits for the next tap.
    func testTappingAToolbarButtonDismissesTheHintWithoutOpeningSettings() throws {
        let app = launchQuickCull(dismissesGestureHint: false)
        try waitForCleanupScreen(app)

        let hint = element(app, "gestureHint")
        XCTAssertTrue(hint.waitForExistence(timeout: 5))

        let settings = button(app, "toolbar.settings")
        XCTAssertTrue(settings.waitForExistence(timeout: 5), "The settings button is missing")
        settings.tap()

        XCTAssertTrue(
            waitForDisappearance(of: hint),
            "Tapping a toolbar button did not dismiss the gesture hint"
        )

        // Give a sheet that should not open time to present before ruling it out.
        RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        XCTAssertFalse(
            app.navigationBars["设置"].exists,
            "The tap that dismissed the hint also opened the settings sheet"
        )

        // The toolbar works again once the hint is gone.
        button(app, "toolbar.settings").tap()
        XCTAssertTrue(
            app.navigationBars["设置"].waitForExistence(timeout: 5),
            "The settings button stopped working after the hint was dismissed"
        )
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

        XCTAssertTrue(
            waitForDisappearance(of: hint),
            "Swiping did not dismiss the gesture hint"
        )
    }

    /// One flag for both pages: the swipes are the same, so it is taught once.
    func testTheHintDoesNotReappearOnTheVideoPage() throws {
        let app = launchQuickCull(dismissesGestureHint: false)
        try waitForCleanupScreen(app)

        let hint = element(app, "gestureHint")
        XCTAssertTrue(hint.waitForExistence(timeout: 5))
        element(app, "photo.card").tap()

        XCTAssertTrue(waitForDisappearance(of: hint))

        app.tabBars.buttons["视频"].tap()

        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        XCTAssertFalse(
            hint.exists,
            "The hint came back on the video page; both pages share one flag"
        )
    }

    /// The flag is written to `UserDefaults`, so a cold start has to skip the hint, not merely a
    /// freshly opened view. Every other test here passes `-UITestResetOnboarding`, whose flags
    /// live in memory and so cannot tell persistence from a first run; this one points the app at
    /// a dedicated defaults suite, clears it on the first launch, and relaunches against the same
    /// suite without the reset (AC5).
    func testTheHintStaysDismissedAfterAColdRelaunch() throws {
        let suite = "QuickCullUITests.GestureHintPersistence"

        let first = launchQuickCull(dismissesGestureHint: false, onboardingSuite: suite)
        try waitForCleanupScreen(first)

        let hint = element(first, "gestureHint")
        XCTAssertTrue(
            hint.waitForExistence(timeout: 5),
            "The hint did not appear on the clean first launch"
        )

        element(first, "photo.card").tap()
        XCTAssertTrue(waitForDisappearance(of: hint), "Tapping did not dismiss the gesture hint")

        // The app is about to be killed rather than backgrounded; give the defaults write a
        // moment to reach disk first.
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        first.terminate()

        let relaunched = launchQuickCull(
            dismissesGestureHint: false,
            onboardingSuite: suite,
            resetsOnboarding: false
        )
        try waitForCleanupScreen(relaunched)

        // A flag that did not survive would have put the hint up together with the first card,
        // so waiting a little past the card's appearance is enough to call its absence a pass.
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        XCTAssertFalse(
            element(relaunched, "gestureHint").exists,
            "The gesture hint came back after a cold relaunch; the flag did not survive"
        )
    }

    /// Nothing to swipe means nothing to demonstrate: with no photo in scope the overlay must
    /// stay away, even on a first run with the flag unseen (AC7).
    func testTheHintDoesNotAppearWhenTheLibraryIsEmpty() {
        // Onboarding is still reset here, so the empty library is the only thing holding the hint back.
        let app = launchQuickCull(dismissesGestureHint: false, emptyLibrary: true)

        let empty = element(app, "cleanup.empty")
        XCTAssertTrue(
            empty.waitForExistence(timeout: Self.startupTimeout),
            "An empty library did not reach the empty state"
        )

        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        XCTAssertFalse(
            element(app, "gestureHint").exists,
            "The gesture hint appeared where there is no photo to swipe"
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

    /// Polls until the element is gone, since dismissal is animated.
    private func waitForDisappearance(of element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline, element.exists {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return !element.exists
    }

    /// Polls until the element reports hittable again, since the bottom bar becomes reachable only
    /// once the hint's dismissal has been applied.
    private func waitForHittable(_ element: XCUIElement, timeout: TimeInterval = 5) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if element.exists, element.isHittable { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return false
    }
}
