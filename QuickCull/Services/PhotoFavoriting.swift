import Photos

/// Reads and writes the system photo library's favorite flag.
///
/// Favorites belong to the photo itself, not to a clean-up session (PRD 5.5). Views depend on
/// this protocol rather than PhotoKit directly, so tests can model a photo library — including a
/// refused write under limited access — without touching the real one.
@MainActor
protocol PhotoFavoriting {
    /// Whether the system photo library currently marks this photo as a favorite.
    func isFavorite(identifier: String) -> Bool

    /// Writes the favorite flag for one photo through PhotoKit.
    /// - Returns: Whether the photo library saved the change. False covers a refused write, such
    ///   as an asset the user has not granted under limited access.
    func setFavorite(_ isFavorite: Bool, forIdentifier identifier: String) async -> Bool
}

/// Reads and writes favorites through PhotoKit.
///
/// Never call this from a `@MainActor` unit-test suite: `PHPhotoLibrary.performChanges` completes
/// on the main queue, so awaiting it there deadlocks. Tests inject a fake instead.
struct SystemPhotoFavoriter: PhotoFavoriting {
    func isFavorite(identifier: String) -> Bool {
        asset(forIdentifier: identifier)?.isFavorite ?? false
    }

    func setFavorite(_ isFavorite: Bool, forIdentifier identifier: String) async -> Bool {
        guard let asset = asset(forIdentifier: identifier) else { return false }

        return await withCheckedContinuation { continuation in
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest(for: asset).isFavorite = isFavorite
            } completionHandler: { success, _ in
                continuation.resume(returning: success)
            }
        }
    }

    private func asset(forIdentifier identifier: String) -> PHAsset? {
        PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject
    }
}
