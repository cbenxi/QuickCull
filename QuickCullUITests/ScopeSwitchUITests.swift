import XCTest

/// Covers the bottom scope button on the photo and video pages, and the confirmation that appears
/// before a scope switch clears marks.
final class ScopeSwitchUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// The bottom scope button on whichever page is on screen. TabView can keep the other page in
    /// the accessibility tree, so only a hittable match counts. Returns nil if none appears in time.
    private func bottomScopeButton(_ app: XCUIApplication, timeout: TimeInterval = 10) -> XCUIElement? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let visible = app.buttons.matching(identifier: "bottom.scope").allElementsBoundByIndex
                .first(where: { $0.isHittable })
            if let visible { return visible }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return nil
    }

    /// The bottom bar button opens the same scope sheet as the top-left toolbar button.
    func testPhotoBottomBarButtonOpensScopeSheet() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        guard let scope = bottomScopeButton(app) else {
            return XCTFail("The bottom scope button is missing")
        }

        scope.tap()

        XCTAssertTrue(
            app.navigationBars["选择清理范围"].waitForExistence(timeout: 5),
            "The scope selection sheet did not open"
        )
    }

    /// With marks on the page, switching scope asks first. 取消 keeps the marks. 继续 clears them.
    func testScopeSwitchWithMarksAsksBeforeClearing() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        element(app, "photo.card").swipeLeft()
        let deleteCount = element(app, "progress.delete")
        XCTAssertTrue(waitForLabel(deleteCount, "1"), "The swipe did not mark the photo")

        let alert = app.alerts["切换范围会清空当前 1 项标记，是否继续？"]

        guard let firstScope = bottomScopeButton(app) else {
            return XCTFail("The bottom scope button is missing")
        }
        firstScope.tap()
        XCTAssertTrue(app.navigationBars["选择清理范围"].waitForExistence(timeout: 5))
        button(app, "scope.row.allPhotos").tap()

        XCTAssertTrue(alert.waitForExistence(timeout: 5), "No confirmation appeared before clearing marks")
        alert.buttons["取消"].tap()

        XCTAssertTrue(
            waitForLabel(deleteCount, "1"),
            "Cancelling the confirmation changed the delete count"
        )

        guard let secondScope = bottomScopeButton(app) else {
            return XCTFail("The bottom scope button disappeared after cancelling")
        }
        secondScope.tap()
        XCTAssertTrue(app.navigationBars["选择清理范围"].waitForExistence(timeout: 5))
        button(app, "scope.row.allPhotos").tap()

        XCTAssertTrue(alert.waitForExistence(timeout: 5), "No confirmation appeared on the second attempt")
        alert.buttons["继续"].tap()

        XCTAssertTrue(
            waitForLabel(deleteCount, "0"),
            "Confirming the switch did not clear the marks"
        )
    }

    /// The video page has the same bottom button, and its sheet lists videos only.
    /// The button sits in the bottom bar whether or not the library has videos, so this holds for
    /// both the video list and the empty state.
    func testVideoBottomBarButtonOpensVideoOnlyScopeSheet() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        app.tabBars.buttons["视频"].tap()

        guard let scope = bottomScopeButton(app) else {
            return XCTFail("The video page has no bottom scope button")
        }

        scope.tap()

        XCTAssertTrue(
            app.navigationBars["选择清理范围"].waitForExistence(timeout: 5),
            "The scope selection sheet did not open from the video page"
        )
        XCTAssertTrue(button(app, "scope.row.allVideos").exists)
        XCTAssertFalse(button(app, "scope.row.allPhotos").exists, "The video sheet offers photo-only scopes")
    }
}
