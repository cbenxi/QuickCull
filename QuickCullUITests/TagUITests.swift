import XCTest

/// Locks in the current tag behavior on the photo page: several tags per photo, removing one tag,
/// ignoring blank and duplicate names, and keeping tags separate for each photo.
final class TagUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - Adding

    func testAddingTagShowsOneChip() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        addTag("旅行", in: app)

        XCTAssertTrue(waitForTagLabels(app, ["旅行"]), "添加后应只出现一个标签“旅行”")
    }

    func testPhotoKeepsMultipleTags() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        addTag("旅行", in: app)
        addTag("家人", in: app)

        XCTAssertTrue(
            waitForTagLabels(app, ["旅行", "家人"]),
            "同一张照片添加第二个标签后，两个标签都应保留"
        )
    }

    func testBlankAndDuplicateTagsAreNotAdded() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        addTag("旅行", in: app)

        addTag("", in: app)
        addTag("   ", in: app)
        XCTAssertTrue(waitForTagLabels(app, ["旅行"]), "空白标签不应新增")

        addTag(" 旅行 ", in: app)
        XCTAssertTrue(waitForTagLabels(app, ["旅行"]), "去掉首尾空格后与已有标签重复，不应新增")
    }

    // MARK: - Removing

    func testRemovingOneTagKeepsTheOther() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        addTag("旅行", in: app)
        addTag("家人", in: app)
        XCTAssertTrue(waitForTagLabels(app, ["旅行", "家人"]))

        let removeTravel = app.buttons["删除标签 旅行"]
        XCTAssertTrue(removeTravel.waitForExistence(timeout: 5), "“旅行”标签应有删除按钮")
        removeTravel.tap()

        XCTAssertTrue(waitForTagLabels(app, ["家人"]), "删除“旅行”后只应剩下“家人”")
        XCTAssertFalse(app.buttons["删除标签 旅行"].exists)
        XCTAssertTrue(app.buttons["删除标签 家人"].exists)
    }

    // MARK: - Isolation

    func testTagsDoNotCarryOverToNextPhoto() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        addTag("旅行", in: app)
        XCTAssertTrue(waitForTagLabels(app, ["旅行"]))

        // Left swipe marks this photo for deletion and moves on to the next one.
        element(app, "photo.card").swipeLeft()
        XCTAssertTrue(
            waitForLabel(element(app, "progress.delete"), "1"),
            "左滑后应把第一张照片标记为待删除"
        )

        XCTAssertTrue(
            waitForTagLabels(app, []),
            "翻到下一张照片后，标签列表应为空"
        )
        XCTAssertTrue(button(app, "tag.add").exists)
    }

    // MARK: - Helpers

    /// Opens the inline field, types `name`, and submits it with the checkmark button.
    /// Waits until the field closes again so the next step sees the settled state.
    private func addTag(_ name: String, in app: XCUIApplication) {
        let addButton = button(app, "tag.add")
        XCTAssertTrue(addButton.waitForExistence(timeout: 5), "没有找到“添加标签”按钮")
        addButton.tap()

        let field = element(app, "tag.field")
        XCTAssertTrue(field.waitForExistence(timeout: 5), "点击“添加标签”后应出现输入框")
        field.tap()
        if !name.isEmpty {
            field.typeText(name)
        }

        button(app, "tag.submit").tap()
        XCTAssertTrue(
            button(app, "tag.add").waitForExistence(timeout: 5),
            "提交后输入框应关闭，并回到“添加标签”按钮"
        )
    }

    /// Labels of every visible tag chip, sorted so the comparison does not depend on layout order.
    private func tagLabels(_ app: XCUIApplication) -> [String] {
        app.descendants(matching: .any)
            .matching(identifier: "tag.chip")
            .allElementsBoundByIndex
            .map(\.label)
            .sorted()
    }

    /// Polls until the chips show exactly `expected`, since chip updates are asynchronous.
    @discardableResult
    private func waitForTagLabels(
        _ app: XCUIApplication,
        _ expected: [String],
        timeout: TimeInterval = 5
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        let wanted = expected.sorted()
        while Date() < deadline {
            if tagLabels(app) == wanted { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return false
    }
}
