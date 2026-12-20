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
    ///   - kind: Which page is being restored. Decides the default scope, and the media type an
    ///     album or year scope is limited to.
    func restore(_ record: CullProgressRecord?, kind: CullSessionKind) -> Outcome {
        let sortOrder = record?.sortOrder ?? .default
        guard let record,
              let assets = fetchResult(for: record.scope, kind: kind, sortOrder: sortOrder) else {
            // Nothing saved, or the saved scope no longer exists — a deleted album, say. Fall back
            // to the page's default scope and drop the marks: they belonged to a list that is gone.
            //
            // This is the one place that does not apply the limited-access rule, deliberately.
            // Under `.limited` an album the user did not include is indistinguishable from one
            // they deleted, so both land here. Dropping the marks is safe anyway: `adoptRestored`
            // then runs with `prunesSavedMarks` false and skips the write-back, so the saved album
            // record stays in the file untouched. The marks are not written away — this run just
            // starts on the default scope instead, and a later full-access launch finds the album
            // record exactly as it was.
            return freshOutcome(kind: kind, sortOrder: sortOrder)
        }
        return Outcome(
            assets: assets,
            scope: record.scope,
            sortOrder: sortOrder,
            marks: record.marks,
            positionAnchors: record.positionAnchors
        )
    }

    /// Builds the fetch result a scope stands for.
    ///
    /// Used both to restore a saved scope on a cold start and to re-fetch the scope already in
    /// effect when the sort order changes — the two need exactly the same mapping from `CullScope`
    /// to `PHFetchResult`.
    ///
    /// - Returns: nil when the scope cannot be rebuilt: an album that is gone, or a year scope
    ///   whose year is missing. The caller decides what that means — a cold start falls back to the
    ///   default scope, while a sort change keeps the list it already has.
    func fetchResult(
        for scope: CullScope,
        kind: CullSessionKind,
        sortOrder: CullSortOrder
    ) -> PHFetchResult<PHAsset>? {
        let mediaType: PHAssetMediaType = kind == .videos ? .video : .image

        switch scope.kind {
        case .allPhotos:
            return photoLibraryService.fetchAllPhotos(sortOrder: sortOrder)
        case .allVideos:
            return photoLibraryService.fetchAllVideos(sortOrder: sortOrder)
        case .album:
            guard let identifier = scope.albumIdentifier,
                  let album = Self.fetchAlbum(identifier) else { return nil }
            return photoLibraryService.fetchAssets(
                in: album,
                mediaType: mediaType,
                sortOrder: sortOrder
            )
        case .year:
            guard let year = scope.year else { return nil }
            return photoLibraryService.fetchAssets(
                inYear: year,
                mediaType: mediaType,
                sortOrder: sortOrder
            )
        }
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
