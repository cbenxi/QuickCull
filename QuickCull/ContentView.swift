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
    let progressStore: CullProgressStoring
    let catalogStore: ScopeCatalogStore
    let deletionQuota: DeletionQuota
    let onboardingFlags: OnboardingFlags
    @State private var videoSession: CullSession
    @State private var selectedTab: AppTab = .photos
    @Environment(\.scenePhase) private var scenePhase

    init(
        permissionManager: PhotoPermissionManager,
        photoLibraryService: PhotoLibraryService,
        session: CullSession,
        tagStore: TagStore,
        progressStore: CullProgressStoring,
        catalogStore: ScopeCatalogStore,
        deletionQuota: DeletionQuota,
        onboardingFlags: OnboardingFlags
    ) {
        self.permissionManager = permissionManager
        self.photoLibraryService = photoLibraryService
        self.session = session
        self.tagStore = tagStore
        self.progressStore = progressStore
        self.catalogStore = catalogStore
        self.deletionQuota = deletionQuota
        self.onboardingFlags = onboardingFlags
        // Shares the photo page's store, writing to the video record inside the same file.
        _videoSession = State(initialValue: CullSession(kind: .videos, progressStore: progressStore))
    }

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
                            tagStore: tagStore,
                            progressStore: progressStore,
                            catalogStore: catalogStore,
                            deletionQuota: deletionQuota,
                            onboardingFlags: onboardingFlags
                        )
                    }

                    Tab("视频", systemImage: "video", value: .videos) {
                        NavigationStack {
                            VideoCleanupView(
                                session: videoSession,
                                photoLibraryService: photoLibraryService,
                                tagStore: tagStore,
                                progressStore: progressStore,
                                catalogStore: catalogStore,
                                deletionQuota: deletionQuota,
                                onboardingFlags: onboardingFlags
                            )
                        }
                    }
                }
            } else {
                PermissionView(permissionManager: permissionManager)
            }
        }
        .onChange(of: permissionManager.hasAccess, initial: true) { _, hasAccess in
            // Only now: registering a change observer touches PHPhotoLibrary.shared(), which on an
            // unanswered library raises the system prompt by itself.
            guard hasAccess else { return }
            catalogStore.startObservingLibrary()
        }
        .onChange(of: orientationMask, initial: true) { _, mask in
            OrientationManager.shared.update(to: mask)
        }
        .onChange(of: scenePhase) { _, phase in
            // Closes the gap between the last swipe and the merged write at the end of the run
            // loop turn. Progress is written as marks change, so this only tops up the last one.
            guard phase != .active else { return }
            session.flushPendingProgress()
            videoSession.flushPendingProgress()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            permissionManager.checkCurrentStatus()
        }
    }

    private var orientationMask: UIInterfaceOrientationMask {
        OrientationManager.mask(hasAccess: permissionManager.hasAccess, isVideoTab: selectedTab == .videos)
    }
}
