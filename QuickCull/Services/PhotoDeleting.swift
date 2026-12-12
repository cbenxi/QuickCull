import Photos

/// Deletes photos by local identifier.
///
/// Views depend on this protocol rather than PhotoKit directly, so tests can record what would be
/// deleted without touching the photo library.
@MainActor
protocol PhotoDeleting {
    /// Returns true when the deletion was saved to the photo library.
    func delete(identifiers: [String]) async -> Bool
}

/// Deletes photos through PhotoKit. iOS shows its own confirmation prompt before anything is removed.
struct SystemPhotoDeleter: PhotoDeleting {
    func delete(identifiers: [String]) async -> Bool {
        let fetched = PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: nil)
        let assets = (0..<fetched.count).map { fetched.object(at: $0) }

        // None of the identifiers still exist, so there is nothing left to delete.
        guard !assets.isEmpty else { return true }

        return await withCheckedContinuation { continuation in
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(assets as NSFastEnumeration)
            } completionHandler: { success, _ in
                continuation.resume(returning: success)
            }
        }
    }
}
