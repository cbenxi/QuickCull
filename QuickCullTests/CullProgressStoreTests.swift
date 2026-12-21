import Foundation
import Testing
@testable import QuickCull

@Suite("CullProgressStore")
@MainActor
struct CullProgressStoreTests {

    // MARK: - Helpers

    private func makeRecord(
        scope: CullScope? = nil,
        sortOrder: CullSortOrder? = .newestFirst,
        anchors: [String] = ["asset-0"],
        marks: [String: String] = ["asset-0": "delete"]
    ) -> CullProgressRecord {
        CullProgressRecord(
            scope: scope ?? .allPhotos(),
            sortOrder: sortOrder,
            positionAnchors: anchors,
            marks: marks
        )
    }

    /// A real file store pointed at a unique temporary file. Callers delete it when done.
    private func makeFileStore() -> (store: FileCullProgressStore, url: URL) {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("cull-progress-\(UUID().uuidString).json")
        return (FileCullProgressStore(fileURL: url), url)
    }

    private func write(_ json: String, to url: URL) {
        try? json.data(using: .utf8)?.write(to: url)
    }

    // MARK: - Round trip

    @Test func inMemoryStoreReturnsWhatWasSaved() {
        let store = InMemoryCullProgressStore()
        #expect(store.load() == nil)

        var file = CullProgressFile()
        file[.photos] = makeRecord()
        store.save(file)

        #expect(store.load() == file)
    }

    @Test func fileStoreRoundTripsEveryField() {
        let (store, url) = makeFileStore()
        defer { try? FileManager.default.removeItem(at: url) }

        var file = CullProgressFile()
        file[.photos] = makeRecord(
            scope: .album(identifier: "album-1", title: "旅行"),
            sortOrder: .oldestFirst,
            anchors: ["asset-3", "asset-4", "asset-2"],
            marks: ["asset-1": "delete", "asset-2": "keep", "asset-3": "delete"]
        )
        store.save(file)

        let loaded = store.load()
        #expect(loaded == file)
        #expect(loaded?[.photos]?.scope.albumIdentifier == "album-1")
        #expect(loaded?[.photos]?.scope.title == "旅行")
        #expect(loaded?[.photos]?.sortOrder == .oldestFirst)
        #expect(loaded?[.photos]?.positionAnchors == ["asset-3", "asset-4", "asset-2"])
        #expect(loaded?[.photos]?.marks.count == 3)
    }

    @Test func missingFileLoadsAsNil() {
        let (store, url) = makeFileStore()
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(store.load() == nil)
    }

    @Test func savedFileIsExcludedFromBackup() throws {
        let (store, url) = makeFileStore()
        defer { try? FileManager.default.removeItem(at: url) }

        var file = CullProgressFile()
        file[.photos] = makeRecord()
        store.save(file)

        let values = try url.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
    }

    // MARK: - Separate records per page

    @Test func photoAndVideoRecordsDoNotOverwriteEachOther() {
        let (store, url) = makeFileStore()
        defer { try? FileManager.default.removeItem(at: url) }

        var file = CullProgressFile()
        file[.photos] = makeRecord(scope: .allPhotos(), marks: ["photo-1": "delete"])
        file[.videos] = makeRecord(scope: .allVideos(), marks: ["video-1": "keep"])
        store.save(file)

        let loaded = store.load()
        #expect(loaded?[.photos]?.marks == ["photo-1": "delete"])
        #expect(loaded?[.videos]?.marks == ["video-1": "keep"])
    }

    // MARK: - Degraded decoding

    @Test func nonJSONContentLoadsAsNil() {
        let (store, url) = makeFileStore()
        defer { try? FileManager.default.removeItem(at: url) }

        write("this is not json at all", to: url)
        #expect(store.load() == nil)
    }

    @Test func truncatedJSONLoadsAsNil() {
        let (store, url) = makeFileStore()
        defer { try? FileManager.default.removeItem(at: url) }

        write(#"{"version": 1, "records": {"photos": {"scope""#, to: url)
        #expect(store.load() == nil)
    }

    @Test func missingVersionLoadsAsNil() {
        let (store, url) = makeFileStore()
        defer { try? FileManager.default.removeItem(at: url) }

        write(#"{"records": {}}"#, to: url)
        #expect(store.load() == nil)
    }

    @Test func unknownVersionLoadsAsNil() {
        let (store, url) = makeFileStore()
        defer { try? FileManager.default.removeItem(at: url) }

        write(#"{"version": 99, "records": {"photos": {"scope": {"kind": "allPhotos", "title": "所有照片"}, "sortOrder": "newestFirst", "positionAnchors": [], "marks": {}}}}"#, to: url)
        #expect(store.load() == nil)
    }

    @Test func emptyRecordsLoadAsNil() {
        let (store, url) = makeFileStore()
        defer { try? FileManager.default.removeItem(at: url) }

        write(#"{"version": 1, "records": {}}"#, to: url)
        #expect(store.load() == nil)
    }

    /// A page whose record is malformed must not cost the other page its progress.
    @Test func damagedRecordIsSkippedAndTheOtherPageSurvives() {
        let (store, url) = makeFileStore()
        defer { try? FileManager.default.removeItem(at: url) }

        write("""
        {
          "version": 1,
          "records": {
            "photos": { "scope": "this should be an object", "marks": 42 },
            "videos": {
              "scope": { "kind": "allVideos", "title": "所有视频" },
              "sortOrder": "newestFirst",
              "positionAnchors": ["video-1"],
              "marks": { "video-1": "delete" }
            }
          }
        }
        """, to: url)

        let loaded = store.load()
        #expect(loaded?[.photos] == nil)
        #expect(loaded?[.videos]?.marks == ["video-1": "delete"])
    }

    @Test func recordWithAnUnknownPageKeyIsSkipped() {
        let (store, url) = makeFileStore()
        defer { try? FileManager.default.removeItem(at: url) }

        write("""
        {
          "version": 1,
          "records": {
            "screenshots": {
              "scope": { "kind": "allPhotos", "title": "截图" },
              "sortOrder": "newestFirst",
              "positionAnchors": [],
              "marks": { "shot-1": "delete" }
            },
            "photos": {
              "scope": { "kind": "allPhotos", "title": "所有照片" },
              "sortOrder": "newestFirst",
              "positionAnchors": ["asset-0"],
              "marks": { "asset-0": "keep" }
            }
          }
        }
        """, to: url)

        let loaded = store.load()
        #expect(loaded?.records.count == 1)
        #expect(loaded?[.photos]?.marks == ["asset-0": "keep"])
    }

    /// A sort order this build does not know costs only the sort order, not the page's marks.
    ///
    /// Previously this threw and took the whole record — and with it every mark on that page —
    /// which is a steep price for a field that only decides presentation order. A future build
    /// adding an order must not make this one forget what the user had marked.
    @Test func unknownSortOrderKeepsTheRestOfTheRecord() {
        let (store, url) = makeFileStore()
        defer { try? FileManager.default.removeItem(at: url) }

        write(#"{"version": 1, "records": {"photos": {"scope": {"kind": "allPhotos", "title": "所有照片"}, "sortOrder": "bySize", "positionAnchors": ["asset-0"], "marks": {"asset-0": "delete"}}}}"#, to: url)

        let loaded = store.load()
        #expect(loaded?[.photos]?.sortOrder == nil, "An unknown order should fall back, not throw")
        #expect(loaded?[.photos]?.marks == ["asset-0": "delete"], "Marks were lost over the sort order")
    }

    /// A file written without a sort order still restores; the order falls back to the default
    /// when the record is read (PRD R15).
    @Test func missingSortOrderStillLoadsTheRecord() {
        let (store, url) = makeFileStore()
        defer { try? FileManager.default.removeItem(at: url) }

        write(#"{"version": 1, "records": {"photos": {"scope": {"kind": "allPhotos", "title": "所有照片"}, "positionAnchors": ["asset-0"], "marks": {"asset-0": "delete"}}}}"#, to: url)

        let loaded = store.load()
        #expect(loaded?[.photos]?.sortOrder == nil)
        #expect(loaded?[.photos]?.marks == ["asset-0": "delete"])
    }

    /// A file written when favorites were still a clean-up decision still loads: marks are plain
    /// strings, so the legacy value costs nothing at decode time. Restore skips that entry on its
    /// own (PRD 5.5, covered in `CullSessionRestoreTests`).
    @Test func legacyFavoritedMarkStillLoadsTheRecord() {
        let (store, url) = makeFileStore()
        defer { try? FileManager.default.removeItem(at: url) }

        write(#"{"version": 1, "records": {"photos": {"scope": {"kind": "allPhotos", "title": "所有照片"}, "sortOrder": "newestFirst", "positionAnchors": ["asset-0"], "marks": {"asset-0": "delete", "asset-1": "favorited"}}}}"#, to: url)

        let loaded = store.load()
        #expect(loaded?[.photos]?.marks["asset-0"] == "delete")
        #expect(loaded?[.photos]?.marks["asset-1"] == "favorited")
    }

    // MARK: - Decision storage values

    /// Marks are kept as strings so a value this build does not know can be skipped one by one.
    /// `"favorited"` is one of them now that favorites live in the system photo library (PRD 5.5):
    /// files written by earlier builds must still load, with that entry skipped on restore.
    @Test func unknownMarkValueDecodesAsNil() {
        #expect(CullDecision(storageValue: "delete") == .delete)
        #expect(CullDecision(storageValue: "keep") == .keep)
        #expect(CullDecision(storageValue: "favorited") == nil)
        #expect(CullDecision(storageValue: "archived") == nil)
        #expect(CullDecision(storageValue: "") == nil)
    }

    @Test func undecidedIsNotStored() {
        #expect(CullDecision.undecided.storageValue == nil)
        #expect(CullDecision.keep.storageValue == "keep")
        #expect(CullDecision.delete.storageValue == "delete")
    }

    @Test func storageValuesRoundTrip() throws {
        for decision in [CullDecision.keep, .delete] {
            let raw = try #require(decision.storageValue)
            #expect(CullDecision(storageValue: raw) == decision)
        }
    }

    // MARK: - Sort order

    @Test func sortOrderProducesCreationDateDescriptors() {
        let newest = CullSortOrder.newestFirst.sortDescriptors
        #expect(newest.count == 1)
        #expect(newest.first?.key == "creationDate")
        #expect(newest.first?.ascending == false)

        let oldest = CullSortOrder.oldestFirst.sortDescriptors
        #expect(oldest.first?.ascending == true)
    }

    @Test func defaultSortOrderIsNewestFirst() {
        #expect(CullSortOrder.default == .newestFirst)
    }

    // MARK: - Scope

    @Test func defaultScopeFollowsThePage() {
        #expect(CullScope.default(for: .photos) == .allPhotos())
        #expect(CullScope.default(for: .videos) == .allVideos())
        #expect(CullScope.default(for: .photos).title == "所有照片")
        #expect(CullScope.default(for: .videos).title == "所有视频")
    }

    @Test func albumScopeCarriesItsIdentifier() {
        let scope = CullScope.album(identifier: "album-7", title: "家人")
        #expect(scope.kind == .album)
        #expect(scope.albumIdentifier == "album-7")
        #expect(scope.title == "家人")
        #expect(CullScope.allPhotos().albumIdentifier == nil)
    }
}
