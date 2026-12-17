import Photos

/// Calls `handler` whenever the photo library changes.
///
/// PhotoKit calls `photoLibraryDidChange` on a background queue, so the handler must hop to the
/// main actor before it touches UI state. The observer registers on creation and unregisters when
/// it is released.
final class PhotoLibraryObserver: NSObject, PHPhotoLibraryChangeObserver {
    private let handler: @Sendable (PHChange) -> Void

    init(handler: @escaping @Sendable (PHChange) -> Void) {
        self.handler = handler
        super.init()
        PHPhotoLibrary.shared().register(self)
    }

    deinit {
        PHPhotoLibrary.shared().unregisterChangeObserver(self)
    }

    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        handler(changeInstance)
    }
}
