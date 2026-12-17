import Testing
@testable import QuickCull

@Suite("CullSession")
struct CullSessionTests {

    private func makeSession(_ count: Int = 3) -> CullSession {
        CullSession(fixedIdentifiers: (0..<count).map { "asset-\($0)" })
    }

    // MARK: - Initial state

    @Test func startsEmpty() {
        let session = makeSession(2)
        #expect(session.totalCount == 2)
        #expect(session.reviewedCount == 0)
        #expect(session.keepCount == 0)
        #expect(session.deleteCount == 0)
        #expect(session.currentIndex == 0)
        #expect(session.currentIdentifier == "asset-0")
        #expect(session.currentAsset == nil)
        #expect(session.canUndo == false)
    }

    @Test func sessionWithoutAnySourceHasZeroCount() {
        let session = CullSession()
        #expect(session.totalCount == 0)
        #expect(session.currentIdentifier == nil)
        #expect(session.currentAsset == nil)
    }

    // MARK: - Identifier lookup

    @Test func identifierLookupIsBoundsChecked() {
        let session = makeSession(2)
        #expect(session.identifier(at: 0) == "asset-0")
        #expect(session.identifier(at: 1) == "asset-1")
        #expect(session.identifier(at: 2) == nil)
        #expect(session.identifier(at: -1) == nil)
    }

    // MARK: - Decisions

    @Test func setDecisionRecordsStateAndEnablesUndo() {
        let session = makeSession(2)
        session.setDecision(.delete, forIdentifier: "asset-0")

        #expect(session.decision(forIdentifier: "asset-0") == .delete)
        #expect(session.deleteCount == 1)
        #expect(session.reviewedCount == 1)
        #expect(session.canUndo)
        #expect(session.undoStack.count == 1)
        #expect(session.undoStack[0].newDecision == .delete)
    }

    @Test func countsTrackEachDecisionKind() {
        let session = makeSession(4)
        session.setDecision(.keep, forIdentifier: "asset-0")
        session.setDecision(.favorited, forIdentifier: "asset-1")
        session.setDecision(.delete, forIdentifier: "asset-2")

        #expect(session.keepCount == 2) // favorited photos are kept, not deleted
        #expect(session.deleteCount == 1)
        #expect(session.reviewedCount == 3)
        #expect(session.totalCount == 4)
    }

    // MARK: - Undo

    @Test func undoOnEmptyStackReturnsNil() {
        let session = makeSession(2)
        #expect(session.undo() == nil)
        #expect(session.decisions.isEmpty)
    }

    @Test func undoRestoresPreviousDecisionAndIndex() {
        let session = makeSession(3)
        session.moveToIndex(2)
        session.setDecision(.delete, forIdentifier: "asset-2")
        session.moveToIndex(1)

        let action = session.undo()

        #expect(action?.assetIdentifier == "asset-2")
        #expect(action?.previousDecision == .undecided)
        #expect(session.decision(forIdentifier: "asset-2") == .undecided)
        #expect(session.currentIndex == 2)
        #expect(session.canUndo == false)
    }

    @Test func undoUnwindsDeleteMarksInReverseOrderAndKeepsOtherDecisions() {
        let session = makeSession(3)
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.keep, forIdentifier: "asset-1")
        session.setDecision(.delete, forIdentifier: "asset-2")

        _ = session.undo()
        #expect(session.decision(forIdentifier: "asset-2") == .undecided)
        #expect(session.decision(forIdentifier: "asset-1") == .keep)

        _ = session.undo()
        #expect(session.decision(forIdentifier: "asset-0") == .undecided)
        #expect(session.decision(forIdentifier: "asset-1") == .keep)
        #expect(session.canUndo == false)
    }

    @Test func undoOfRepeatedDeleteRestoresIntermediateState() {
        let session = makeSession(1)
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.undecided, forIdentifier: "asset-0")

        _ = session.undo()
        #expect(session.decision(forIdentifier: "asset-0") == .delete)

        _ = session.undo()
        #expect(session.decision(forIdentifier: "asset-0") == .undecided)
    }

    @Test func redundantUndecidedChangeKeepsUndoHistory() {
        let session = makeSession(1)
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.undecided, forIdentifier: "asset-0")
        session.setDecision(.undecided, forIdentifier: "asset-0")

        _ = session.undo()
        #expect(session.decision(forIdentifier: "asset-0") == .delete)
    }

    @Test func keepIsNotUndoable() {
        let session = makeSession(2)
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.keep, forIdentifier: "asset-1")

        _ = session.undo()

        #expect(session.decision(forIdentifier: "asset-0") == .undecided)
        #expect(session.decision(forIdentifier: "asset-1") == .keep)
        #expect(session.canUndo == false)
    }

    @Test func favoriteIsNotUndoable() {
        let session = makeSession(2)
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.favorited, forIdentifier: "asset-1")

        _ = session.undo()

        #expect(session.decision(forIdentifier: "asset-0") == .undecided)
        #expect(session.decision(forIdentifier: "asset-1") == .favorited)
        #expect(session.canUndo == false)
    }

    @Test func keepOnPendingDeleteMakesThatDeleteUnundoable() {
        let session = makeSession(2)
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.delete, forIdentifier: "asset-1")
        session.setDecision(.favorited, forIdentifier: "asset-0")

        _ = session.undo()

        #expect(session.decision(forIdentifier: "asset-1") == .undecided)
        #expect(session.decision(forIdentifier: "asset-0") == .favorited)
        #expect(session.canUndo == false)
    }

    // MARK: - Navigation

    @Test func advanceSkipsDecidedAssets() {
        let session = makeSession(4)
        session.setDecision(.delete, forIdentifier: "asset-1")

        session.advanceToNextUndecided()

        #expect(session.currentIndex == 2)
    }

    @Test func advanceWrapsAroundToUndecidedBehind() {
        let session = makeSession(3)
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.delete, forIdentifier: "asset-2")
        session.moveToIndex(2)

        session.advanceToNextUndecided()

        #expect(session.currentIndex == 1)
    }

    @Test func advanceStaysPutWhenEverythingIsReviewed() {
        let session = makeSession(2)
        session.setDecision(.keep, forIdentifier: "asset-0")
        session.setDecision(.delete, forIdentifier: "asset-1")
        session.moveToIndex(1)

        session.advanceToNextUndecided()

        #expect(session.currentIndex == 1)
    }

    @Test func advanceOnSingleAssetIsNoOp() {
        let session = makeSession(1)
        session.setDecision(.keep, forIdentifier: "asset-0")

        session.advanceToNextUndecided()

        #expect(session.currentIndex == 0)
    }

    @Test func advanceOnEmptySessionIsNoOp() {
        let session = CullSession()
        session.advanceToNextUndecided()
        #expect(session.currentIndex == 0)
    }

    @Test func moveToIndexIgnoresOutOfRangeValues() {
        let session = makeSession(2)
        session.moveToIndex(1)
        session.moveToIndex(5)
        #expect(session.currentIndex == 1)

        session.moveToIndex(-1)
        #expect(session.currentIndex == 1)
    }

    // MARK: - Cleanup

    @Test func removeDeletedAssetsClearsDecisionsAndUndoHistory() {
        let session = makeSession(3)
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.delete, forIdentifier: "asset-1")
        session.setDecision(.delete, forIdentifier: "asset-2")

        session.removeDeletedAssets(["asset-0", "asset-2"])

        #expect(session.decision(forIdentifier: "asset-0") == .undecided)
        #expect(session.decision(forIdentifier: "asset-2") == .undecided)
        #expect(session.decision(forIdentifier: "asset-1") == .delete)
        #expect(session.undoStack.count == 1)
        #expect(session.undoStack.first?.assetIdentifier == "asset-1")
    }

    @Test func resetClearsSessionState() {
        let session = makeSession(2)
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.moveToIndex(1)

        session.reset()

        #expect(session.decisions.isEmpty)
        #expect(session.undoStack.isEmpty)
        #expect(session.currentIndex == 0)
        #expect(session.canUndo == false)
    }

    // MARK: - Library changes

    @Test func reconcileDropsMarksAndUndoEntriesForPhotosThatAreGone() {
        let session = makeSession(3)
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.keep, forIdentifier: "asset-1")
        session.setDecision(.delete, forIdentifier: "asset-2")

        session.reconcile(previous: ["asset-0", "asset-1", "asset-2"], current: ["asset-1", "asset-2"])

        #expect(session.decision(forIdentifier: "asset-0") == .undecided)
        #expect(session.decision(forIdentifier: "asset-1") == .keep)
        #expect(session.decision(forIdentifier: "asset-2") == .delete)
        #expect(session.undoStack.map(\.assetIdentifier) == ["asset-2"])
    }

    @Test func reconcileKeepsCurrentPhotoAtItsNewIndexWhenEarlierPhotoIsRemoved() {
        let session = makeSession(3)
        session.moveToIndex(2)

        session.reconcile(previous: ["asset-0", "asset-1", "asset-2"], current: ["asset-1", "asset-2"])

        #expect(session.currentIndex == 1)
    }

    @Test func reconcileMovesToNextPhotoWhenCurrentPhotoIsRemoved() {
        let session = makeSession(4)
        session.moveToIndex(1)
        let current = ["asset-0", "asset-2", "asset-3"]

        session.reconcile(previous: ["asset-0", "asset-1", "asset-2", "asset-3"], current: current)

        #expect(session.currentIndex == 1)
        #expect(current[session.currentIndex] == "asset-2")
    }

    @Test func reconcileMovesToPreviousPhotoWhenLastCurrentPhotoIsRemoved() {
        let session = makeSession(3)
        session.moveToIndex(2)

        session.reconcile(previous: ["asset-0", "asset-1", "asset-2"], current: ["asset-0", "asset-1"])

        #expect(session.currentIndex == 1)
    }

    @Test func reconcileKeepsCurrentPhotoWhenNewPhotoIsInsertedBeforeIt() {
        let session = makeSession(2)
        session.moveToIndex(1)

        session.reconcile(previous: ["asset-0", "asset-1"], current: ["new", "asset-0", "asset-1"])

        #expect(session.currentIndex == 2)
    }

    @Test func reconcileMovesUndoEntryWithItsPhotoSoUndoStillRestoresIt() {
        let session = makeSession(3)
        session.moveToIndex(2)
        session.setDecision(.delete, forIdentifier: "asset-2")

        session.reconcile(previous: ["asset-0", "asset-1", "asset-2"], current: ["asset-2"])

        #expect(session.undoStack.first?.index == 0)
        _ = session.undo()
        #expect(session.decision(forIdentifier: "asset-2") == .undecided)
        #expect(session.currentIndex == 0)
    }

    @Test func reconcileWithNoPhotosLeftClearsMarksAndUndo() {
        let session = makeSession(2)
        session.moveToIndex(1)
        session.setDecision(.delete, forIdentifier: "asset-1")

        session.reconcile(previous: ["asset-0", "asset-1"], current: [])

        #expect(session.currentIndex == 0)
        #expect(session.decisions.isEmpty)
        #expect(session.canUndo == false)
    }
}
