//
//  ContentView.swift
//  QuickCull
//
//  Created by cbx on 2026/11/8.
//

import SwiftUI

struct ContentView: View {
    let permissionManager: PhotoPermissionManager
    let photoLibraryService: PhotoLibraryService
    let session: CullSession
    @State private var videoSession = CullSession()
    @State private var selectedTab: AppTab = .photos

    enum AppTab {
        case photos, videos
    }

    var body: some View {
        Group {
            if permissionManager.hasAccess {
                TabView(selection: $selectedTab) {
                    Tab("Photos", systemImage: "photo.on.rectangle", value: .photos) {
                        PhotoCleanupView(
                            session: session,
                            photoLibraryService: photoLibraryService,
                            permissionManager: permissionManager
                        )
                    }

                    Tab("Videos", systemImage: "video", value: .videos) {
                        NavigationStack {
                            VideoCleanupView(
                                session: videoSession,
                                photoLibraryService: photoLibraryService
                            )
                        }
                    }
                }
            } else {
                PermissionView(permissionManager: permissionManager)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            permissionManager.checkCurrentStatus()
        }
    }
}
