import Photos

/// The result of a deletion request.
///
/// Carries how many assets were actually removed, not how many were asked for. The two differ
/// whenever an identifier no longer resolves — a photo deleted in the Photos app, say, before this
/// session's `PHChange` callback caught up. Callers that charge the user for deletions must use
/// `deletedCount`, or they bill for photos nobody deleted.
struct DeletionResult: Equatable {
    /// Whether the photo library saved the change. False also covers the user tapping Cancel in the
    /// system prompt, which is a normal way to back out rather than an error.
    let saved: Bool
    /// Assets this request actually removed. Zero whenever `saved` is false.
    let deletedCount: Int

    static let failed = DeletionResult(saved: false, deletedCount: 0)

    static func succeeded(_ count: Int) -> DeletionResult {
        DeletionResult(saved: true, deletedCount: count)
    }
}

/// Deletes photos by local identifier.
///
/// Views depend on this protocol rather than PhotoKit directly, so tests can record what would be
/// deleted without touching the photo library.
@MainActor
protocol PhotoDeleting {
    func delete(identifiers: [String]) async -> DeletionResult
}

/// Deletes photos through PhotoKit. iOS shows its own confirmation prompt before anything is removed.
struct SystemPhotoDeleter: PhotoDeleting {
    func delete(identifiers: [String]) async -> DeletionResult {
        let fetched = PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: nil)
        let assets = (0..<fetched.count).map { fetched.object(at: $0) }

        // None of the identifiers still exist, so there is nothing left to delete. This counts as
        // success — the photos are gone, which is what was asked for — but it deleted nothing, so
        // it must not be charged for.
        guard !assets.isEmpty else { return .succeeded(0) }

        return await withCheckedContinuation { continuation in
            PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(assets as NSFastEnumeration)
            } completionHandler: { success, _ in
                // Only the assets that still resolved were part of the request, so that is the
                // number removed — never `identifiers.count`.
                continuation.resume(returning: success ? .succeeded(assets.count) : .failed)
            }
        }
    }
}
