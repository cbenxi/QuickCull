import Testing
@testable import QuickCull

/// Records the identifiers it was asked to delete and returns a fixed result. Never touches PhotoKit.
@MainActor
private final class FakePhotoDeleter: PhotoDeleting {
    var result: Bool
    /// How many of the requested assets to report as actually removed. nil means "all of them",
    /// which is the ordinary case; set it to model identifiers that no longer resolve.
    var deletedCount: Int?
    private(set) var requests: [[String]] = []

    init(result: Bool = true, deletedCount: Int? = nil) {
        self.result = result
        self.deletedCount = deletedCount
    }

    func delete(identifiers: [String]) async -> DeletionResult {
        requests.append(identifiers)
        guard result else { return .failed }
        return .succeeded(deletedCount ?? identifiers.count)
    }
}

@Suite("DeleteReviewViewModel")
@MainActor
struct DeleteReviewViewModelTests {

    private func makeSession(_ count: Int = 4) -> CullSession {
        CullSession(fixedIdentifiers: (0..<count).map { "asset-\($0)" })
    }

    /// Memory-only quota by default, so spending in one test cannot reach another.
    private func makeViewModel(
        session: CullSession,
        deleter: PhotoDeleting,
        quota: DeletionQuota? = nil
    ) -> DeleteReviewViewModel {
        DeleteReviewViewModel(
            session: session,
            deleter: deleter,
            quota: quota ?? DeletionQuota(userDefaults: nil)
        )
    }

    @Test func confirmSendsMarkedIdentifiersToDeleter() async {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-1")
        session.setDecision(.delete, forIdentifier: "asset-3")
        let deleter = FakePhotoDeleter(result: true)
        let viewModel = makeViewModel(session: session, deleter: deleter)

        let deleted = await viewModel.confirmDeletion()

        #expect(deleted)
        #expect(deleter.requests == [["asset-1", "asset-3"]])
    }

    @Test func successfulDeleteClearsMarks() async {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.keep, forIdentifier: "asset-1")
        let viewModel = makeViewModel(session: session, deleter: FakePhotoDeleter(result: true))

        _ = await viewModel.confirmDeletion()

        #expect(session.deleteCount == 0)
        #expect(session.deletedIdentifiers.isEmpty)
        #expect(session.decision(forIdentifier: "asset-1") == .keep)
    }

    @Test func failedDeleteKeepsMarks() async {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.delete, forIdentifier: "asset-2")
        let viewModel = makeViewModel(session: session, deleter: FakePhotoDeleter(result: false))

        let deleted = await viewModel.confirmDeletion()

        #expect(deleted == false)
        #expect(session.deleteCount == 2)
        #expect(session.deletedIdentifiers == ["asset-0", "asset-2"])
    }

    @Test func emptySelectionDoesNotCallDeleter() async {
        let session = makeSession()
        session.setDecision(.keep, forIdentifier: "asset-0")
        let deleter = FakePhotoDeleter(result: true)
        let viewModel = makeViewModel(session: session, deleter: deleter)

        let deleted = await viewModel.confirmDeletion()

        #expect(deleted == false)
        #expect(deleter.requests.isEmpty)
    }

    @Test func unmarkClearsOnePhotoWithoutDeleting() {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.delete, forIdentifier: "asset-1")
        let deleter = FakePhotoDeleter(result: true)
        let viewModel = makeViewModel(session: session, deleter: deleter)

        viewModel.unmark("asset-0")

        #expect(session.decision(forIdentifier: "asset-0") == .undecided)
        #expect(session.deletedIdentifiers == ["asset-1"])
        #expect(deleter.requests.isEmpty)
    }

    @Test func unmarkIsUndoable() {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        let viewModel = makeViewModel(session: session, deleter: FakePhotoDeleter())

        viewModel.unmark("asset-0")
        #expect(session.decision(forIdentifier: "asset-0") == .undecided)

        _ = session.undo()
        #expect(session.decision(forIdentifier: "asset-0") == .delete)
    }

    @Test func isDeletingIsFalseAfterConfirmFinishes() async {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        let viewModel = makeViewModel(session: session, deleter: FakePhotoDeleter(result: false))

        _ = await viewModel.confirmDeletion()

        #expect(viewModel.isDeleting == false)
    }

    // MARK: - Deletion outcome

    @Test func successfulDeleteReportsHowManyWereDeleted() async {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.delete, forIdentifier: "asset-2")
        session.setDecision(.keep, forIdentifier: "asset-1")
        let viewModel = makeViewModel(session: session, deleter: FakePhotoDeleter(result: true))

        _ = await viewModel.confirmDeletion()

        #expect(viewModel.outcome == .succeeded(count: 2))
    }

    @Test func failedDeleteReportsFailureAndKeepsMarks() async {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.delete, forIdentifier: "asset-3")
        let viewModel = makeViewModel(session: session, deleter: FakePhotoDeleter(result: false))

        _ = await viewModel.confirmDeletion()

        #expect(viewModel.outcome == .failed)
        #expect(session.deletedIdentifiers == ["asset-0", "asset-3"])
    }

    @Test func outcomeIsNilBeforeAnyDeletion() {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        let viewModel = makeViewModel(session: session, deleter: FakePhotoDeleter())

        #expect(viewModel.outcome == nil)
    }

    @Test func clearingOutcomeRemovesIt() async {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        let viewModel = makeViewModel(session: session, deleter: FakePhotoDeleter(result: true))

        _ = await viewModel.confirmDeletion()
        #expect(viewModel.outcome != nil)

        viewModel.clearOutcome()
        #expect(viewModel.outcome == nil)
    }

    @Test func emptySelectionReportsNoOutcome() async {
        let session = makeSession()
        session.setDecision(.keep, forIdentifier: "asset-0")
        let viewModel = makeViewModel(session: session, deleter: FakePhotoDeleter(result: true))

        _ = await viewModel.confirmDeletion()

        #expect(viewModel.outcome == nil)
    }

    @Test func unmarkFromFullImageRemovesPhotoFromList() {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.delete, forIdentifier: "asset-1")
        let viewModel = makeViewModel(session: session, deleter: FakePhotoDeleter())

        viewModel.unmark("asset-1")

        #expect(session.deletedIdentifiers == ["asset-0"])
        #expect(viewModel.outcome == nil)
    }

    // MARK: - Free allowance (PRD section 16.8)

    @Test func aSuccessfulDeletionSpendsTheAllowance() async {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.delete, forIdentifier: "asset-2")
        let quota = DeletionQuota(userDefaults: nil)
        let viewModel = makeViewModel(
            session: session,
            deleter: FakePhotoDeleter(result: true),
            quota: quota
        )

        _ = await viewModel.confirmDeletion()

        #expect(quota.usedCount == 2)
        #expect(quota.remaining == DeletionQuota.freeLimit - 2)
    }

    /// The most common reason a delete reports failure is that the user tapped Cancel in the system
    /// prompt. Their photos are still there, so the allowance must be untouched.
    @Test func aFailedDeletionCostsNothing() async {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        let quota = DeletionQuota(userDefaults: nil)
        let viewModel = makeViewModel(
            session: session,
            deleter: FakePhotoDeleter(result: false),
            quota: quota
        )

        _ = await viewModel.confirmDeletion()

        #expect(viewModel.outcome == .failed)
        #expect(quota.usedCount == 0)
        #expect(quota.remaining == DeletionQuota.freeLimit)
    }

    @Test func confirmingWithNothingMarkedCostsNothing() async {
        let quota = DeletionQuota(userDefaults: nil)
        let viewModel = makeViewModel(
            session: makeSession(),
            deleter: FakePhotoDeleter(result: true),
            quota: quota
        )

        _ = await viewModel.confirmDeletion()

        #expect(quota.usedCount == 0)
    }

    /// The first release counts but does not gate: an exhausted allowance still deletes.
    @Test func anExhaustedAllowanceDoesNotBlockDeletion() async {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        let quota = DeletionQuota(userDefaults: nil)
        quota.record(deleted: DeletionQuota.freeLimit)
        let deleter = FakePhotoDeleter(result: true)
        let viewModel = makeViewModel(session: session, deleter: deleter, quota: quota)

        let deleted = await viewModel.confirmDeletion()

        #expect(deleted, "An exhausted allowance blocked a deletion")
        #expect(deleter.requests == [["asset-0"]])
        #expect(viewModel.outcome == .succeeded(count: 1))
        #expect(quota.statusText == "免费额度已用完")
    }

    /// A photo removed in the Photos app before this session caught up is no longer there to
    /// delete. The request succeeds, but it removed fewer photos than it asked for — and the user
    /// must not be charged for the ones that were already gone.
    @Test func onlyAssetsActuallyRemovedAreCharged() async {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.delete, forIdentifier: "asset-1")
        session.setDecision(.delete, forIdentifier: "asset-2")
        let quota = DeletionQuota(userDefaults: nil)
        // Three were marked, but only one still resolved by the time the deleter ran.
        let deleter = FakePhotoDeleter(result: true, deletedCount: 1)
        let viewModel = makeViewModel(session: session, deleter: deleter, quota: quota)

        _ = await viewModel.confirmDeletion()

        #expect(quota.usedCount == 1, "Charged for photos this request did not delete")
        #expect(viewModel.outcome == .succeeded(count: 1))
    }

    /// Every marked photo was already gone. Nothing was deleted, so nothing is charged — even
    /// though the request itself succeeded.
    @Test func aDeletionThatRemovedNothingCostsNothing() async {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        let quota = DeletionQuota(userDefaults: nil)
        let deleter = FakePhotoDeleter(result: true, deletedCount: 0)
        let viewModel = makeViewModel(session: session, deleter: deleter, quota: quota)

        let deleted = await viewModel.confirmDeletion()

        #expect(deleted)
        #expect(quota.usedCount == 0)
        #expect(quota.remaining == DeletionQuota.freeLimit)
    }
}
