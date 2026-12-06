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
    @State private var permissionManager = PhotoPermissionManager()
    @State private var photoLibraryService = PhotoLibraryService()
    @State private var session = CullSession()

    var body: some Scene {
        WindowGroup {
            ContentView(
                permissionManager: permissionManager,
                photoLibraryService: photoLibraryService,
                session: session
            )
            .task {
                if permissionManager.authorizationStatus == .notDetermined {
                    await permissionManager.requestAuthorization()
                }
            }
        }
    }
}
