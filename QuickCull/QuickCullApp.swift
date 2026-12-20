//
//  QuickCullApp.swift
//  QuickCull
//
//  Created by cbx on 2026/11/8.
//

import SwiftUI
import Photos

@main
struct QuickCullApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var permissionManager = PhotoPermissionManager()
    @State private var photoLibraryService = PhotoLibraryService()
    @State private var tagStore = TagStore(
        userDefaults: ProcessInfo.processInfo.arguments.contains(QuickCullApp.inMemoryTagsArgument) ? nil : .standard
    )
    /// One quota for the whole app: both pages spend the same free allowance.
    @State private var deletionQuota = DeletionQuota(
        userDefaults: ProcessInfo.processInfo.arguments.contains(QuickCullApp.inMemoryQuotaArgument) ? nil : .standard
    )
    /// Both sessions share one store: they own separate records inside a single progress file.
    @State private var progressStore: CullProgressStoring
    /// Both pages share one catalog, so switching tabs does not recount the library.
    @State private var catalogStore = ScopeCatalogStore()
    @State private var session: CullSession

    init() {
        let store = QuickCullApp.makeProgressStore()
        _progressStore = State(initialValue: store)
        _session = State(initialValue: CullSession(kind: .photos, progressStore: store))
    }

    /// Launch argument used by UI tests so each launch starts with no saved tags.
    static let inMemoryTagsArgument = "-UITestInMemoryTags"
    /// Launch argument used by UI tests so each launch starts with no saved clean-up progress.
    static let inMemoryProgressArgument = "-UITestInMemoryProgress"
    /// Launch argument used by UI tests so each launch starts with the full free allowance.
    static let inMemoryQuotaArgument = "-UITestInMemoryQuota"

    /// Falls back to an in-memory store when Application Support is unreachable: the app still
    /// works, it just does not keep progress across launches.
    static func makeProgressStore() -> CullProgressStoring {
        if ProcessInfo.processInfo.arguments.contains(inMemoryProgressArgument) {
            return InMemoryCullProgressStore()
        }
        return FileCullProgressStore() ?? InMemoryCullProgressStore()
    }

    var body: some Scene {
        WindowGroup {
            ContentView(
                permissionManager: permissionManager,
                photoLibraryService: photoLibraryService,
                session: session,
                tagStore: tagStore,
                progressStore: progressStore,
                catalogStore: catalogStore,
                deletionQuota: deletionQuota
            )
            .task {
                if permissionManager.authorizationStatus == .notDetermined {
                    await permissionManager.requestAuthorization()
                }
            }
        }
    }
}
