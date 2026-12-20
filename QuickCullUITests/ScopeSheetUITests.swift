import XCTest

/// Covers the rebuilt scope sheet: the sort control at the top, and the tick on the scope in
/// effect (PRD section 16.9).
///
/// Deliberately does not assert on the year or album groups. What they contain depends on the
/// simulator's photo library, so an assertion there would fail for reasons that have nothing to do
/// with the code. `ScopeCatalogTests` covers the grouping itself.
final class ScopeSheetUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func openScopeSheet(_ app: XCUIApplication, timeout: TimeInterval = 10) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let visible = app.buttons.matching(identifier: "bottom.scope").allElementsBoundByIndex
                .first(where: { $0.isHittable })
            if let visible {
                visible.tap()
                return app.navigationBars["选择清理范围"].waitForExistence(timeout: 5)
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return false
    }

    /// Switching the sort order takes effect in place: it keeps every mark, so there is nothing to
    /// confirm and no reason to send the user back to re-open the sheet.
    func testSortControlSwitchesWithoutClosingTheSheet() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        XCTAssertTrue(openScopeSheet(app), "The scope sheet did not open")

        // Queried by label on purpose: a segmented Picker renders its own segment controls, so an
        // identifier put on the Picker would collapse them and one put on the Text inside never
        // reaches them. See the note on `sortPicker`.
        let oldestFirst = app.buttons["最旧优先"].firstMatch
        XCTAssertTrue(oldestFirst.waitForExistence(timeout: 5), "The sort control is missing")

        oldestFirst.tap()

        XCTAssertTrue(
            app.navigationBars["选择清理范围"].exists,
            "Changing the sort order closed the sheet"
        )
        XCTAssertTrue(oldestFirst.isSelected, "The chosen sort order is not shown as selected")
    }

    /// The scope in effect is ticked, so the user can tell where they are. Before this, the sheet
    /// tracked a selection it never drew.
    func testTheScopeInEffectIsMarkedAsSelected() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        XCTAssertTrue(openScopeSheet(app), "The scope sheet did not open")

        let allPhotos = button(app, "scope.row.allPhotos")
        XCTAssertTrue(allPhotos.waitForExistence(timeout: 5), "所有照片 is missing from the sheet")
        XCTAssertEqual(
            allPhotos.value as? String,
            "已选中",
            "The default scope is not marked as the one in effect"
        )
    }

    /// Every row states how much is in it, which is often what decides the choice.
    func testScopeRowsShowTheirAssetCount() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        XCTAssertTrue(openScopeSheet(app), "The scope sheet did not open")

        let allPhotos = button(app, "scope.row.allPhotos")
        XCTAssertTrue(allPhotos.waitForExistence(timeout: 5), "所有照片 is missing from the sheet")
        XCTAssertTrue(
            allPhotos.label.contains("（"),
            "The row shows no count: \(allPhotos.label)"
        )
    }

    /// The system-album group starts collapsed and its rows must still be reachable once opened.
    ///
    /// This is the case that catches an `accessibilityIdentifier` placed on the `DisclosureGroup`
    /// itself: the group would swallow its album rows into one element and the tap below would find
    /// nothing, while a human tapping the same screen would see it work.
    func testSystemAlbumsExpandToReachableRows() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        XCTAssertTrue(openScopeSheet(app), "The scope sheet did not open")

        let toggle = element(app, "scope.systemAlbums.toggle")
        guard toggle.waitForExistence(timeout: 5) else {
            throw XCTSkip("This simulator library has no system albums to show.")
        }

        let albumRows = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@", "scope.row.album.")
        )
        XCTAssertEqual(albumRows.count, 0, "The system album group did not start collapsed")

        toggle.tap()

        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline, albumRows.count == 0 {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        XCTAssertGreaterThan(
            albumRows.count,
            0,
            "Expanding 系统相册 exposed no selectable album rows"
        )
    }
}
