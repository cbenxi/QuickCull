import Foundation
import Observation

/// Tags attached to individual photos or videos, keyed by PhotoKit local identifier.
///
/// Tags live in memory for the current app run only.
///
/// Tag edits do not enter the undo history. `CullSession.undoStack` records only cleanup decisions,
/// and `TagStore` has no reference to it, so adding or removing a tag never changes `canUndo`.
/// Reason: PRD section 16, item 10 asks whether undo covers tag edits. The PRD has no recorded
/// answer yet, so this is the current behavior. Covered by `UndoTagUITests`.
@Observable
final class TagStore {
    private(set) var tagsByIdentifier: [String: [String]] = [:]

    func tags(for identifier: String) -> [String] {
        tagsByIdentifier[identifier] ?? []
    }

    /// Adds a tag after trimming whitespace. Blank and duplicate names are ignored.
    func add(_ name: String, to identifier: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        var tags = tagsByIdentifier[identifier] ?? []
        guard !tags.contains(trimmed) else { return }
        tags.append(trimmed)
        tagsByIdentifier[identifier] = tags
    }

    func remove(_ name: String, from identifier: String) {
        guard var tags = tagsByIdentifier[identifier] else { return }
        tags.removeAll { $0 == name }
        tagsByIdentifier[identifier] = tags.isEmpty ? nil : tags
    }
}
