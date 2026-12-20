import Foundation
import Testing
@testable import QuickCull

/// Covers the free deletion allowance: counting, persistence, and the copy it produces
/// (PRD section 16.8).
@Suite("DeletionQuota")
@MainActor
struct DeletionQuotaTests {

    /// A fresh `UserDefaults` suite per test.
    ///
    /// The name must be passed explicitly: a `#function` default would resolve to this helper's own
    /// name, handing every caller the same domain. That is invisible while these tests are
    /// synchronous and `@MainActor`, and would start failing the moment one became `async`.
    private func makeDefaults(_ name: String) -> UserDefaults {
        let suite = "quota.test.\(name)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    // MARK: - Starting state

    @Test func aNewQuotaIsUntouched() {
        let quota = DeletionQuota(userDefaults: nil)

        #expect(quota.usedCount == 0)
        #expect(quota.remaining == DeletionQuota.freeLimit)
        #expect(quota.hasRemaining)
    }

    @Test func theFreeLimitIsOneHundredFifty() {
        #expect(DeletionQuota.freeLimit == 150)
    }

    @Test func theInitialCopyNamesTheWholeAllowance() {
        #expect(DeletionQuota(userDefaults: nil).statusText == "免费额度剩余 150 张")
    }

    // MARK: - Recording deletions

    @Test func recordingDeletionsSpendsTheAllowance() {
        let quota = DeletionQuota(userDefaults: nil)

        quota.record(deleted: 3)

        #expect(quota.usedCount == 3)
        #expect(quota.remaining == 147)
        #expect(quota.statusText == "免费额度剩余 147 张")
    }

    @Test func deletionsAccumulate() {
        let quota = DeletionQuota(userDefaults: nil)

        quota.record(deleted: 10)
        quota.record(deleted: 5)

        #expect(quota.usedCount == 15)
        #expect(quota.remaining == 135)
    }

    /// A cancelled or refused deletion reports nothing deleted, and must not cost the user anything.
    @Test func recordingZeroChangesNothing() {
        let quota = DeletionQuota(userDefaults: nil)
        quota.record(deleted: 7)

        quota.record(deleted: 0)

        #expect(quota.usedCount == 7)
    }

    @Test func aNegativeCountIsIgnored() {
        let quota = DeletionQuota(userDefaults: nil)
        quota.record(deleted: 7)

        quota.record(deleted: -3)

        #expect(quota.usedCount == 7)
    }

    // MARK: - Past the limit

    @Test func reachingTheLimitLeavesNothingRemaining() {
        let quota = DeletionQuota(userDefaults: nil)

        quota.record(deleted: DeletionQuota.freeLimit)

        #expect(quota.remaining == 0)
        #expect(quota.hasRemaining == false)
        #expect(quota.statusText == "免费额度已用完")
    }

    /// The first release gates nothing, so the count runs past the limit rather than stopping at it.
    @Test func deletingPastTheLimitKeepsCounting() {
        let quota = DeletionQuota(userDefaults: nil)

        quota.record(deleted: DeletionQuota.freeLimit + 20)

        #expect(quota.usedCount == DeletionQuota.freeLimit + 20)
        #expect(quota.remaining == 0, "Remaining went negative")
        #expect(quota.statusText == "免费额度已用完")
    }

    // MARK: - Persistence

    @Test func theCountSurvivesARelaunch() {
        let defaults = makeDefaults("relaunch")
        let key = "quota.deletedCount"

        let first = DeletionQuota(userDefaults: defaults, storageKey: key)
        first.record(deleted: 12)

        let second = DeletionQuota(userDefaults: defaults, storageKey: key)
        #expect(second.usedCount == 12)
        #expect(second.remaining == 138)
    }

    @Test func aMemoryOnlyQuotaWritesNothing() {
        let defaults = makeDefaults("memoryOnly")
        let key = "quota.deletedCount"

        DeletionQuota(userDefaults: nil, storageKey: key).record(deleted: 9)

        #expect(defaults.integer(forKey: key) == 0)
    }

    /// Each test builds its own quota, so none inherits another's spending.
    @Test func separateStoresDoNotShareACount() {
        let a = DeletionQuota(userDefaults: nil)
        let b = DeletionQuota(userDefaults: nil)

        a.record(deleted: 40)

        #expect(b.usedCount == 0)
        #expect(b.remaining == DeletionQuota.freeLimit)
    }
}
