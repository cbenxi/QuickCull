import SwiftUI
import Photos

struct ShareHelper {
    static func share(asset: PHAsset, from viewController: UIViewController? = nil) {
        let options: PHContentEditingInputRequestOptions = {
            let opts = PHContentEditingInputRequestOptions()
            opts.isNetworkAccessAllowed = true
            return opts
        }()

        asset.requestContentEditingInput(with: options) { input, _ in
            DispatchQueue.main.async {
                guard let url = input?.fullSizeImageURL ?? (asset.mediaType == .video ? nil : nil) else {
                    // For videos, use a different approach
                    if asset.mediaType == .video {
                        shareVideo(asset: asset, from: viewController)
                    }
                    return
                }

                let activityVC = UIActivityViewController(
                    activityItems: [url],
                    applicationActivities: nil
                )

                presentActivityVC(activityVC, from: viewController)
            }
        }
    }

    private static func shareVideo(asset: PHAsset, from viewController: UIViewController?) {
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true

        PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { avAsset, _, _ in
            DispatchQueue.main.async {
                guard let urlAsset = avAsset as? AVURLAsset else { return }

                let activityVC = UIActivityViewController(
                    activityItems: [urlAsset.url],
                    applicationActivities: nil
                )

                presentActivityVC(activityVC, from: viewController)
            }
        }
    }

    private static func presentActivityVC(_ activityVC: UIActivityViewController, from viewController: UIViewController?) {
        let presenter = viewController ?? UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .rootViewController

        // iPad popover support
        if let popover = activityVC.popoverPresentationController {
            popover.sourceView = presenter?.view
            popover.sourceRect = CGRect(
                x: (presenter?.view.bounds.midX ?? 0),
                y: (presenter?.view.bounds.midY ?? 0),
                width: 0, height: 0
            )
        }

        presenter?.present(activityVC, animated: true)
    }
}
