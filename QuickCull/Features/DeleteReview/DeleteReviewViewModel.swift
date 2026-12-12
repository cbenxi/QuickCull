import Foundation
import Observation

@Observable
final class DeleteReviewViewModel {
    let session: CullSession
    private let deleter: PhotoDeleting
    private(set) var isDeleting = false

    init(session: CullSession, deleter: PhotoDeleting) {
        self.session = session
        self.deleter = deleter
    }

    /// Clears a photo's delete mark. The change goes into the undo history like any other decision.
    func unmark(_ identifier: String) {
        session.setDecision(.undecided, forIdentifier: identifier)
    }

    /// Sends every marked photo to the deleter. Marks are cleared only after the deleter saves the change.
    /// Returns true when the photos were deleted.
    func confirmDeletion() async -> Bool {
        let identifiers = session.deletedIdentifiers
        guard !identifiers.isEmpty, !isDeleting else { return false }

        isDeleting = true
        defer { isDeleting = false }

        let saved = await deleter.delete(identifiers: identifiers)
        if saved {
            session.removeDeletedAssets(Set(identifiers))
        }
        return saved
    }
}
