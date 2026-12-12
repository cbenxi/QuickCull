import SwiftUI
import Photos
import PhotosUI

struct SettingsView: View {
    let permissionManager: PhotoPermissionManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("照片库") {
                    HStack {
                        Text("权限状态")
                        Spacer()
                        Text(permissionStatusText)
                            .foregroundStyle(.secondary)
                    }

                    if permissionManager.hasLimitedAccess {
                        Button("管理可访问的照片") {
                            PHPhotoLibrary.shared().presentLimitedLibraryPicker(
                                from: UIApplication.shared.connectedScenes
                                    .compactMap { $0 as? UIWindowScene }
                                    .flatMap(\.windows)
                                    .first(where: \.isKeyWindow)?
                                    .rootViewController ?? UIViewController()
                            )
                        }
                    }

                    if permissionManager.isDenied {
                        Button("打开系统设置") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                    }
                }

                Section("关于") {
                    HStack {
                        Text("版本")
                        Spacer()
                        Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        Text("构建号")
                        Spacer()
                        Text(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1")
                            .foregroundStyle(.secondary)
                    }
                }

                Section("隐私") {
                    Label("照片仅在本机处理", systemImage: "lock.shield")
                    Label("不会上传照片到服务器", systemImage: "icloud.slash")
                    Label("完全无广告", systemImage: "hand.raised")
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private var permissionStatusText: String {
        switch permissionManager.authorizationStatus {
        case .authorized: return "完全访问"
        case .limited: return "有限访问"
        case .denied: return "已拒绝"
        case .restricted: return "受限制"
        case .notDetermined: return "未决定"
        @unknown default: return "未知"
        }
    }
}
