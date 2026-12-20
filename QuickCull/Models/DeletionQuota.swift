import Foundation
import Observation

/// Tracks how much of the free deletion allowance the user has spent.
///
/// PRD section 16.8 settles the shape of this: a one-off purchase unlocks the app, the free tier
/// covers `freeLimit` deletions, and the remaining allowance is on screen the whole time the user
/// is reviewing — never sprung on them at the moment they confirm.
///
/// **The first release does not gate anything.** The count runs and is shown, but reaching the
/// limit blocks nothing: `remaining` hitting zero changes the wording and nothing else. There is no
/// StoreKit code here and no purchase to make, so copy that reads like a sales pitch would promise
/// a door that does not exist.
///
/// Stored in `UserDefaults` rather than in the progress file. The progress file is marked
/// `isExcludedFromBackup`, because the `localIdentifier`s it holds are reassigned when a user
/// restores onto a new phone. A lifetime deletion count has no such problem and *should* follow the
/// user to their next device, so it does not belong in that file.
@Observable
final class DeletionQuota {
    /// Deletions included before a purchase would be required (PRD section 16.8).
    static let freeLimit = 150

    private(set) var usedCount: Int

    private let userDefaults: UserDefaults?
    private let storageKey: String

    /// - Parameters:
    ///   - userDefaults: Where the count is persisted. Pass `nil` for a memory-only store, as tests do.
    ///   - storageKey: The `UserDefaults` key holding the lifetime deletion count.
    init(userDefaults: UserDefaults? = UserDefaults.standard, storageKey: String = "quota.deletedCount") {
        self.userDefaults = userDefaults
        self.storageKey = storageKey
        usedCount = userDefaults?.integer(forKey: storageKey) ?? 0
    }

    /// Deletions still covered by the free tier. Never negative, so the copy cannot read "剩余 -3 张".
    var remaining: Int {
        max(0, Self.freeLimit - usedCount)
    }

    var hasRemaining: Bool {
        remaining > 0
    }

    /// What the review sheet shows at the bottom, for the whole time the user is marking photos.
    ///
    /// Past the limit this states the fact and stops. It does not ask for a purchase: nothing is
    /// being withheld, and there is nothing to buy yet.
    var statusText: String {
        hasRemaining ? "免费额度剩余 \(remaining) 张" : "免费额度已用完"
    }

    /// Records deletions that actually went through.
    ///
    /// Called only on the success path. A deletion the user cancelled at the system prompt, or that
    /// the library refused, costs nothing — charging for photos that are still there would be a bug
    /// the user could see.
    func record(deleted count: Int) {
        guard count > 0 else { return }
        usedCount += count
        userDefaults?.set(usedCount, forKey: storageKey)
    }
}
