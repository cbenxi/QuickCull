import SwiftUI
import Photos
import PhotosUI

struct SettingsView: View {
    let permissionManager: PhotoPermissionManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Photo Library") {
                    HStack {
                        Text("Permission Status")
                        Spacer()
                        Text(permissionStatusText)
                            .foregroundStyle(.secondary)
                    }

                    if permissionManager.hasLimitedAccess {
                        Button("Manage Selected Photos") {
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
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                    }
                }

                Section("About") {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0")
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        Text("Build")
                        Spacer()
                        Text(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1")
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Privacy") {
                    Label("All photos are processed on-device", systemImage: "lock.shield")
                    Label("No data uploaded to servers", systemImage: "icloud.slash")
                    Label("No ads, ever", systemImage: "hand.raised")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var permissionStatusText: String {
        switch permissionManager.authorizationStatus {
        case .authorized: return "Full Access"
        case .limited: return "Limited Access"
        case .denied: return "Denied"
        case .restricted: return "Restricted"
        case .notDetermined: return "Not Determined"
        @unknown default: return "Unknown"
        }
    }
}
