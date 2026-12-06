import XCTest

final class PhotoPermissionUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// Granting the launch-time photo alert replaces the permission screen with the cleanup UI.
    func testGrantingPhotoAccessDismissesPermissionGate() throws {
        let app = launchQuickCull()

        XCTAssertTrue(
            app.tabBars.firstMatch.waitForExistence(timeout: Self.startupTimeout),
            "The cleanup tab bar never appeared after photo access was granted"
        )
        XCTAssertFalse(button(app, "permission.openSettings").exists)
    }
}
