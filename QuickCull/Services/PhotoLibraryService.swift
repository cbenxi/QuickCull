import Foundation
import Photos

@Observable
final class PhotoLibraryService {
    private(set) var allPhotos: PHFetchResult<PHAsset>?
    private(set) var allVideos: PHFetchResult<PHAsset>?
    /// Albums the user created. Shown above the system ones, because a hand-made album is a
    /// deliberate grouping and hits far more often than a smart album does.
    private(set) var userAlbums: [PHAssetCollection] = []
    /// Apple's smart albums, minus the ones `isExcluded(_:)` filters out.
    private(set) var systemAlbums: [PHAssetCollection] = []

    /// Whether every fetch should report an empty library. Only UI tests pass the launch argument:
    /// it lets the cleanup pages reach their empty state without erasing the seeded photos.
    private var reportsEmptyLibrary: Bool {
        ProcessInfo.processInfo.arguments.contains(QuickCullApp.emptyLibraryArgument)
    }

    /// An empty fetch result that reads nothing from the photo library.
    private static func emptyFetchResult() -> PHFetchResult<PHAsset> {
        PHAsset.fetchAssets(withLocalIdentifiers: [], options: nil)
    }

    func fetchAllPhotos(sortOrder: CullSortOrder = .default) -> PHFetchResult<PHAsset> {
        if reportsEmptyLibrary {
            let result = Self.emptyFetchResult()
            allPhotos = result
            return result
        }
        let options = PHFetchOptions()
        options.sortDescriptors = sortOrder.sortDescriptors
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        let result = PHAsset.fetchAssets(with: options)
        allPhotos = result
        return result
    }

    func fetchAllVideos(sortOrder: CullSortOrder = .default) -> PHFetchResult<PHAsset> {
        if reportsEmptyLibrary {
            let result = Self.emptyFetchResult()
            allVideos = result
            return result
        }
        let options = PHFetchOptions()
        options.sortDescriptors = sortOrder.sortDescriptors
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue)
        let result = PHAsset.fetchAssets(with: options)
        allVideos = result
        return result
    }

    /// Assets in an album, optionally limited to one media type. Albums hold photos and videos together.
    ///
    /// Callers that represent one page should always pass a media type: leaving it nil counts an
    /// album's videos towards the photo page, and vice versa.
    func fetchAssets(
        in collection: PHAssetCollection,
        mediaType: PHAssetMediaType? = nil,
        sortOrder: CullSortOrder = .default
    ) -> PHFetchResult<PHAsset> {
        if reportsEmptyLibrary { return Self.emptyFetchResult() }
        let options = PHFetchOptions()
        options.sortDescriptors = sortOrder.sortDescriptors
        if let mediaType {
            options.predicate = NSPredicate(format: "mediaType == %d", mediaType.rawValue)
        }
        return PHAsset.fetchAssets(in: collection, options: options)
    }

    /// Assets of one media type created in a given calendar year.
    ///
    /// PhotoKit has no year-based collection — the `.moment` collections were removed in iOS 13 —
    /// so the year is expressed as a `creationDate` range. The range is half-open: a photo taken at
    /// midnight on New Year's Day belongs to the year that is starting, not the one that ended.
    ///
    /// `calendar` decides where the year boundaries fall, and must match the one that grouped the
    /// assets into years in the first place (see `ScopeCatalog.yearBuckets`), or a photo near a
    /// boundary could be counted in one year and fetched into another.
    func fetchAssets(
        inYear year: Int,
        mediaType: PHAssetMediaType,
        sortOrder: CullSortOrder = .default,
        calendar: Calendar = .current
    ) -> PHFetchResult<PHAsset>? {
        if reportsEmptyLibrary { return Self.emptyFetchResult() }
        guard let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
              let end = calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1)) else {
            return nil
        }

        let options = PHFetchOptions()
        options.sortDescriptors = sortOrder.sortDescriptors
        options.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [
            NSPredicate(format: "mediaType == %d", mediaType.rawValue),
            NSPredicate(format: "creationDate >= %@ AND creationDate < %@", start as NSDate, end as NSDate),
        ])
        return PHAsset.fetchAssets(with: options)
    }

    /// Smart albums that must never appear as a clean-up scope.
    ///
    /// 已隐藏 holds what the user deliberately hid, which this app should not surface.
    ///
    /// PRD section 16.9 also asks for 最近删除 to be filtered. There is nothing to filter: the
    /// public SDK has no `smartAlbumRecentlyDeleted` subtype, and PhotoKit does not return that
    /// album from `fetchAssetCollections` at all. The requirement is satisfied by the API rather
    /// than by this function — which is why there is no case for it here.
    static func isExcluded(_ collection: PHAssetCollection) -> Bool {
        switch collection.assetCollectionSubtype {
        case .smartAlbumAllHidden:
            return true
        default:
            return false
        }
    }

    /// Reloads both album lists.
    ///
    /// Empty albums are not filtered here: whether an album is empty depends on the media type of
    /// the page asking, and this service does not know which page that is. `ScopeCatalog` drops
    /// them once it has counted.
    func fetchAlbums() {
        if reportsEmptyLibrary {
            userAlbums = []
            systemAlbums = []
            return
        }
        var user: [PHAssetCollection] = []
        var system: [PHAssetCollection] = []

        PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
            .enumerateObjects { collection, _, _ in
                guard !Self.isExcluded(collection) else { return }
                user.append(collection)
            }

        PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: .any, options: nil)
            .enumerateObjects { collection, _, _ in
                guard !Self.isExcluded(collection) else { return }
                system.append(collection)
            }

        userAlbums = user
        systemAlbums = system
    }
}
