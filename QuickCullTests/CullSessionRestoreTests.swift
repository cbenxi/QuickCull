import Foundation
import Testing
@testable import QuickCull

/// Covers saving clean-up progress and restoring it on a cold start: reconciling saved marks
/// against the library, finding the position again, and leaving undo history behind.
@Suite("CullSession restore")
@MainActor
struct CullSessionRestoreTests {

    // MARK: - Helpers

    private func makeSession(
        _ count: Int = 5,
        kind: CullSessionKind = .photos,
        store: CullProgressStoring? = nil
    ) -> CullSession {
        CullSession(
            fixedIdentifiers: (0..<count).map { "asset-\($0)" },
            kind: kind,
            progressStore: store
        )
    }

    /// Saves are queued to the end of the run loop turn, so tests wait one turn before reading.
    private func waitForSave() async {
        await Task.yield()
    }

    private func savedRecord(
        _ store: CullProgressStoring,
        _ kind: CullSessionKind = .photos
    ) -> CullProgressRecord? {
        store.load()?[kind]
    }

    // MARK: - Round trip

    @Test func marksAndPositionAreSavedAfterAChange() async throws {
        let store = InMemoryCullProgressStore()
        let session = makeSession(5, store: store)
        session.applyScope(nil, scope: .allPhotos())

        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.keep, forIdentifier: "asset-1")
        session.moveToIndex(2)
        await waitForSave()

        let record = try #require(savedRecord(store))
        #expect(record.marks["asset-0"] == "delete")
        #expect(record.marks["asset-1"] == "keep")
        #expect(record.scope == .allPhotos())
        #expect(record.sortOrder == .newestFirst)
        #expect(record.positionAnchors.first == "asset-2")
    }

    @Test func undecidedMarksAreNotWritten() async throws {
        let store = InMemoryCullProgressStore()
        let session = makeSession(3, store: store)
        session.applyScope(nil, scope: .allPhotos())

        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.undecided, forIdentifier: "asset-0")
        await waitForSave()

        let record = try #require(savedRecord(store))
        #expect(record.marks.isEmpty)
    }

    @Test func aSessionWithoutAStoreNeverWrites() async {
        let store = InMemoryCullProgressStore()
        let session = makeSession(3)
        session.setDecision(.delete, forIdentifier: "asset-0")
        await waitForSave()

        #expect(store.load() == nil)
    }

    /// Nothing is written before the page has a scope, so a half-loaded page cannot replace a
    /// usable record with an empty one.
    @Test func nothingIsWrittenBeforeTheScopeIsKnown() async {
        let store = InMemoryCullProgressStore()
        let session = makeSession(3, store: store)

        session.setDecision(.delete, forIdentifier: "asset-0")
        await waitForSave()

        #expect(store.load() == nil)
    }

    // MARK: - Undo history does not cross a launch

    @Test func restoreLeavesUndoUnavailable() {
        let session = makeSession(3)
        session.setDecision(.delete, forIdentifier: "asset-0")
        #expect(session.canUndo == true)

        session.restore(marks: ["asset-1": "delete"], positionAnchors: ["asset-1"])

        #expect(session.canUndo == false)
        #expect(session.undoStack.isEmpty)
        #expect(session.decision(forIdentifier: "asset-1") == .delete)
    }

    @Test func undoHistoryIsNeverWrittenToTheFile() async throws {
        let store = InMemoryCullProgressStore()
        let session = makeSession(3, store: store)
        session.applyScope(nil, scope: .allPhotos())

        session.setDecision(.delete, forIdentifier: "asset-0")
        await waitForSave()

        // The record holds marks, scope, sort order and anchors — and nothing resembling history.
        let record = try #require(savedRecord(store))
        let encoded = try JSONEncoder().encode(record)
        let json = try #require(String(data: encoded, encoding: .utf8))
        #expect(!json.contains("undo"))
        #expect(!json.contains("previousDecision"))
    }

    // MARK: - Cold start reconciliation

    /// 50 marks saved, 20 of those photos deleted elsewhere while the app was closed: 30 survive.
    @Test func marksForPhotosDeletedWhileClosedAreDropped() {
        let session = CullSession(fixedIdentifiers: (0..<30).map { "asset-\($0)" })

        var marks: [String: String] = [:]
        for index in 0..<50 { marks["asset-\(index)"] = "delete" }

        let survived = session.restore(marks: marks, positionAnchors: ["asset-0"])

        #expect(survived == true)
        #expect(session.deleteCount == 30)
        #expect(session.decisions.count == 30)
        #expect(session.decision(forIdentifier: "asset-35") == .undecided)
    }

    @Test func marksForPhotosOutsideTheCurrentScopeAreDropped() {
        let session = makeSession(3)
        let survived = session.restore(
            marks: ["asset-0": "delete", "elsewhere-1": "delete"],
            positionAnchors: ["asset-0"]
        )

        #expect(survived == true)
        #expect(session.decisions.count == 1)
        #expect(session.decision(forIdentifier: "asset-0") == .delete)
    }

    @Test func restoringNothingLeavesAFreshSession() {
        let session = makeSession(3)
        let survived = session.restore(marks: [:], positionAnchors: [])

        #expect(survived == false)
        #expect(session.decisions.isEmpty)
        #expect(session.reviewedCount == 0)
        #expect(session.currentIndex == 0)
    }

    @Test func everySavedMarkKindIsRestored() {
        let session = makeSession(4)
        session.restore(
            marks: ["asset-0": "delete", "asset-1": "keep"],
            positionAnchors: ["asset-0"]
        )

        #expect(session.decision(forIdentifier: "asset-0") == .delete)
        #expect(session.decision(forIdentifier: "asset-1") == .keep)
        #expect(session.deleteCount == 1)
        #expect(session.keepCount == 1)
    }

    /// Files written while favorites were still a clean-up decision hold `"favorited"` entries.
    /// Favorites now live in the system photo library (PRD 5.5), so that entry is skipped on its
    /// own and the rest of the page's marks still come back.
    @Test func legacyFavoritedMarkIsSkippedWithoutLosingTheRest() {
        let session = makeSession(4)
        let survived = session.restore(
            marks: ["asset-0": "delete", "asset-1": "keep", "asset-2": "favorited"],
            positionAnchors: ["asset-0"]
        )

        #expect(survived)
        #expect(session.decision(forIdentifier: "asset-0") == .delete)
        #expect(session.decision(forIdentifier: "asset-1") == .keep)
        #expect(session.decision(forIdentifier: "asset-2") == .undecided)
        #expect(session.deleteCount == 1)
        #expect(session.keepCount == 1)
        #expect(session.markCount == 2)
    }

    /// A value this build does not understand is skipped on its own rather than failing the restore.
    @Test func unknownMarkValueIsSkippedWithoutLosingTheRest() {
        let session = makeSession(3)
        let survived = session.restore(
            marks: ["asset-0": "delete", "asset-1": "archived", "asset-2": "keep"],
            positionAnchors: ["asset-0"]
        )

        #expect(survived == true)
        #expect(session.decisions.count == 2)
        #expect(session.decision(forIdentifier: "asset-1") == .undecided)
        #expect(session.decision(forIdentifier: "asset-2") == .keep)
    }

    @Test func restoreReplacesAnyMarksTheSessionAlreadyHeld() {
        let session = makeSession(3)
        session.setDecision(.delete, forIdentifier: "asset-2")

        session.restore(marks: ["asset-0": "keep"], positionAnchors: ["asset-0"])

        #expect(session.decision(forIdentifier: "asset-2") == .undecided)
        #expect(session.decision(forIdentifier: "asset-0") == .keep)
    }

    // MARK: - Position

    @Test func positionLandsOnTheSavedPhotoWhenItStillExists() {
        let session = makeSession(5)
        session.restore(marks: [:], positionAnchors: ["asset-3", "asset-4", "asset-2"])
        #expect(session.currentIdentifier == "asset-3")
    }

    @Test func positionFallsToTheNextAnchorWhenTheCurrentPhotoIsGone() {
        let session = makeSession(5)
        session.restore(marks: [:], positionAnchors: ["gone-1", "asset-4", "asset-2"])
        #expect(session.currentIdentifier == "asset-4")
    }

    @Test func positionFallsToTheFirstPhotoWhenEveryAnchorIsGone() {
        let session = makeSession(3)
        session.restore(marks: [:], positionAnchors: ["gone-1", "gone-2"])
        #expect(session.currentIndex == 0)
    }

    @Test func emptyAnchorsLeaveThePositionAtTheStart() {
        let session = makeSession(3)
        session.restore(marks: [:], positionAnchors: [])
        #expect(session.currentIndex == 0)
    }

    // MARK: - Anchors

    @Test func anchorsStartAtTheCurrentPhotoThenGoForwardThenBack() {
        let session = makeSession(10)
        session.moveToIndex(5)

        let anchors = session.positionAnchors(limit: 2, distantLimit: 0)

        #expect(anchors.first == "asset-5")
        #expect(anchors.prefix(5) == ["asset-5", "asset-6", "asset-7", "asset-4", "asset-3"])
    }

    @Test func anchorsAreUniqueAndSkipOutOfRangeNeighbours() {
        let session = makeSession(3)
        session.moveToIndex(0)

        let anchors = session.positionAnchors(limit: 5, distantLimit: 3)

        #expect(anchors == ["asset-0", "asset-1", "asset-2"])
        #expect(Set(anchors).count == anchors.count)
    }

    @Test func anchorsAreEmptyWithoutAnyPhotos() {
        let session = CullSession()
        #expect(session.positionAnchors().isEmpty)
    }

    /// Deleting a whole stretch around the current position in the system Photos app must not send
    /// the user back to the start: the distant anchors catch the position further back.
    @Test func distantAnchorsSurviveALargeDeletionNearTheCurrentPosition() {
        let session = makeSession(200)
        session.moveToIndex(150)
        let anchors = session.positionAnchors()

        // Every photo from 100 onwards is gone: the neighbour anchors are all dead.
        let afterDeletion = CullSession(fixedIdentifiers: (0..<100).map { "asset-\($0)" })
        afterDeletion.moveToFirstSurviving(of: anchors)

        #expect(afterDeletion.currentIndex > 0, "The position fell back to the very first photo")
        #expect(afterDeletion.currentIdentifier == "asset-70")
    }

    @Test func distantAnchorsDoubleTheirDistanceGoingBackwards() {
        let session = makeSession(200)
        session.moveToIndex(150)

        let anchors = session.positionAnchors(limit: 10, distantLimit: 3)

        // 20, 40, 80 before the current position, then the first photo as a last resort.
        #expect(anchors.contains("asset-130"))
        #expect(anchors.contains("asset-110"))
        #expect(anchors.contains("asset-70"))
        #expect(anchors.last == "asset-0")
    }

    @Test func anchorsStayASmallListEvenForALargeLibrary() {
        let session = makeSession(5000)
        session.moveToIndex(2500)
        // 1 current + 10 after + 10 before + up to 6 distant + the first photo.
        #expect(session.positionAnchors().count <= 28)
    }

    // MARK: - adoptRestored

    @Test func adoptRestoredWritesTheReconciledResultBack() async throws {
        let store = InMemoryCullProgressStore()
        let session = makeSession(3, store: store)

        // Two of these three photos are gone from the current list.
        session.adoptRestored(
            assets: nil,
            scope: .allPhotos(),
            sortOrder: .oldestFirst,
            marks: ["asset-0": "delete", "gone-1": "delete", "gone-2": "keep"],
            positionAnchors: ["asset-0"],
            // A complete listing: the stale marks are expected to be pruned and written back.
            prunesSavedMarks: true
        )

        let record = try #require(savedRecord(store))
        #expect(record.marks == ["asset-0": "delete"], "Stale marks were written back to the file")
        #expect(record.sortOrder == .oldestFirst)
        #expect(record.scope == .allPhotos())
        #expect(session.deleteCount == 1)
    }

    /// Under a complete listing the reconciled record is written back without legacy
    /// `"favorited"` entries: favorites are not clean-up marks any more (PRD 5.5).
    @Test func adoptRestoredDropsLegacyFavoritedMarksFromTheFile() throws {
        let store = InMemoryCullProgressStore()
        let session = makeSession(3, store: store)

        session.adoptRestored(
            assets: nil,
            scope: .allPhotos(),
            sortOrder: .default,
            marks: ["asset-0": "delete", "asset-1": "favorited"],
            positionAnchors: ["asset-0"],
            // A complete listing: the write-back still runs and drops the legacy entry.
            prunesSavedMarks: true
        )

        let record = try #require(savedRecord(store))
        #expect(record.marks == ["asset-0": "delete"])
    }

    @Test func adoptRestoredKeepsUndoUnavailable() {
        let session = makeSession(3)
        session.setDecision(.delete, forIdentifier: "asset-0")

        session.adoptRestored(
            assets: nil,
            scope: .allPhotos(),
            sortOrder: .default,
            marks: ["asset-1": "delete"],
            positionAnchors: ["asset-1"],
            // A complete listing, the normal path; this test only cares about the undo history.
            prunesSavedMarks: true
        )

        #expect(session.canUndo == false)
    }

    // MARK: - Marks are not pruned against an incomplete list

    /// Under limited photo access a fetch only returns the photos the user selected. Narrowing
    /// that selection must not be read as "those photos were deleted", and above all must not be
    /// written back: widening the selection again has to bring the marks back.
    @Test func limitedAccessKeepsMarksForPhotosOutsideTheSelection() throws {
        let store = InMemoryCullProgressStore()
        let session = makeSession(2, store: store)

        session.adoptRestored(
            assets: nil,
            scope: .allPhotos(),
            sortOrder: .default,
            marks: ["asset-0": "delete", "hidden-1": "delete", "hidden-2": "keep"],
            positionAnchors: ["asset-0"],
            prunesSavedMarks: false
        )

        // Only the visible photo is marked in this run...
        #expect(session.decisions.count == 1)
        #expect(session.decision(forIdentifier: "asset-0") == .delete)

        // ...and nothing was written back, so the file still holds everything.
        #expect(store.load() == nil)
    }

    /// A later write in the same limited-access run must still carry the withheld marks.
    @Test func limitedAccessWritesBackTheMarksItCouldNotSee() async throws {
        let store = InMemoryCullProgressStore()
        let session = makeSession(2, store: store)

        session.adoptRestored(
            assets: nil,
            scope: .allPhotos(),
            sortOrder: .default,
            marks: ["asset-0": "delete", "hidden-1": "delete", "hidden-2": "keep"],
            positionAnchors: ["asset-0"],
            prunesSavedMarks: false
        )

        session.setDecision(.keep, forIdentifier: "asset-1")
        await waitForSave()

        let record = try #require(savedRecord(store))
        #expect(record.marks["hidden-1"] == "delete", "A mark outside the selection was erased")
        #expect(record.marks["hidden-2"] == "keep")
        #expect(record.marks["asset-0"] == "delete")
        #expect(record.marks["asset-1"] == "keep")
    }

    /// The same protection has to hold mid-run, not just at launch.
    ///
    /// `SettingsView` offers the system picker, so a user can narrow their selection without
    /// relaunching. PhotoKit then posts a change and the deselected photos leave the fetch result.
    /// They were never deleted, so their marks must survive (PRD section 16.4 exception, R12a).
    @Test func narrowingTheSelectionMidRunKeepsTheMarksItHides() async throws {
        let store = InMemoryCullProgressStore()
        let session = makeSession(3, store: store)
        session.applyScope(nil, scope: .allPhotos())

        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.keep, forIdentifier: "asset-1")
        session.setDecision(.delete, forIdentifier: "asset-2")

        // The user deselects asset-1 and asset-2; only asset-0 is still visible.
        session.reconcile(
            previous: ["asset-0", "asset-1", "asset-2"],
            current: ["asset-0"],
            prunesMissingMarks: false
        )
        await waitForSave()

        #expect(session.decisions.count == 1, "Only the visible photo stays in this run")

        let record = try #require(savedRecord(store))
        #expect(record.marks["asset-1"] == "keep", "A deselected photo's mark was erased")
        #expect(record.marks["asset-2"] == "delete", "A deselected photo's mark was erased")
        #expect(record.marks["asset-0"] == "delete")
    }

    /// With a complete listing, a photo leaving the list really was deleted and its mark goes.
    @Test func aPhotoLeavingACompleteListLosesItsMark() async throws {
        let store = InMemoryCullProgressStore()
        let session = makeSession(2, store: store)
        session.applyScope(nil, scope: .allPhotos())

        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.keep, forIdentifier: "asset-1")

        session.reconcile(
            previous: ["asset-0", "asset-1"],
            current: ["asset-0"],
            prunesMissingMarks: true
        )
        await waitForSave()

        let record = try #require(savedRecord(store))
        #expect(record.marks["asset-1"] == nil, "A deleted photo's mark should not survive")
        #expect(record.marks["asset-0"] == "delete")
    }

    /// A confirmed scope switch clears every mark, including the ones limited access hid.
    ///
    /// The user was asked and said yes (R19). Keeping withheld marks would defy that, and worse:
    /// `writeProgress` files marks under the *current* scope, so an album's hidden marks would
    /// reappear as marks on whatever scope came next.
    @Test func switchingScopeAlsoClearsWithheldMarks() async throws {
        let store = InMemoryCullProgressStore()
        let session = makeSession(2, store: store)

        session.adoptRestored(
            assets: nil,
            scope: .allPhotos(),
            sortOrder: .default,
            marks: ["asset-0": "delete", "hidden-1": "delete"],
            positionAnchors: ["asset-0"],
            prunesSavedMarks: false
        )

        session.applyScope(nil, scope: .allVideos())
        await waitForSave()

        let record = try #require(savedRecord(store))
        #expect(record.marks.isEmpty, "Marks survived a confirmed scope switch: \(record.marks)")
        #expect(record.scope.kind == .allVideos)
    }

    /// A withheld mark for a photo that really was deleted should not linger in the file.
    @Test func aConfirmedDeletionDropsItsWithheldMark() async throws {
        let store = InMemoryCullProgressStore()
        let session = makeSession(2, store: store)

        session.adoptRestored(
            assets: nil,
            scope: .allPhotos(),
            sortOrder: .default,
            marks: ["asset-0": "delete", "hidden-1": "delete"],
            positionAnchors: ["asset-0"],
            prunesSavedMarks: false
        )

        // The hidden photo turns out to be gone from the library for real.
        session.removeDeletedAssets(["hidden-1"])
        await waitForSave()

        let record = try #require(savedRecord(store))
        #expect(record.marks["hidden-1"] == nil, "A deleted photo's withheld mark lingered")
        #expect(record.marks["asset-0"] == "delete")
    }

    /// An empty list with marks to restore means the fetch returned nothing — no access yet, or a
    /// library still loading — not a library whose every photo was deleted.
    @Test func anEmptyListDoesNotEraseSavedMarks() {
        let store = InMemoryCullProgressStore()
        let session = CullSession(fixedIdentifiers: [], kind: .photos, progressStore: store)

        session.adoptRestored(
            assets: nil,
            scope: .allPhotos(),
            sortOrder: .default,
            marks: ["asset-0": "delete", "asset-1": "keep"],
            positionAnchors: ["asset-0"],
            // A complete listing: the empty-list guard, not limited access, must protect the marks.
            prunesSavedMarks: true
        )

        #expect(store.load() == nil, "Marks were erased by a fetch that returned nothing")
    }

    /// With a complete list the write-back still happens, so stale marks do get cleaned up.
    @Test func anEmptyListWithNothingToRestoreStillWritesBack() throws {
        let store = InMemoryCullProgressStore()
        let session = CullSession(fixedIdentifiers: [], kind: .photos, progressStore: store)

        session.adoptRestored(
            assets: nil,
            scope: .allPhotos(),
            sortOrder: .default,
            marks: [:],
            positionAnchors: [],
            // A complete listing with nothing to restore: the write-back still runs.
            prunesSavedMarks: true
        )

        let record = try #require(savedRecord(store))
        #expect(record.marks.isEmpty)
        #expect(record.scope == .allPhotos())
    }

    /// A normal restore with a complete list prunes and persists, as PRD R16 requires.
    @Test func aCompleteListStillPrunesAndPersists() throws {
        let store = InMemoryCullProgressStore()
        let session = makeSession(3, store: store)

        session.adoptRestored(
            assets: nil,
            scope: .allPhotos(),
            sortOrder: .default,
            marks: ["asset-0": "delete", "gone-1": "delete"],
            positionAnchors: ["asset-0"],
            prunesSavedMarks: true
        )

        let record = try #require(savedRecord(store))
        #expect(record.marks == ["asset-0": "delete"])
    }

    // MARK: - Flushing on the way to the background

    /// The merged write normally lands at the end of the run loop turn. Leaving the foreground
    /// flushes it immediately, so the newest mark is on disk even if that turn never arrives.
    @Test func flushWritesTheQueuedProgressImmediately() throws {
        let store = InMemoryCullProgressStore()
        let session = makeSession(3, store: store)
        session.applyScope(nil, scope: .allPhotos())
        session.flushPendingProgress()

        session.setDecision(.delete, forIdentifier: "asset-0")
        // No `await` here: without the flush nothing would be on disk yet.
        session.flushPendingProgress()

        let record = try #require(savedRecord(store))
        #expect(record.marks == ["asset-0": "delete"])
    }

    @Test func flushWithNothingQueuedDoesNotWrite() {
        let store = InMemoryCullProgressStore()
        let session = makeSession(3, store: store)

        session.flushPendingProgress()

        #expect(store.load() == nil)
    }

    /// Flushing clears the pending flag so later changes queue normally again.
    ///
    /// Note what this does *not* claim: the already-queued `Task` is not cancelled. It still runs
    /// at the end of the turn and writes a second time. That is harmless — every write persists
    /// the latest state, so a redundant one is a no-op in effect — but nothing here guarantees a
    /// single write, and a test named "cancels" would promise more than the code delivers.
    @Test func flushLeavesLaterChangesWritingNormally() async throws {
        let store = InMemoryCullProgressStore()
        let session = makeSession(3, store: store)
        session.applyScope(nil, scope: .allPhotos())
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.flushPendingProgress()

        // A later change still queues and writes normally.
        session.setDecision(.keep, forIdentifier: "asset-1")
        await waitForSave()

        let record = try #require(savedRecord(store))
        #expect(record.marks["asset-0"] == "delete")
        #expect(record.marks["asset-1"] == "keep")
    }

    // MARK: - The two pages are independent

    @Test func photoAndVideoSessionsKeepSeparateRecords() async throws {
        let store = InMemoryCullProgressStore()
        let photos = makeSession(3, kind: .photos, store: store)
        let videos = CullSession(
            fixedIdentifiers: ["video-0", "video-1"],
            kind: .videos,
            progressStore: store
        )
        photos.applyScope(nil, scope: .allPhotos())
        videos.applyScope(nil, scope: .allVideos())

        photos.setDecision(.delete, forIdentifier: "asset-0")
        videos.setDecision(.keep, forIdentifier: "video-1")
        await waitForSave()

        let photoRecord = try #require(savedRecord(store, .photos))
        let videoRecord = try #require(savedRecord(store, .videos))
        #expect(photoRecord.marks == ["asset-0": "delete"])
        #expect(videoRecord.marks == ["video-1": "keep"])
        #expect(photoRecord.scope == .allPhotos())
        #expect(videoRecord.scope == .allVideos())
    }

    @Test func writingOnePageDoesNotEraseTheOther() async throws {
        let store = InMemoryCullProgressStore()
        let photos = makeSession(3, kind: .photos, store: store)
        let videos = CullSession(
            fixedIdentifiers: ["video-0"],
            kind: .videos,
            progressStore: store
        )
        videos.applyScope(nil, scope: .allVideos())
        videos.setDecision(.delete, forIdentifier: "video-0")
        await waitForSave()

        photos.applyScope(nil, scope: .allPhotos())
        photos.setDecision(.keep, forIdentifier: "asset-1")
        await waitForSave()

        #expect(savedRecord(store, .videos)?.marks == ["video-0": "delete"])
        #expect(savedRecord(store, .photos)?.marks == ["asset-1": "keep"])
    }

    // MARK: - Clearing

    @Test func resetClearsTheSavedMarks() async throws {
        let store = InMemoryCullProgressStore()
        let session = makeSession(3, store: store)
        session.applyScope(nil, scope: .allPhotos())
        session.setDecision(.delete, forIdentifier: "asset-0")
        await waitForSave()
        #expect(savedRecord(store)?.marks.isEmpty == false)

        session.reset()
        await waitForSave()

        #expect(savedRecord(store)?.marks.isEmpty == true)
    }

    @Test func removingDeletedAssetsClearsTheirSavedMarks() async throws {
        let store = InMemoryCullProgressStore()
        let session = makeSession(3, store: store)
        session.applyScope(nil, scope: .allPhotos())
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.delete, forIdentifier: "asset-1")
        await waitForSave()

        session.removeDeletedAssets(["asset-0"])
        await waitForSave()

        let record = try #require(savedRecord(store))
        #expect(record.marks == ["asset-1": "delete"])
    }
}
