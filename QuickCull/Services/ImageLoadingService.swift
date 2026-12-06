import Photos
#if canImport(UIKit)
import UIKit
#endif

final class ImageLoadingService {
    static let shared = ImageLoadingService()

    private let cachingManager = PHCachingImageManager()
    private let imageManager = PHImageManager.default()
    private var cachedIndexes: [Int] = []
    private var prefetchWindow = 2

    init() {
        cachingManager.allowsCachingHighQualityImages = true
    }

    func requestImage(
        for asset: PHAsset,
        targetSize: CGSize,
        contentMode: PHImageContentMode = .aspectFit,
        completion: @escaping (UIImage?) -> Void
    ) -> PHImageRequestID {
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.isNetworkAccessAllowed = true
        options.resizeMode = .fast

        return imageManager.requestImage(
            for: asset,
            targetSize: targetSize,
            contentMode: contentMode,
            options: options
        ) { image, _ in
            DispatchQueue.main.async {
                completion(image)
            }
        }
    }

    func requestFullImage(
        for asset: PHAsset,
        completion: @escaping (UIImage?) -> Void
    ) -> PHImageRequestID {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true
        options.resizeMode = .none

        return imageManager.requestImage(
            for: asset,
            targetSize: PHImageManagerMaximumSize,
            contentMode: .aspectFit,
            options: options
        ) { image, _ in
            DispatchQueue.main.async {
                completion(image)
            }
        }
    }

    func startCaching(
        assets: [PHAsset],
        targetSize: CGSize,
        contentMode: PHImageContentMode = .aspectFit
    ) {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        cachingManager.startCachingImages(
            for: assets,
            targetSize: targetSize,
            contentMode: contentMode,
            options: options
        )
    }

    func stopCaching(
        assets: [PHAsset],
        targetSize: CGSize,
        contentMode: PHImageContentMode = .aspectFit
    ) {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        cachingManager.stopCachingImages(
            for: assets,
            targetSize: targetSize,
            contentMode: contentMode,
            options: options
        )
    }

    func updateCacheWindow(
        around index: Int,
        in fetchResult: PHFetchResult<PHAsset>,
        targetSize: CGSize
    ) {
        let count = fetchResult.count
        guard count > 0 else { return }

        let start = max(0, index - prefetchWindow)
        let end = min(count - 1, index + prefetchWindow)
        let newRange = start...end
        let newIndexes = Array(newRange)

        let toStop = cachedIndexes.filter { !newIndexes.contains($0) }
        let toStart = newIndexes.filter { !cachedIndexes.contains($0) }

        if !toStop.isEmpty {
            let stopAssets = toStop.map { fetchResult.object(at: $0) }
            stopCaching(assets: stopAssets, targetSize: targetSize)
        }

        if !toStart.isEmpty {
            let startAssets = toStart.map { fetchResult.object(at: $0) }
            startCaching(assets: startAssets, targetSize: targetSize)
        }

        cachedIndexes = newIndexes
    }

    func stopAllCaching() {
        cachingManager.stopCachingImagesForAllAssets()
        cachedIndexes = []
    }
}
