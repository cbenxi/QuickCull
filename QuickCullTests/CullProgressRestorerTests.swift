import Photos
import Testing
@testable import QuickCull

/// Covers rebuilding a page's scope on a cold start, including the album that disappeared while
/// the app was closed.
///
/// These tests touch PhotoKit, like `ScopeSwitchTests` does. They assert on the scope that comes
/// back rather than on the simulator's photo count, so they hold on an empty library too.
@Suite("CullProgressRestorer")
@MainActor
struct CullProgressRestorerTests {

    private func makeRestorer() -> CullProgressRestorer {
        CullProgressRestorer(photoLibraryService: PhotoLibraryService())
    }

    private func makeRecord(
        scope: CullScope,
        sortOrder: CullSortOrder? = .newestFirst,
        marks: [String: String] = ["asset-0": "delete"],
        anchors: [String] = ["asset-0"]
    ) -> CullProgressRecord {
        CullProgressRecord(
            scope: scope,
            sortOrder: sortOrder,
            positionAnchors: anchors,
            marks: marks
        )
    }

    // MARK: - No record

    @Test func noRecordStartsThePhotoPageAtAllPhotos() {
        let outcome = makeRestorer().restore(nil, kind: .photos)
        #expect(outcome.scope == .allPhotos())
        #expect(outcome.sortOrder == .default)
        #expect(outcome.marks.isEmpty)
        #expect(outcome.positionAnchors.isEmpty)
    }

    @Test func noRecordStartsTheVideoPageAtAllVideos() {
        let outcome = makeRestorer().restore(nil, kind: .videos)
        #expect(outcome.scope == .allVideos())
        #expect(outcome.marks.isEmpty)
    }

    // MARK: - Built-in scopes

    @Test func allPhotosScopeIsRebuiltWithItsMarks() {
        let record = makeRecord(scope: .allPhotos())
        let outcome = makeRestorer().restore(record, kind: .photos)

        #expect(outcome.scope == .allPhotos())
        #expect(outcome.marks == ["asset-0": "delete"])
        #expect(outcome.positionAnchors == ["asset-0"])
    }

    @Test func allVideosScopeIsRebuiltWithItsMarks() {
        let record = makeRecord(scope: .allVideos())
        let outcome = makeRestorer().restore(record, kind: .videos)

        #expect(outcome.scope == .allVideos())
        #expect(outcome.marks == ["asset-0": "delete"])
    }

    /// The photo page can hold an "all videos" scope, so the scope is restored as saved rather
    /// than being forced to match the page.
    @Test func thePhotoPageCanRestoreAnAllVideosScope() {
        let outcome = makeRestorer().restore(makeRecord(scope: .allVideos()), kind: .photos)
        #expect(outcome.scope == .allVideos())
        #expect(outcome.marks.isEmpty == false)
    }

    // MARK: - Sort order

    @Test func savedSortOrderIsRestored() {
        let record = makeRecord(scope: .allPhotos(), sortOrder: .oldestFirst)
        #expect(makeRestorer().restore(record, kind: .photos).sortOrder == .oldestFirst)
    }

    /// A record written without a sort order still restores, at the default order (PRD R15).
    @Test func missingSortOrderFallsBackToTheDefault() {
        let record = makeRecord(scope: .allPhotos(), sortOrder: nil)
        let outcome = makeRestorer().restore(record, kind: .photos)

        #expect(outcome.sortOrder == .default)
        #expect(outcome.marks.isEmpty == false, "Marks were lost along with the missing sort order")
    }

    // MARK: - Album that no longer exists

    @Test func deletedAlbumFallsBackToTheDefaultScopeAndDropsMarks() {
        let record = makeRecord(
            scope: .album(identifier: "nonexistent-album-identifier", title: "已删除的相册"),
            marks: ["asset-0": "delete", "asset-1": "keep"],
            anchors: ["asset-0"]
        )

        let outcome = makeRestorer().restore(record, kind: .photos)

        #expect(outcome.scope == .allPhotos())
        #expect(outcome.marks.isEmpty, "Marks from a scope that no longer exists were kept")
        #expect(outcome.positionAnchors.isEmpty)
    }

    @Test func deletedAlbumOnTheVideoPageFallsBackToAllVideos() {
        let record = makeRecord(
            scope: .album(identifier: "nonexistent-album-identifier", title: "已删除的相册")
        )
        let outcome = makeRestorer().restore(record, kind: .videos)

        #expect(outcome.scope == .allVideos())
        #expect(outcome.marks.isEmpty)
    }

    /// An album scope saved without an identifier cannot be fetched, so it falls back too.
    @Test func albumScopeWithoutAnIdentifierFallsBack() {
        let record = makeRecord(
            scope: CullScope(kind: .album, title: "旅行", albumIdentifier: nil)
        )
        let outcome = makeRestorer().restore(record, kind: .photos)

        #expect(outcome.scope == .allPhotos())
        #expect(outcome.marks.isEmpty)
    }

    // MARK: - An album that does exist

    /// Uses a smart album, which every photo library has, to check the album path end to end.
    ///
    /// Skipped without photo access: PhotoKit then answers every collection fetch with an empty
    /// `PHUnauthorizedFetchResult`, which is indistinguishable from a deleted album. The app only
    /// restores after the cleanup screen has photo access, so it never hits that ambiguity.
    @Test func anExistingAlbumIsRebuiltWithItsMarks() {
        let albums = PHAssetCollection.fetchAssetCollections(
            with: .smartAlbum,
            subtype: .smartAlbumUserLibrary,
            options: nil
        )
        guard let album = albums.firstObject else { return }

        let record = makeRecord(
            scope: .album(identifier: album.localIdentifier, title: "最近项目"),
            marks: ["asset-0": "delete"]
        )
        let outcome = makeRestorer().restore(record, kind: .photos)

        #expect(outcome.scope.kind == .album)
        #expect(outcome.scope.albumIdentifier == album.localIdentifier)
        #expect(outcome.scope.title == "最近项目")
        #expect(outcome.marks == ["asset-0": "delete"])
    }

    // MARK: - Year scopes

    @Test func aYearScopeIsRebuiltWithItsMarks() {
        let record = makeRecord(scope: .year(2025), marks: ["asset-0": "delete"])
        let outcome = makeRestorer().restore(record, kind: .photos)

        #expect(outcome.scope.kind == .year)
        #expect(outcome.scope.year == 2025)
        #expect(outcome.marks == ["asset-0": "delete"])
    }

    /// A year scope with no year cannot be fetched, so it falls back like a deleted album does.
    @Test func aYearScopeWithoutAYearFallsBack() {
        let record = makeRecord(scope: CullScope(kind: .year, title: "2025 年", year: nil))
        let outcome = makeRestorer().restore(record, kind: .photos)

        #expect(outcome.scope == .allPhotos())
        #expect(outcome.marks.isEmpty)
    }

    // MARK: - Rebuilding a scope for a new sort order

    @Test func fetchResultRebuildsTheBuiltInScopes() {
        let restorer = makeRestorer()

        #expect(restorer.fetchResult(for: .allPhotos(), kind: .photos, sortOrder: .oldestFirst) != nil)
        #expect(restorer.fetchResult(for: .allVideos(), kind: .videos, sortOrder: .oldestFirst) != nil)
        #expect(restorer.fetchResult(for: .year(2025), kind: .photos, sortOrder: .oldestFirst) != nil)
    }

    /// nil tells the caller the scope is gone. A sort change keeps the list it already has rather
    /// than emptying the page.
    @Test func fetchResultIsNilForAScopeThatCannotBeRebuilt() {
        let restorer = makeRestorer()
        let deletedAlbum = CullScope.album(identifier: "nonexistent-album-identifier", title: "已删除的相册")
        let yearlessYear = CullScope(kind: .year, title: "2025 年", year: nil)
        let identifierlessAlbum = CullScope(kind: .album, title: "旅行", albumIdentifier: nil)

        #expect(restorer.fetchResult(for: deletedAlbum, kind: .photos, sortOrder: .default) == nil)
        #expect(restorer.fetchResult(for: yearlessYear, kind: .photos, sortOrder: .default) == nil)
        #expect(restorer.fetchResult(for: identifierlessAlbum, kind: .photos, sortOrder: .default) == nil)
    }
}
