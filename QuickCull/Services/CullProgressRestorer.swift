import Photos

/// Rebuilds a page's fetch result, scope and marks from the saved progress file.
///
/// Every path returns a usable outcome: a missing, unreadable or unusable record simply yields the
/// page's default scope with no marks, so a cold start never fails because of saved progress.
struct CullProgressRestorer {
    let photoLibraryService: PhotoLibraryService

    struct Outcome {
        let assets: PHFetchResult<PHAsset>
        let scope: CullScope
        let sortOrder: CullSortOrder
        /// Empty when the scope could not be rebuilt, so the page starts fresh.
        let marks: [String: String]
        let positionAnchors: [String]
    }

    /// - Parameters:
    ///   - record: The saved record for this page, or nil when there is nothing to restore.
    ///   - kind: Which page is being restored. Decides the default scope, and whether an album
    ///     scope is limited to videos.
    func restore(_ record: CullProgressRecord?, kind: CullSessionKind) -> Outcome {
        let sortOrder = record?.sortOrder ?? .default
        guard let record else { return freshOutcome(kind: kind, sortOrder: sortOrder) }

        switch record.scope.kind {
        case .allPhotos:
            return outcome(photoLibraryService.fetchAllPhotos(sortOrder: sortOrder), record, sortOrder)
        case .allVideos:
            return outcome(photoLibraryService.fetchAllVideos(sortOrder: sortOrder), record, sortOrder)
        case .album:
            guard let identifier = record.scope.albumIdentifier,
                  let album = Self.fetchAlbum(identifier) else {
                // The album was deleted while the app was closed. Fall back to the page's default
                // scope and drop the marks: they belonged to a list that no longer exists.
                return freshOutcome(kind: kind, sortOrder: sortOrder)
            }
            let assets = photoLibraryService.fetchAssets(
                in: album,
                mediaType: kind == .videos ? .video : nil,
                sortOrder: sortOrder
            )
            return outcome(assets, record, sortOrder)
        }
    }

    private func outcome(
        _ assets: PHFetchResult<PHAsset>,
        _ record: CullProgressRecord,
        _ sortOrder: CullSortOrder
    ) -> Outcome {
        Outcome(
            assets: assets,
            scope: record.scope,
            sortOrder: sortOrder,
            marks: record.marks,
            positionAnchors: record.positionAnchors
        )
    }

    private func freshOutcome(kind: CullSessionKind, sortOrder: CullSortOrder) -> Outcome {
        let scope = CullScope.default(for: kind)
        let assets = kind == .videos
            ? photoLibraryService.fetchAllVideos(sortOrder: sortOrder)
            : photoLibraryService.fetchAllPhotos(sortOrder: sortOrder)
        return Outcome(
            assets: assets,
            scope: scope,
            sortOrder: sortOrder,
            marks: [:],
            positionAnchors: []
        )
    }

    private static func fetchAlbum(_ identifier: String) -> PHAssetCollection? {
        PHAssetCollection.fetchAssetCollections(
            withLocalIdentifiers: [identifier],
            options: nil
        ).firstObject
    }
}
