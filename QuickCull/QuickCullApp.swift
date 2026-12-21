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
    /// One set of first-run flags: the gesture hint is shown once across both pages.
    @State private var onboardingFlags = QuickCullApp.makeOnboardingFlags()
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
    /// Launch argument used by UI tests so each launch behaves as a first run.
    static let resetOnboardingArgument = "-UITestResetOnboarding"
    /// Launch argument used by UI tests to keep the first-run flags in a dedicated defaults suite.
    /// Its value is the suite name; see `makeOnboardingFlags(arguments:)`.
    static let onboardingSuiteArgument = "-UITestOnboardingSuite"
    /// Launch argument used by UI tests to make the photo library look empty, so the cleanup
    /// pages reach their empty state without erasing the simulator's seeded photos.
    static let emptyLibraryArgument = "-UITestEmptyLibrary"

    /// Where the first-run flags live for this launch.
    ///
    /// - Normal launches: `UserDefaults.standard`, so the hint stays dismissed across cold starts.
    /// - `-UITestResetOnboarding` alone: memory only, so every UI test launch is a first run.
    /// - `-UITestOnboardingSuite <name>`: a dedicated suite that outlives the process, which is
    ///   what lets a UI test prove the flag is really persisted. Combined with
    ///   `-UITestResetOnboarding`, the suite is cleared first: the first launch of such a test
    ///   starts clean, and its relaunch omits the reset so it reads what the first launch wrote.
    static func makeOnboardingFlags(arguments: [String] = ProcessInfo.processInfo.arguments) -> OnboardingFlags {
        if let suite = argumentValue(onboardingSuiteArgument, in: arguments),
           let defaults = UserDefaults(suiteName: suite) {
            if arguments.contains(resetOnboardingArgument) {
                defaults.removePersistentDomain(forName: suite)
            }
            return OnboardingFlags(userDefaults: defaults)
        }
        return OnboardingFlags(userDefaults: arguments.contains(resetOnboardingArgument) ? nil : .standard)
    }

    /// The value that follows `flag` in the launch arguments, if any. A leading dash means the
    /// flag was passed without a value, so it is treated as absent.
    private static func argumentValue(_ flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag),
              arguments.indices.contains(index + 1),
              !arguments[index + 1].hasPrefix("-") else { return nil }
        return arguments[index + 1]
    }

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
                deletionQuota: deletionQuota,
                onboardingFlags: onboardingFlags
            )
            // No photo request here, deliberately. iOS grants exactly one chance at the system
            // prompt, and asking before the user has seen anything spends it on a stranger. The
            // request now comes from PermissionView, after the app has said what it wants access
            // for (PRD section 16.1, section 12).
        }
    }
}
