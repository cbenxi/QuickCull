import XCTest

/// Tag edits are not part of the undo history (see `TagStore`). Undo only reverses the last cleanup
/// decision, so a tag on a photo must survive the swipe on that photo and the undo that follows it.
final class UndoTagUITests: XCTestCase {

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - Tags and undo

    func testUndoingSwipeKeepsTagOnOriginalPhoto() throws {
        let app = launchQuickCull()
        try waitForCleanupScreen(app)

        let reviewed = element(app, "progress.reviewed")
        XCTAssertTrue(reviewed.waitForExistence(timeout: 5))
        // The label reads "reviewed / total". Parse the total so the test can tell which photo count it runs with.
        guard
            let total = reviewed.label.components(separatedBy: "/").last
                .flatMap({ Int($0.trimmingCharacters(in: .whitespaces)) })
        else {
            XCTFail("Unexpected progress label: \(reviewed.label)")
            return
        }
        // The swipe has to move to a different photo, so the library needs at least two.
        guard total > 1 else {
            throw XCTSkip("Simulator photo library needs at least two photos for this test.")
        }

        let tagName = "UndoTag"
        let chip = element(app, "tag.chip")
        let deleteCount = element(app, "progress.delete")

        // 1. Add a tag to the current photo.
        button(app, "tag.add").tap()
        let field = element(app, "tag.field")
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Tag input field did not appear")
        field.typeText(tagName)
        button(app, "tag.submit").tap()

        XCTAssertTrue(chip.waitForExistence(timeout: 5), "Tag chip did not appear after adding the tag")
        XCTAssertEqual(chip.label, tagName)

        // 2. Swipe the tagged photo to mark it for deletion. The app moves on to an untagged photo.
        element(app, "photo.card").swipeLeft()

        XCTAssertTrue(
            waitForLabel(deleteCount, "1"),
            "Delete count did not become 1 after swiping left"
        )
        XCTAssertTrue(
            chip.waitForNonExistence(timeout: 5),
            "The tag is still shown on the next photo, so the app did not move to another photo"
        )

        // 3. Undo the swipe.
        let undo = button(app, "toolbar.undo")
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "Undo button did not appear after swiping")
        undo.tap()

        // 4. The delete count is back to 0, the original photo is shown again, and its tag is still there.
        XCTAssertTrue(
            waitForLabel(deleteCount, "0"),
            "Undo did not bring the delete count back to 0"
        )
        XCTAssertTrue(
            waitForLabel(reviewed, "0 / \(total)"),
            "Undo did not restore the reviewed count"
        )
        XCTAssertTrue(
            chip.waitForExistence(timeout: 5),
            "Tag disappeared after undo, or undo did not return to the tagged photo"
        )
        XCTAssertEqual(chip.label, tagName)
    }
}
