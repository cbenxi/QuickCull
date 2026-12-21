import Photos

/// One calendar year that has at least one asset on the page this catalog was built for.
struct YearBucket: Identifiable, Equatable {
    let year: Int
    let count: Int

    var id: Int { year }
}

/// One album that has at least one asset of the page's media type.
struct AlbumEntry: Identifiable, Equatable {
    let identifier: String
    let title: String
    let count: Int

    var id: String { identifier }
}

/// Everything the scope sheet shows for one page, counted once.
///
/// Built per page rather than per library: the photo page counts only photos and the video page
/// only videos, so an album full of videos is "empty" to the photo page and does not appear there.
struct ScopeCatalog: Equatable {
    /// Assets in the page's default scope — 所有照片 or 所有视频.
    let totalCount: Int
    /// Newest year first, matching the default sort order.
    let years: [YearBucket]
    let userAlbums: [AlbumEntry]
    let systemAlbums: [AlbumEntry]

    static let empty = ScopeCatalog(totalCount: 0, years: [], userAlbums: [], systemAlbums: [])

    /// Groups assets by the calendar year of their `creationDate`.
    ///
    /// One pass over the fetch result, which is what makes a per-year list affordable: fetching
    /// each year separately would mean one PhotoKit query per year just to draw the sheet.
    ///
    /// Assets with no `creationDate` get no bucket of their own. A "未知日期" group would be a scope
    /// the user cannot reason about, and PhotoKit offers no ordering within it. Those assets stay
    /// reachable through 所有照片, which is why the year counts can add up to less than
    /// `totalCount`.
    static func yearBuckets(
        of assets: PHFetchResult<PHAsset>,
        calendar: Calendar = .current
    ) -> [YearBucket] {
        var counts: [Int: Int] = [:]
        assets.enumerateObjects { asset, _, _ in
            guard let date = asset.creationDate else { return }
            counts[calendar.component(.year, from: date), default: 0] += 1
        }
        return counts
            .map { YearBucket(year: $0.key, count: $0.value) }
            .sorted { $0.year > $1.year }
    }

    /// Counts each album's assets of `mediaType`, dropping the ones that hold none.
    ///
    /// `PHFetchResult.count` is used rather than `estimatedAssetCount`, which is `NSNotFound` for
    /// most smart albums. The fetch does not read any asset into memory.
    static func albumEntries(
        _ collections: [PHAssetCollection],
        mediaType: PHAssetMediaType,
        service: PhotoLibraryService
    ) -> [AlbumEntry] {
        collections.compactMap { collection in
            let count = service.fetchAssets(in: collection, mediaType: mediaType).count
            guard count > 0 else { return nil }
            return AlbumEntry(
                identifier: collection.localIdentifier,
                title: collection.localizedTitle ?? "未命名相册",
                count: count
            )
        }
    }
}

/// Caches one `ScopeCatalog` per page and rebuilds them when the photo library changes.
///
/// Both pages share one instance, so switching tabs does not recount. Counting is the expensive
/// part of opening the scope sheet, and PRD section 16.9 requires that opening it twice does not
/// fetch twice.
@Observable
final class ScopeCatalogStore {
    private(set) var photos: ScopeCatalog?
    private(set) var videos: ScopeCatalog?
    /// Bumped on every invalidation, so an open sheet can notice and reload.
    ///
    /// A sheet copies the catalog into its own state when it appears, which is what keeps the list
    /// stable while the user reads it. Clearing the cache alone would leave that copy on screen
    /// until the sheet is dismissed; watching this counter gives the sheet something to react to.
    private(set) var generation = 0

    @ObservationIgnored private var libraryObserver: PhotoLibraryObserver?
    @ObservationIgnored private let observesLibrary: Bool

    /// Whether the change observer is registered. Lets a test assert that creating the store did
    /// not reach for the photo library.
    var isObservingLibrary: Bool { libraryObserver != nil }

    init(observesLibrary: Bool = true) {
        self.observesLibrary = observesLibrary
    }

    /// Starts watching the photo library, once.
    ///
    /// Deliberately not done in `init`. Registering touches `PHPhotoLibrary.shared()`, and on a
    /// library the user has not answered for yet that call alone raises the system permission
    /// prompt — before `PermissionView` has had a chance to explain why (PRD section 16.1). The
    /// store is created at launch, so an `init` that registered would ask on every cold start.
    ///
    /// Call this only once access is granted; calling it again is a no-op.
    func startObservingLibrary() {
        guard observesLibrary, libraryObserver == nil else { return }
        libraryObserver = PhotoLibraryObserver { [weak self] _ in
            // Resolve the weak reference before starting the task. Capturing the weak `self`
            // storage in the task's @Sendable closure is a Swift 6 concurrency error, while the
            // resolved constant is safe to hand over: the store is main-actor isolated.
            guard let self else { return }
            Task { @MainActor in self.invalidate() }
        }
    }

    /// Returns the cached catalog, building it first if the cache is cold.
    ///
    /// Built synchronously. The counting is a handful of PhotoKit queries plus one pass over the
    /// page's assets, which finishes inside the sheet's presentation animation; doing it
    /// asynchronously would trade that for a visible empty-then-filled flash and a loading state.
    func catalog(for kind: CullSessionKind, service: PhotoLibraryService) -> ScopeCatalog {
        if let cached = cached(for: kind) { return cached }

        let catalog = Self.build(for: kind, service: service)
        switch kind {
        case .photos: photos = catalog
        case .videos: videos = catalog
        }
        return catalog
    }

    /// Drops both catalogs.
    ///
    /// Both, not just the page that changed: a `PHChange` does not cheaply say which media types it
    /// touched, and a deletion usually affects whichever page is open next anyway.
    func invalidate() {
        photos = nil
        videos = nil
        generation += 1
    }

    private func cached(for kind: CullSessionKind) -> ScopeCatalog? {
        switch kind {
        case .photos: return photos
        case .videos: return videos
        }
    }

    private static func build(for kind: CullSessionKind, service: PhotoLibraryService) -> ScopeCatalog {
        let mediaType: PHAssetMediaType = kind == .videos ? .video : .image
        let assets = kind == .videos ? service.fetchAllVideos() : service.fetchAllPhotos()

        service.fetchAlbums()

        return ScopeCatalog(
            totalCount: assets.count,
            years: ScopeCatalog.yearBuckets(of: assets),
            userAlbums: ScopeCatalog.albumEntries(service.userAlbums, mediaType: mediaType, service: service),
            systemAlbums: ScopeCatalog.albumEntries(service.systemAlbums, mediaType: mediaType, service: service)
        )
    }
}
