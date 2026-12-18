import SwiftUI
import Photos

struct ShareHelper {
    static let photoFailureMessage = "无法获取原始照片，请稍后重试"
    static let videoFailureMessage = "无法获取原始视频，请稍后重试"

    /// Shares the original photo or video file of `asset` through the system share sheet.
    /// When the original cannot be read, the share sheet is not shown and `onFailure` receives
    /// a message for the user. Nothing in the clean-up session changes either way.
    @MainActor
    static func share(
        asset: PHAsset,
        from viewController: UIViewController? = nil,
        onFailure: @escaping (String) -> Void
    ) {
        Task {
            do {
                let fileURL = try await writeOriginal(of: asset)
                let activityVC = UIActivityViewController(
                    activityItems: [fileURL],
                    applicationActivities: nil
                )
                activityVC.completionWithItemsHandler = { _, _, _, _ in
                    try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent())
                }
                if !presentActivityVC(activityVC, from: viewController) {
                    try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent())
                    onFailure(failureMessage(for: asset))
                }
            } catch {
                onFailure(failureMessage(for: asset))
            }
        }
    }

    private enum ShareError: Error {
        case noOriginalResource
    }

    /// Writes the original photo or video into a new temporary folder and returns the file URL.
    /// The file keeps its original name, so the share target shows the real file name.
    @MainActor
    private static func writeOriginal(of asset: PHAsset) async throws -> URL {
        let resourceType: PHAssetResourceType = asset.mediaType == .video ? .video : .photo
        guard let resource = PHAssetResource.assetResources(for: asset)
            .first(where: { $0.type == resourceType }) else {
            throw ShareError.noOriginalResource
        }

        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fileURL = folder.appendingPathComponent(resource.originalFilename)

        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        do {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                PHAssetResourceManager.default().writeData(
                    for: resource,
                    toFile: fileURL,
                    options: options
                ) { error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume()
                    }
                }
            }
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
        return fileURL
    }

    private static func failureMessage(for asset: PHAsset) -> String {
        asset.mediaType == .video ? videoFailureMessage : photoFailureMessage
    }

    /// Presents the share sheet. Returns `false` when there is no view controller to present from.
    @MainActor
    private static func presentActivityVC(_ activityVC: UIActivityViewController, from viewController: UIViewController?) -> Bool {
        var presenter = viewController ?? UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .rootViewController
        // Present from the top-most controller; presenting from one that already shows something fails.
        while let presented = presenter?.presentedViewController, !presented.isBeingDismissed {
            presenter = presented
        }
        guard let presenter else { return false }

        // iPad popover support
        if let popover = activityVC.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(
                x: presenter.view.bounds.midX,
                y: presenter.view.bounds.midY,
                width: 0, height: 0
            )
        }

        presenter.present(activityVC, animated: true)
        return true
    }
}
