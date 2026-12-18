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
    let tagStore: TagStore
    @State private var videoSession = CullSession()
    @State private var selectedTab: AppTab = .photos

    enum AppTab {
        case photos, videos
    }

    var body: some View {
        Group {
            if permissionManager.hasAccess {
                TabView(selection: $selectedTab) {
                    Tab("照片", systemImage: "photo.on.rectangle", value: .photos) {
                        PhotoCleanupView(
                            session: session,
                            photoLibraryService: photoLibraryService,
                            permissionManager: permissionManager,
                            tagStore: tagStore
                        )
                    }

                    Tab("视频", systemImage: "video", value: .videos) {
                        NavigationStack {
                            VideoCleanupView(
                                session: videoSession,
                                photoLibraryService: photoLibraryService,
                                tagStore: tagStore
                            )
                        }
                    }
                }
            } else {
                PermissionView(permissionManager: permissionManager)
            }
        }
        .onChange(of: orientationMask, initial: true) { _, mask in
            OrientationManager.shared.update(to: mask)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            permissionManager.checkCurrentStatus()
        }
    }

    private var orientationMask: UIInterfaceOrientationMask {
        OrientationManager.mask(hasAccess: permissionManager.hasAccess, isVideoTab: selectedTab == .videos)
    }
}
