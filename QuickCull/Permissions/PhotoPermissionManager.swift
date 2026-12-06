import Photos

@Observable
final class PhotoPermissionManager {
    private(set) var authorizationStatus: PHAuthorizationStatus = .notDetermined

    var hasFullAccess: Bool {
        authorizationStatus == .authorized
    }

    var hasLimitedAccess: Bool {
        authorizationStatus == .limited
    }

    var hasAccess: Bool {
        hasFullAccess || hasLimitedAccess
    }

    var isDenied: Bool {
        authorizationStatus == .denied || authorizationStatus == .restricted
    }

    init() {
        authorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    func requestAuthorization() async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        await MainActor.run {
            authorizationStatus = status
        }
    }

    func checkCurrentStatus() {
        authorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }
}
