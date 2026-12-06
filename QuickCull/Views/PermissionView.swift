import SwiftUI

struct PermissionView: View {
    let permissionManager: PhotoPermissionManager

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 64))
                .foregroundStyle(.secondary)

            Text("Photo Access Required")
                .font(.title2.bold())

            if permissionManager.isDenied {
                Text("QuickCull needs access to your photo library to help you clean up photos. Please enable access in Settings.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)

                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("permission.openSettings")
            } else {
                Text("QuickCull needs access to your photo library to help you quickly review and clean up photos and videos.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)

                Button("Allow Photo Access") {
                    Task {
                        await permissionManager.requestAuthorization()
                    }
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("permission.allow")
            }

            Spacer()
        }
    }
}
