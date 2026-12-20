import Photos
import Testing
@testable import QuickCull

/// Covers the scope sheet's catalog: year grouping, album counting, and the cache.
///
/// These touch PhotoKit, like `CullProgressRestorerTests` does, and assert on invariants that hold
/// on any photo library — including an empty one — rather than on the simulator's seeded contents.
@Suite("ScopeCatalog")
@MainActor
struct ScopeCatalogTests {

    private func makeService() -> PhotoLibraryService {
        PhotoLibraryService()
    }

    // MARK: - Year buckets

    @Test func yearBucketsComeBackNewestFirst() {
        let assets = makeService().fetchAllPhotos()
        let buckets = ScopeCatalog.yearBuckets(of: assets)

        let years = buckets.map(\.year)
        #expect(years == years.sorted(by: >))
    }

    @Test func everyYearBucketHoldsAtLeastOneAsset() {
        let assets = makeService().fetchAllPhotos()
        for bucket in ScopeCatalog.yearBuckets(of: assets) {
            #expect(bucket.count > 0)
        }
    }

    /// Assets without a `creationDate` get no bucket, so the buckets can hold fewer assets than the
    /// scope does — never more.
    @Test func yearCountsNeverExceedTheAssetCount() {
        let assets = makeService().fetchAllPhotos()
        let total = ScopeCatalog.yearBuckets(of: assets).reduce(0) { $0 + $1.count }

        #expect(total <= assets.count)
    }

    @Test func yearsAreUnique() {
        let assets = makeService().fetchAllPhotos()
        let years = ScopeCatalog.yearBuckets(of: assets).map(\.year)

        #expect(Set(years).count == years.count)
    }

    /// A fetch that matches nothing: an impossible predicate stands in for an empty library, so
    /// this holds regardless of what the simulator has.
    @Test func anEmptyFetchResultProducesNoYears() {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "localIdentifier == %@", "no-such-asset")
        let empty = PHAsset.fetchAssets(with: options)

        #expect(ScopeCatalog.yearBuckets(of: empty).isEmpty)
    }

    /// The calendar decides where a year starts, so passing a different one can move assets between
    /// buckets — but never create or lose any.
    @Test func aDifferentCalendarKeepsTheTotal() {
        let assets = makeService().fetchAllPhotos()
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!

        let local = ScopeCatalog.yearBuckets(of: assets).reduce(0) { $0 + $1.count }
        let shifted = ScopeCatalog.yearBuckets(of: assets, calendar: utc).reduce(0) { $0 + $1.count }

        #expect(local == shifted)
    }

    // MARK: - Excluded albums

    /// 最近删除 has no case in `isExcluded` on purpose: the public SDK has no subtype for it and
    /// PhotoKit never returns it from `fetchAssetCollections`, so there is nothing to exclude.
    @Test func hiddenIsExcluded() {
        let collections = PHAssetCollection.fetchAssetCollections(
            with: .smartAlbum,
            subtype: .smartAlbumAllHidden,
            options: nil
        )
        guard let album = collections.firstObject else { return }

        #expect(PhotoLibraryService.isExcluded(album))
    }

    @Test func anOrdinarySmartAlbumIsNotExcluded() {
        let collections = PHAssetCollection.fetchAssetCollections(
            with: .smartAlbum,
            subtype: .smartAlbumUserLibrary,
            options: nil
        )
        guard let album = collections.firstObject else { return }

        #expect(PhotoLibraryService.isExcluded(album) == false)
    }

    @Test func fetchedAlbumListsExcludeThemToo() {
        let service = makeService()
        service.fetchAlbums()

        let all = service.userAlbums + service.systemAlbums
        #expect(all.allSatisfy { !PhotoLibraryService.isExcluded($0) })
    }

    /// The two lists are what lets the sheet show 我的相册 above 系统相册 (PRD section 16.9).
    @Test func userAndSystemAlbumsDoNotOverlap() {
        let service = makeService()
        service.fetchAlbums()

        let user = Set(service.userAlbums.map(\.localIdentifier))
        let system = Set(service.systemAlbums.map(\.localIdentifier))
        #expect(user.isDisjoint(with: system))
    }

    // MARK: - Album entries

    @Test func albumEntriesDropEmptyAlbums() {
        let service = makeService()
        service.fetchAlbums()
        let entries = ScopeCatalog.albumEntries(
            service.systemAlbums,
            mediaType: .image,
            service: service
        )

        #expect(entries.allSatisfy { $0.count > 0 })
    }

    @Test func albumEntriesCarryATitle() {
        let service = makeService()
        service.fetchAlbums()
        let entries = ScopeCatalog.albumEntries(
            service.systemAlbums,
            mediaType: .image,
            service: service
        )

        #expect(entries.allSatisfy { !$0.title.isEmpty })
    }

    // MARK: - Cache

    @Test func theCatalogIsCachedPerPage() {
        let store = ScopeCatalogStore(observesLibrary: false)
        let service = makeService()

        let first = store.catalog(for: .photos, service: service)
        #expect(store.photos == first)
        // The video page has its own entry, so asking for photos never fills it in.
        #expect(store.videos == nil)

        let second = store.catalog(for: .photos, service: service)
        #expect(second == first)
    }

    @Test func invalidateDropsBothPages() {
        let store = ScopeCatalogStore(observesLibrary: false)
        let service = makeService()
        _ = store.catalog(for: .photos, service: service)
        _ = store.catalog(for: .videos, service: service)

        store.invalidate()

        #expect(store.photos == nil)
        #expect(store.videos == nil)
    }

    /// Creating the store must not touch `PHPhotoLibrary.shared()`.
    ///
    /// The store is built at launch, before the user has answered the permission prompt, and that
    /// call alone raises the system alert on an undecided library. Registering has to wait for
    /// `startObservingLibrary()`, which `ContentView` calls once access is granted.
    ///
    /// `observesLibrary: true` here on purpose: the point is that even the observing store stays
    /// quiet until asked.
    @Test func creatingTheStoreDoesNotRegisterALibraryObserver() {
        let store = ScopeCatalogStore()
        #expect(store.isObservingLibrary == false)
    }

    /// An open sheet holds its own copy of the catalog, so clearing the cache is not enough to
    /// refresh it. The counter is what it watches.
    @Test func invalidateBumpsTheGeneration() {
        let store = ScopeCatalogStore(observesLibrary: false)
        let before = store.generation

        store.invalidate()
        #expect(store.generation == before + 1)

        store.invalidate()
        #expect(store.generation == before + 2)
    }

    @Test func buildingACatalogDoesNotBumpTheGeneration() {
        let store = ScopeCatalogStore(observesLibrary: false)
        let before = store.generation

        _ = store.catalog(for: .photos, service: makeService())

        #expect(store.generation == before)
    }

    /// The photo page counts photos and the video page counts videos, so an album of videos is
    /// empty to the photo page. Mixing the two would show a count the page cannot deliver.
    @Test func eachPageCountsItsOwnMediaType() {
        let store = ScopeCatalogStore(observesLibrary: false)
        let service = makeService()

        let photos = store.catalog(for: .photos, service: service)
        let videos = store.catalog(for: .videos, service: service)

        #expect(photos.totalCount == service.fetchAllPhotos().count)
        #expect(videos.totalCount == service.fetchAllVideos().count)
    }
}
