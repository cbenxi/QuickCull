import Photos
import Testing
@testable import QuickCull

/// Covers switching the sort order: the marks, the undo history and the position all have to
/// survive it (PRD section 16.2), and the year scope it can be applied to.
@Suite("Sort order")
@MainActor
struct SortOrderTests {

    private func makeSession(_ count: Int = 6) -> CullSession {
        CullSession(fixedIdentifiers: (0..<count).map { "asset-\($0)" })
    }

    // MARK: - Sort order values

    @Test func newestFirstSortsDescending() {
        let descriptor = CullSortOrder.newestFirst.sortDescriptors.first
        #expect(descriptor?.key == "creationDate")
        #expect(descriptor?.ascending == false)
    }

    @Test func oldestFirstSortsAscending() {
        #expect(CullSortOrder.oldestFirst.sortDescriptors.first?.ascending == true)
    }

    @Test func theDefaultIsNewestFirst() {
        #expect(CullSortOrder.default == .newestFirst)
    }

    @Test func bothOrdersAreOffered() {
        #expect(CullSortOrder.allCases.count == 2)
        #expect(CullSortOrder.allCases.allSatisfy { !$0.title.isEmpty })
    }

    // MARK: - Applying a sort order

    @Test func applyingASortOrderKeepsEveryMark() {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.keep, forIdentifier: "asset-1")

        session.applySortOrder(.oldestFirst, assets: nil)

        #expect(session.sortOrder == .oldestFirst)
        #expect(session.markCount == 2)
        #expect(session.decision(forIdentifier: "asset-0") == .delete)
        #expect(session.decision(forIdentifier: "asset-1") == .keep)
    }

    /// Unlike a scope switch, re-ordering keeps the undo history: the actions still refer to photos
    /// that are in the list.
    @Test func applyingASortOrderKeepsUndoAvailable() {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        #expect(session.canUndo)

        session.applySortOrder(.oldestFirst, assets: nil)

        #expect(session.canUndo)
    }

    @Test func applyingTheSameOrderChangesNothing() {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")

        session.applySortOrder(.newestFirst, assets: nil)

        #expect(session.sortOrder == .newestFirst)
        #expect(session.markCount == 1)
    }

    // MARK: - Re-ordering through reconcile
    //
    // A sort change reaches `reconcile(previous:current:)` by way of `replaceAssets(with:)`. The
    // list holds the same identifiers in a different sequence, which is the case these cover.
    //
    // Every call passes `prunesMissingMarks` explicitly: the default reads the simulator's live
    // photo authorization status, and these tests are about a complete list.

    @Test func reversingTheOrderKeepsEveryMark() {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.keep, forIdentifier: "asset-5")

        let identifiers = (0..<6).map { "asset-\($0)" }
        session.reconcile(previous: identifiers, current: identifiers.reversed(), prunesMissingMarks: true)

        #expect(session.markCount == 2)
        #expect(session.decision(forIdentifier: "asset-0") == .delete)
        #expect(session.decision(forIdentifier: "asset-5") == .keep)
    }

    /// The user stays on the photo they were looking at, not at the same offset into the list.
    @Test func reversingTheOrderKeepsTheCurrentPhoto() {
        let session = makeSession()
        session.moveToIndex(1)
        let before = session.currentIdentifier

        let identifiers = (0..<6).map { "asset-\($0)" }
        session.reconcile(previous: identifiers, current: identifiers.reversed(), prunesMissingMarks: true)

        // `currentIdentifier` reads through `fixedIdentifiers`, whose order a test cannot change,
        // so assert on the index reconcile picked: "asset-1" sits at index 4 of the reversed list.
        #expect(before == "asset-1")
        #expect(session.currentIndex == 4)
    }

    @Test func reversingTheOrderRemapsUndoIndices() {
        let session = makeSession()
        session.moveToIndex(1)
        session.setDecision(.delete, forIdentifier: "asset-1")

        let identifiers = (0..<6).map { "asset-\($0)" }
        session.reconcile(previous: identifiers, current: identifiers.reversed(), prunesMissingMarks: true)

        let action = session.undoStack.last
        #expect(action?.assetIdentifier == "asset-1")
        #expect(action?.index == 4)
    }

    // MARK: - Persistence

    @Test func theSortOrderIsSaved() async {
        let store = InMemoryCullProgressStore()
        let session = CullSession(
            fixedIdentifiers: ["asset-0", "asset-1"],
            kind: .photos,
            progressStore: store
        )
        session.applyScope(nil, scope: .allPhotos(), sortOrder: .newestFirst)

        session.applySortOrder(.oldestFirst, assets: nil)
        await Task.yield()

        #expect(store.load()?[.photos]?.sortOrder == .oldestFirst)
    }

    // MARK: - Year scope

    @Test func aYearScopeCarriesItsYear() {
        let scope = CullScope.year(2025)

        #expect(scope.kind == .year)
        #expect(scope.year == 2025)
        #expect(scope.title == "2025 年")
        #expect(scope.albumIdentifier == nil)
    }

    @Test func aYearScopeSurvivesEncoding() throws {
        let scope = CullScope.year(2024)
        let data = try JSONEncoder().encode(scope)
        let decoded = try JSONDecoder().decode(CullScope.self, from: data)

        #expect(decoded == scope)
        #expect(decoded.year == 2024)
    }

    /// Progress files written before year scopes existed have no `year` key. They decode with a nil
    /// year, and their `kind` can never be `.year`, so no migration is needed.
    @Test func aScopeWithoutAYearKeyStillDecodes() throws {
        let json = #"{"kind":"allPhotos","title":"所有照片"}"#
        let decoded = try JSONDecoder().decode(CullScope.self, from: Data(json.utf8))

        #expect(decoded == .allPhotos())
        #expect(decoded.year == nil)
    }
}
