import Photos

@Observable
final class PhotoLibraryService {
    private(set) var allPhotos: PHFetchResult<PHAsset>?
    private(set) var allVideos: PHFetchResult<PHAsset>?
    private(set) var albums: [PHAssetCollection] = []

    func fetchAllPhotos(sortOrder: CullSortOrder = .default) -> PHFetchResult<PHAsset> {
        let options = PHFetchOptions()
        options.sortDescriptors = sortOrder.sortDescriptors
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        let result = PHAsset.fetchAssets(with: options)
        allPhotos = result
        return result
    }

    func fetchAllVideos(sortOrder: CullSortOrder = .default) -> PHFetchResult<PHAsset> {
        let options = PHFetchOptions()
        options.sortDescriptors = sortOrder.sortDescriptors
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue)
        let result = PHAsset.fetchAssets(with: options)
        allVideos = result
        return result
    }

    /// Assets in an album, optionally limited to one media type. Albums hold photos and videos together.
    func fetchAssets(
        in collection: PHAssetCollection,
        mediaType: PHAssetMediaType? = nil,
        sortOrder: CullSortOrder = .default
    ) -> PHFetchResult<PHAsset> {
        let options = PHFetchOptions()
        options.sortDescriptors = sortOrder.sortDescriptors
        if let mediaType {
            options.predicate = NSPredicate(format: "mediaType == %d", mediaType.rawValue)
        }
        return PHAsset.fetchAssets(in: collection, options: options)
    }

    func fetchAlbums() {
        var result: [PHAssetCollection] = []

        let userAlbums = PHAssetCollection.fetchAssetCollections(
            with: .album, subtype: .any, options: nil
        )
        userAlbums.enumerateObjects { collection, _, _ in
            result.append(collection)
        }

        let smartAlbums = PHAssetCollection.fetchAssetCollections(
            with: .smartAlbum, subtype: .any, options: nil
        )
        smartAlbums.enumerateObjects { collection, _, _ in
            result.append(collection)
        }

        albums = result
    }
}
