import SwiftUI

struct PermissionView: View {
    let permissionManager: PhotoPermissionManager

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 64))
                .foregroundStyle(.secondary)

            Text("需要照片访问权限")
                .font(.title2.bold())

            if permissionManager.isDenied {
                Text("QuickCull 需要访问你的照片库才能帮你整理照片。请在系统设置中开启访问权限。")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)

                Button("打开系统设置") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("permission.openSettings")
            } else {
                Text("QuickCull 需要访问你的照片库，帮你快速整理照片和视频。")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)

                Button("允许访问照片") {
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
