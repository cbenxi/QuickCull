import Testing
@testable import QuickCull

/// Records the identifiers it was asked to delete and returns a fixed result. Never touches PhotoKit.
@MainActor
private final class FakePhotoDeleter: PhotoDeleting {
    var result: Bool
    private(set) var requests: [[String]] = []

    init(result: Bool = true) {
        self.result = result
    }

    func delete(identifiers: [String]) async -> Bool {
        requests.append(identifiers)
        return result
    }
}

@Suite("DeleteReviewViewModel")
@MainActor
struct DeleteReviewViewModelTests {

    private func makeSession(_ count: Int = 4) -> CullSession {
        CullSession(fixedIdentifiers: (0..<count).map { "asset-\($0)" })
    }

    @Test func confirmSendsMarkedIdentifiersToDeleter() async {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-1")
        session.setDecision(.delete, forIdentifier: "asset-3")
        let deleter = FakePhotoDeleter(result: true)
        let viewModel = DeleteReviewViewModel(session: session, deleter: deleter)

        let deleted = await viewModel.confirmDeletion()

        #expect(deleted)
        #expect(deleter.requests == [["asset-1", "asset-3"]])
    }

    @Test func successfulDeleteClearsMarks() async {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.keep, forIdentifier: "asset-1")
        let viewModel = DeleteReviewViewModel(session: session, deleter: FakePhotoDeleter(result: true))

        _ = await viewModel.confirmDeletion()

        #expect(session.deleteCount == 0)
        #expect(session.deletedIdentifiers.isEmpty)
        #expect(session.decision(forIdentifier: "asset-1") == .keep)
    }

    @Test func failedDeleteKeepsMarks() async {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.delete, forIdentifier: "asset-2")
        let viewModel = DeleteReviewViewModel(session: session, deleter: FakePhotoDeleter(result: false))

        let deleted = await viewModel.confirmDeletion()

        #expect(deleted == false)
        #expect(session.deleteCount == 2)
        #expect(session.deletedIdentifiers == ["asset-0", "asset-2"])
    }

    @Test func emptySelectionDoesNotCallDeleter() async {
        let session = makeSession()
        session.setDecision(.keep, forIdentifier: "asset-0")
        let deleter = FakePhotoDeleter(result: true)
        let viewModel = DeleteReviewViewModel(session: session, deleter: deleter)

        let deleted = await viewModel.confirmDeletion()

        #expect(deleted == false)
        #expect(deleter.requests.isEmpty)
    }

    @Test func unmarkClearsOnePhotoWithoutDeleting() {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.delete, forIdentifier: "asset-1")
        let deleter = FakePhotoDeleter(result: true)
        let viewModel = DeleteReviewViewModel(session: session, deleter: deleter)

        viewModel.unmark("asset-0")

        #expect(session.decision(forIdentifier: "asset-0") == .undecided)
        #expect(session.deletedIdentifiers == ["asset-1"])
        #expect(deleter.requests.isEmpty)
    }

    @Test func unmarkIsUndoable() {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        let viewModel = DeleteReviewViewModel(session: session, deleter: FakePhotoDeleter())

        viewModel.unmark("asset-0")
        #expect(session.decision(forIdentifier: "asset-0") == .undecided)

        _ = session.undo()
        #expect(session.decision(forIdentifier: "asset-0") == .delete)
    }

    @Test func isDeletingIsFalseAfterConfirmFinishes() async {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        let viewModel = DeleteReviewViewModel(session: session, deleter: FakePhotoDeleter(result: false))

        _ = await viewModel.confirmDeletion()

        #expect(viewModel.isDeleting == false)
    }

    // MARK: - Deletion outcome

    @Test func successfulDeleteReportsHowManyWereDeleted() async {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.delete, forIdentifier: "asset-2")
        session.setDecision(.keep, forIdentifier: "asset-1")
        let viewModel = DeleteReviewViewModel(session: session, deleter: FakePhotoDeleter(result: true))

        _ = await viewModel.confirmDeletion()

        #expect(viewModel.outcome == .succeeded(count: 2))
    }

    @Test func failedDeleteReportsFailureAndKeepsMarks() async {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.delete, forIdentifier: "asset-3")
        let viewModel = DeleteReviewViewModel(session: session, deleter: FakePhotoDeleter(result: false))

        _ = await viewModel.confirmDeletion()

        #expect(viewModel.outcome == .failed)
        #expect(session.deletedIdentifiers == ["asset-0", "asset-3"])
    }

    @Test func outcomeIsNilBeforeAnyDeletion() {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        let viewModel = DeleteReviewViewModel(session: session, deleter: FakePhotoDeleter())

        #expect(viewModel.outcome == nil)
    }

    @Test func clearingOutcomeRemovesIt() async {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        let viewModel = DeleteReviewViewModel(session: session, deleter: FakePhotoDeleter(result: true))

        _ = await viewModel.confirmDeletion()
        #expect(viewModel.outcome != nil)

        viewModel.clearOutcome()
        #expect(viewModel.outcome == nil)
    }

    @Test func emptySelectionReportsNoOutcome() async {
        let session = makeSession()
        session.setDecision(.keep, forIdentifier: "asset-0")
        let viewModel = DeleteReviewViewModel(session: session, deleter: FakePhotoDeleter(result: true))

        _ = await viewModel.confirmDeletion()

        #expect(viewModel.outcome == nil)
    }

    @Test func unmarkFromFullImageRemovesPhotoFromList() {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.delete, forIdentifier: "asset-1")
        let viewModel = DeleteReviewViewModel(session: session, deleter: FakePhotoDeleter())

        viewModel.unmark("asset-1")

        #expect(session.deletedIdentifiers == ["asset-0"])
        #expect(viewModel.outcome == nil)
    }
}
