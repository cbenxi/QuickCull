import XCTest

/// Shared plumbing for QuickCull's UI tests.
extension XCTestCase {

    /// First launch on a freshly erased simulator has to scan the seeded photo library, which can
    /// take well over ten seconds, so this is deliberately generous.
    static var startupTimeout: TimeInterval { 30 }

    /// Launches the app and answers the launch-time photo permission alert when one appears.
    /// Tags, clean-up progress and the free deletion allowance are kept in memory only, so none
    /// leaks from one test into the next: a saved delete mark would otherwise make the next test
    /// start with a non-zero count, and a spent allowance would change the copy under assertion.
    @discardableResult
    func launchQuickCull() -> XCUIApplication {
        let app = XCUIApplication()
        // Must match QuickCullApp.inMemoryTagsArgument, .inMemoryProgressArgument and
        // .inMemoryQuotaArgument; the UI test target cannot import the app.
        app.launchArguments += [
            "-UITestInMemoryTags",
            "-UITestInMemoryProgress",
            "-UITestInMemoryQuota",
        ]
        app.launch()
        grantPhotoAccessIfPrompted(app)
        return app
    }

    func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    func button(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.buttons[identifier].firstMatch
    }

    /// The app requests photo access on launch, so the system alert belongs to SpringBoard and has
    /// to be answered there. It must be tapped before anything inside the app is tapped: the first
    /// interaction with the app runs XCUITest's default interruption handler, which dismisses this
    /// alert by choosing "Don't Allow". A library that was already granted shows no alert.
    func grantPhotoAccessIfPrompted(_ app: XCUIApplication) {
        if app.tabBars.firstMatch.waitForExistence(timeout: 3) { return }

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let fragments = ["完全访问", "Full Access", "All Photos", "所有照片"]
        let deadline = Date().addingTimeInterval(10)

        while Date() < deadline {
            for fragment in fragments {
                let matches = springboard.buttons.matching(
                    NSPredicate(format: "label CONTAINS %@", fragment)
                )
                if matches.firstMatch.exists {
                    matches.firstMatch.tap()
                    _ = app.tabBars.firstMatch.waitForExistence(timeout: Self.startupTimeout)
                    return
                }
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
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
