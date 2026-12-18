import UIKit

/// Holds the interface orientations the app currently allows and asks UIKit to re-evaluate when
/// they change. AppDelegate reads `supportedOrientations`; ContentView writes it via `update(to:)`.
final class OrientationManager {
    static let shared = OrientationManager()
    private(set) var supportedOrientations: UIInterfaceOrientationMask = .portrait

    /// Orientation rule for the app: the video tab may rotate, everything else stays portrait.
    static func mask(hasAccess: Bool, isVideoTab: Bool) -> UIInterfaceOrientationMask {
        hasAccess && isVideoTab ? .allButUpsideDown : .portrait
    }

    func update(to mask: UIInterfaceOrientationMask) {
        guard mask != supportedOrientations else { return }
        supportedOrientations = mask
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            // Leaving the video tab while in landscape: rotate back right away instead of
            // waiting for the user to turn the device. Harmless when already portrait.
            if mask == .portrait {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { error in
                    #if DEBUG
                    print("Orientation update failed: \(error)")
                    #endif
                }
            }
        }
    }
}
