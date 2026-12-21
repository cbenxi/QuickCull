import XCTest

/// Shared plumbing for QuickCull's UI tests.
extension XCTestCase {

    /// First launch on a freshly erased simulator has to scan the seeded photo library, which can
    /// take well over ten seconds, so this is deliberately generous.
    static var startupTimeout: TimeInterval { 30 }

    /// Launches the app and gets it to a usable state: answers the photo permission flow, and
    /// dismisses the first-run gesture hint.
    ///
    /// Tags, clean-up progress, the free deletion allowance and the first-run flags are all kept in
    /// memory only, so none leaks from one test into the next: a saved delete mark would make the
    /// next test start with a non-zero count, a spent allowance would change the copy under
    /// assertion, and a sticky onboarding flag would make the hint appear in some runs and not
    /// others.
    ///
    /// - Parameters:
    ///   - dismissesGestureHint: Pass false to leave the hint up, for tests about the hint
    ///     itself.
    ///   - onboardingSuite: When set, the first-run flags are kept in this dedicated defaults
    ///     suite instead of memory, so a relaunch in the same suite sees what the previous
    ///     launch wrote. Pass the same name to both launches of a cold-start test.
    ///   - resetsOnboarding: When true (the default) the launch starts as a first run. With a
    ///     suite, the suite is cleared first, so the first launch of a cold-start test starts
    ///     clean and its relaunch passes false. Without a suite, false falls back to the app's
    ///     real `UserDefaults.standard`.
    ///   - emptyLibrary: Pass true to make the app report an empty photo library, so the
    ///     cleanup pages reach their empty state without touching the seeded photos.
    @discardableResult
    func launchQuickCull(
        dismissesGestureHint: Bool = true,
        onboardingSuite: String? = nil,
        resetsOnboarding: Bool = true,
        emptyLibrary: Bool = false
    ) -> XCUIApplication {
        let app = XCUIApplication()
        // Must match QuickCullApp.inMemoryTagsArgument, .inMemoryProgressArgument,
        // .inMemoryQuotaArgument, .resetOnboardingArgument, .onboardingSuiteArgument and
        // .emptyLibraryArgument; the UI test target cannot import the app.
        app.launchArguments += [
            "-UITestInMemoryTags",
            "-UITestInMemoryProgress",
            "-UITestInMemoryQuota",
        ]
        if let onboardingSuite {
            app.launchArguments += ["-UITestOnboardingSuite", onboardingSuite]
        }
        if resetsOnboarding {
            app.launchArguments.append("-UITestResetOnboarding")
        }
        if emptyLibrary {
            app.launchArguments.append("-UITestEmptyLibrary")
        }
        app.launch()
        grantPhotoAccessIfPrompted(app)
        if dismissesGestureHint {
            dismissGestureHintIfPresent(app)
        }
        return app
    }

    func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    func button(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.buttons[identifier].firstMatch
    }

    /// Gets the app past the photo permission gate.
    ///
    /// The app no longer asks for photo access on launch. A first run shows `PermissionView` and
    /// waits — the system prompt appears only after its button is tapped.
    ///
    /// The interruption monitor registered here is what makes that safe. Tapping `permission.allow`
    /// brings up the SpringBoard alert, and XCUITest re-checks for interrupting elements *during*
    /// the tap it is synthesizing: it sees the new alert and, with no monitor of our own installed,
    /// hands it to the default handler, which chooses "不允许". The denial then sticks for the whole
    /// run, because simulator privacy state outlives the app. Answering it ourselves is the only
    /// way to win that race — the monitor runs before the default handler does.
    ///
    /// A library that was already granted goes straight to the tab bar and skips all of this.
    func grantPhotoAccessIfPrompted(_ app: XCUIApplication) {
        if app.tabBars.firstMatch.waitForExistence(timeout: 3) { return }

        let fragments = ["允许完全访问", "完全访问", "Allow Full Access", "Full Access", "All Photos", "所有照片"]

        // Must be installed before the tap: the tap is what raises the alert.
        let monitor = addUIInterruptionMonitor(withDescription: "Photo access alert") { element in
            for fragment in fragments {
                let matches = element.buttons.matching(
                    NSPredicate(format: "label CONTAINS %@", fragment)
                )
                if matches.firstMatch.exists {
                    matches.firstMatch.tap()
                    return true
                }
            }
            return false
        }
        defer { removeUIInterruptionMonitor(monitor) }

        let allow = app.buttons["permission.allow"].firstMatch
        if allow.waitForExistence(timeout: 5) {
            allow.tap()
        }

        // An interruption monitor only runs when the *app* is interacted with, so poking the app
        // once is what gives the monitor above its chance to answer the alert. A test that only
        // asserts after launching never interacts, and without this its monitor would never fire.
        //
        // The poke is a coordinate tap on the very top edge: blank space on the permission screen,
        // the navigation bar once the gate is past. Deliberately not `app.tap()`, which lands in
        // the middle and would dismiss the gesture hint that some tests need left up.
        if !app.tabBars.firstMatch.waitForExistence(timeout: 2) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02)).tap()
            if app.tabBars.firstMatch.waitForExistence(timeout: Self.startupTimeout) { return }
        } else {
            return
        }

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deadline = Date().addingTimeInterval(10)

        while Date() < deadline {
            if app.tabBars.firstMatch.exists { return }
            for fragment in fragments {
                let matches = springboard.buttons.matching(
                    NSPredicate(format: "label CONTAINS %@", fragment)
                )
                if matches.firstMatch.exists {
                    matches.firstMatch.tap()
                    if app.tabBars.firstMatch.waitForExistence(timeout: Self.startupTimeout) { return }
                    // Tapping SpringBoard directly answers the alert but leaves the app in the
                    // background, where it may not process the result. Bringing it back to the
                    // front makes `ContentView` re-read the status on willEnterForeground.
                    app.activate()
                    _ = app.tabBars.firstMatch.waitForExistence(timeout: Self.startupTimeout)
                    return
                }
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }

        _ = app.tabBars.firstMatch.waitForExistence(timeout: Self.startupTimeout)
    }

    /// Dismisses the first-run gesture hint if it is up.
    ///
    /// Every test that touches the card has to get past this, because the overlay covers the photo
    /// on a first run — which, with `-UITestResetOnboarding`, is every run.
    ///
    /// The overlay takes no touches itself, so this taps the card underneath: that tap dismisses
    /// the hint and, by design, does nothing else.
    func dismissGestureHintIfPresent(_ app: XCUIApplication, timeout: TimeInterval? = nil) {
        let deadline = Date().addingTimeInterval(timeout ?? Self.startupTimeout)
        let hint = element(app, "gestureHint")
        let empty = element(app, "cleanup.empty")

        // The hint appears only once the photo page has finished loading, and that first scan can
        // take well over ten seconds on a freshly erased simulator (see `startupTimeout`). A short
        // fixed wait here would return before the hint exists and leave it up, so the test's own
        // first tap would dismiss it instead of doing what the test meant.
        while Date() < deadline, !hint.exists, !empty.exists {
            // Neither appears behind the permission gate; stop waiting so a denied run still
            // skips quickly instead of stalling here first.
            if button(app, "permission.openSettings").exists { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        guard hint.exists else { return }

        element(app, "photo.card").tap()

        let dismissed = Date().addingTimeInterval(5)
        while Date() < dismissed, hint.exists {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
    }

    /// Waits for the photo cleanup screen, skipping the test when the simulator has no photos
    /// or its photo access was denied.
    func waitForCleanupScreen(
        _ app: XCUIApplication,
        timeout: TimeInterval = 20,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        let card = element(app, "photo.card")
        let empty = element(app, "cleanup.empty")
        let denied = button(app, "permission.openSettings")
        let deadline = Date().addingTimeInterval(timeout)

        while Date() < deadline {
            if card.exists { return }
            if empty.exists {
                throw XCTSkip(
                    "Simulator photo library is empty. Run Scripts/run-tests.sh or seed it with `xcrun simctl addmedia`.",
                    file: file,
                    line: line
                )
            }
            if denied.exists {
                throw XCTSkip(
                    "Photo access is denied on this simulator. Reset it with `xcrun simctl privacy reset photos com.quickcull.QuickCull` or run Scripts/run-tests.sh.",
                    file: file,
                    line: line
                )
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        XCTFail("Timed out waiting for the cleanup screen.", file: file, line: line)
    }

    /// Polls an element's accessibility label until it matches, since counts update asynchronously.
    @discardableResult
    func waitForLabel(
        _ element: XCUIElement,
        _ expected: String,
        timeout: TimeInterval = 10
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if element.exists, element.label == expected { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return false
    }

    /// Polls an element until it becomes enabled, since a button backed by a count turns enabled
    /// only once the session has recorded the decision.
    @discardableResult
    func waitForEnabled(_ element: XCUIElement, timeout: TimeInterval = 10) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if element.exists, element.isEnabled { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return false
    }
}
