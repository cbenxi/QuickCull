import Foundation
import Observation

/// One-off things the user has already been shown.
///
/// Only the gesture hint for now (PRD section 16.1). Kept as a named type rather than a loose
/// `UserDefaults` key so the next first-run flag has somewhere obvious to go, and so tests can
/// start from "never seen" without touching the real defaults.
///
/// Lives in `UserDefaults`: the kind of small per-device setting that store is for. It does not
/// sync, so a new phone shows the hint again — which is the behaviour we want anyway, since the
/// hint teaches this app's gestures and a fresh install is a fresh first run. (PRD section 16.1
/// says "以本机标志位记录" — a per-device flag.)
@Observable
final class OnboardingFlags {
    /// Whether the swipe hint overlay has been dismissed.
    ///
    /// One flag for both pages on purpose. The gestures are the same on each — swipe sideways to
    /// delete, up or down to keep — so a user who has seen it on photos has learned it for videos
    /// too, and showing it again would be a second interruption teaching nothing new.
    private(set) var hasSeenGestureHint: Bool

    private let userDefaults: UserDefaults?
    private let storageKey: String

    /// - Parameters:
    ///   - userDefaults: Where the flags are persisted. Pass `nil` for a memory-only store, as
    ///     tests do, so every run starts as a first run.
    ///   - storageKey: The `UserDefaults` key holding the gesture hint flag.
    init(
        userDefaults: UserDefaults? = UserDefaults.standard,
        storageKey: String = "onboarding.hasSeenGestureHint"
    ) {
        self.userDefaults = userDefaults
        self.storageKey = storageKey
        hasSeenGestureHint = userDefaults?.bool(forKey: storageKey) ?? false
    }

    /// Records that the hint has been seen. Safe to call repeatedly — the first swipe and a tap on
    /// the overlay can both arrive.
    func markGestureHintSeen() {
        guard !hasSeenGestureHint else { return }
        hasSeenGestureHint = true
        userDefaults?.set(true, forKey: storageKey)
    }
}
