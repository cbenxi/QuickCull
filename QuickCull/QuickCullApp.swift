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
    @State private var session = CullSession()
    @State private var tagStore = TagStore()

    var body: some Scene {
        WindowGroup {
            ContentView(
                permissionManager: permissionManager,
                photoLibraryService: photoLibraryService,
                session: session,
                tagStore: tagStore
            )
            .task {
                if permissionManager.authorizationStatus == .notDetermined {
                    await permissionManager.requestAuthorization()
                }
            }
        }
    }
}
