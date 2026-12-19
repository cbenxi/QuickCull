import Foundation
import Observation

/// What the last confirmed deletion did, so the view can tell the user about it.
///
/// A failure is not necessarily an error: the most common reason the photo library refuses to save
/// is that the user tapped "Cancel" in the system prompt, which is a normal way to back out.
enum DeleteOutcome: Equatable {
    case succeeded(count: Int)
    case failed
}

@Observable
final class DeleteReviewViewModel {
    let session: CullSession
    private let deleter: PhotoDeleting
    private(set) var isDeleting = false
    /// Set once a deletion finishes; the view shows it and then clears it.
    var outcome: DeleteOutcome?

    init(session: CullSession, deleter: PhotoDeleting) {
        self.session = session
        self.deleter = deleter
    }

    /// Clears a photo's delete mark. Clearing a delete mark is undoable, so undo can restore it.
    func unmark(_ identifier: String) {
        session.setDecision(.undecided, forIdentifier: identifier)
    }

    /// Sends every marked photo to the deleter. Marks are cleared only after the deleter saves the change.
    /// Records the result in `outcome` so the view can report it. Returns true when the photos were deleted.
    @discardableResult
    func confirmDeletion() async -> Bool {
        let identifiers = session.deletedIdentifiers
        guard !identifiers.isEmpty, !isDeleting else { return false }

        isDeleting = true
        defer { isDeleting = false }

        let saved = await deleter.delete(identifiers: identifiers)
        if saved {
            session.removeDeletedAssets(Set(identifiers))
            outcome = .succeeded(count: identifiers.count)
        } else {
            outcome = .failed
        }
        return saved
    }

    /// Drops the recorded result once the user has seen it.
    func clearOutcome() {
        outcome = nil
    }
}
