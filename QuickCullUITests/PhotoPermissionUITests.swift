import XCTest

final class PhotoPermissionUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Working through the permission screen replaces it with the cleanup UI.
    func testGrantingPhotoAccessDismissesPermissionGate() throws {
        let app = launchQuickCull()

        XCTAssertTrue(
            app.tabBars.firstMatch.waitForExistence(timeout: Self.startupTimeout),
            "The cleanup tab bar never appeared after photo access was granted"
        )
        XCTAssertFalse(button(app, "permission.openSettings").exists)
    }

    /// The app explains itself before it asks (PRD section 16.1).
    ///
    /// Launching without `grantPhotoAccessIfPrompted` is the whole point here: nothing taps
    /// anything, so if the app still requested access on launch, the SpringBoard alert would be on
    /// screen and the in-app button would not be reachable.
    ///
    /// Skipped when the simulator has already granted access, because then there is no gate to
    /// show. `Scripts/run-tests.sh` erases the device first, so a full run does exercise this.
    func testPermissionScreenAppearsBeforeAnySystemPrompt() throws {
        let app = XCUIApplication()
        app.launchArguments += [
            "-UITestInMemoryTags",
            "-UITestInMemoryProgress",
            "-UITestInMemoryQuota",
            "-UITestResetOnboarding",
        ]
        app.launch()

        if app.tabBars.firstMatch.waitForExistence(timeout: 3) {
            throw XCTSkip("Photo access was already granted on this simulator, so no gate appears.")
        }

        let allow = button(app, "permission.allow")
        XCTAssertTrue(
            allow.waitForExistence(timeout: 10),
            "The permission explanation screen did not appear before the system prompt"
        )
        XCTAssertTrue(allow.isHittable, "The explanation button is blocked, probably by a system alert")

        let fragments = ["允许完全访问", "完全访问", "Allow Full Access", "Full Access", "All Photos", "所有照片"]

        // Installed before the tap, because the tap is what raises the alert and XCUITest looks for
        // interrupting elements mid-tap. Without this, the default handler answers "不允许" first
        // and the denial sticks for the rest of the run. See UITestSupport for the full story.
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

        // Only now does the system prompt belong on screen.
        allow.tap()

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deadline = Date().addingTimeInterval(10)
        var tapped = false

        while Date() < deadline, !tapped {
            // The monitor may have answered it already, which is just as good.
            if app.tabBars.firstMatch.exists {
                tapped = true
                break
            }
            for fragment in fragments {
                let matches = springboard.buttons.matching(
                    NSPredicate(format: "label CONTAINS %@", fragment)
                )
                if matches.firstMatch.exists {
                    matches.firstMatch.tap()
                    tapped = true
                    break
                }
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }

        XCTAssertTrue(tapped, "Tapping 允许访问照片 did not bring up the system prompt")
        XCTAssertTrue(
            app.tabBars.firstMatch.waitForExistence(timeout: Self.startupTimeout),
            "Granting access from the explanation screen did not reach the cleanup UI"
        )
    }
}
