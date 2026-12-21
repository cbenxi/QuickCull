import Foundation
import Testing
@testable import QuickCull

/// Covers the one-off first-run flags (PRD section 16.1).
@Suite("OnboardingFlags")
@MainActor
struct OnboardingFlagsTests {

    /// A fresh `UserDefaults` suite per test. The name is passed explicitly: a `#function` default
    /// would resolve to this helper's own name and hand every caller the same domain.
    private func makeDefaults(_ name: String) -> UserDefaults {
        let suite = "onboarding.test.\(name)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    @Test func aFirstRunHasNotSeenTheHint() {
        #expect(OnboardingFlags(userDefaults: nil).hasSeenGestureHint == false)
    }

    @Test func markingTheHintSeenSticksWithinTheRun() {
        let flags = OnboardingFlags(userDefaults: nil)

        flags.markGestureHintSeen()

        #expect(flags.hasSeenGestureHint)
    }

    /// Both a tap on the overlay and the first swipe can mark it seen, so this has to be harmless
    /// the second time.
    @Test func markingTwiceIsHarmless() {
        let flags = OnboardingFlags(userDefaults: nil)

        flags.markGestureHintSeen()
        flags.markGestureHintSeen()

        #expect(flags.hasSeenGestureHint)
    }

    @Test func theFlagSurvivesARelaunch() {
        let defaults = makeDefaults("relaunch")
        let key = "onboarding.hasSeenGestureHint"

        OnboardingFlags(userDefaults: defaults, storageKey: key).markGestureHintSeen()

        #expect(OnboardingFlags(userDefaults: defaults, storageKey: key).hasSeenGestureHint)
    }

    @Test func anUntouchedStoreStartsUnseen() {
        let defaults = makeDefaults("untouched")

        #expect(OnboardingFlags(userDefaults: defaults).hasSeenGestureHint == false)
    }

    @Test func aMemoryOnlyStoreWritesNothing() {
        let defaults = makeDefaults("memoryOnly")
        let key = "onboarding.hasSeenGestureHint"

        OnboardingFlags(userDefaults: nil, storageKey: key).markGestureHintSeen()

        #expect(defaults.bool(forKey: key) == false)
    }

    /// Photos and videos share one flag: seeing the hint on either page counts for both.
    @Test func separateInstancesOnOneStoreShareTheFlag() {
        let defaults = makeDefaults("shared")
        let key = "onboarding.hasSeenGestureHint"
        let photoPage = OnboardingFlags(userDefaults: defaults, storageKey: key)

        photoPage.markGestureHintSeen()

        let videoPage = OnboardingFlags(userDefaults: defaults, storageKey: key)
        #expect(videoPage.hasSeenGestureHint)
    }

    /// The UI-test hook behind AC5: a dedicated suite plus the reset starts a clean first run,
    /// and a later launch against the same suite — without the reset — reads the flag back.
    @Test func aSuiteLaunchStartsCleanAndKeepsTheFlagForTheNextLaunch() {
        let suite = "onboarding.test.appSuite"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }

        let firstLaunch = QuickCullApp.makeOnboardingFlags(
            arguments: ["-UITestOnboardingSuite", suite, "-UITestResetOnboarding"]
        )
        #expect(firstLaunch.hasSeenGestureHint == false)

        firstLaunch.markGestureHintSeen()

        let relaunch = QuickCullApp.makeOnboardingFlags(
            arguments: ["-UITestOnboardingSuite", suite]
        )
        #expect(relaunch.hasSeenGestureHint)
    }

    /// Without a suite, the reset keeps the existing UI-test behaviour: memory only, so a second
    /// launch is a first run again.
    @Test func resettingWithoutASuiteStaysInMemory() {
        let arguments = ["-UITestResetOnboarding"]

        let first = QuickCullApp.makeOnboardingFlags(arguments: arguments)
        first.markGestureHintSeen()

        let second = QuickCullApp.makeOnboardingFlags(arguments: arguments)
        #expect(second.hasSeenGestureHint == false)
    }
}
