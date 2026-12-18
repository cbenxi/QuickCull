import Foundation
import Observation

/// Tags attached to individual photos or videos, keyed by PhotoKit local identifier.
///
/// Tags are persisted to the app's own local storage and restored on launch. Tag edits are not part
/// of the undo history, because undo only reverts delete marks (PRD section 5.4).
@Observable
final class TagStore {
    private(set) var tagsByIdentifier: [String: [String]] = [:]

    private let userDefaults: UserDefaults?
    private let storageKey: String

    /// - Parameters:
    ///   - userDefaults: Where tags are persisted. Pass `nil` for a memory-only store, such as in tests.
    ///   - storageKey: The `UserDefaults` key holding the JSON-encoded tags.
    init(userDefaults: UserDefaults? = UserDefaults.standard, storageKey: String = "tags.byIdentifier") {
        self.userDefaults = userDefaults
        self.storageKey = storageKey

        if let data = userDefaults?.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode([String: [String]].self, from: data) {
            tagsByIdentifier = decoded
        }
    }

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
        persist()
    }

    func remove(_ name: String, from identifier: String) {
        guard var tags = tagsByIdentifier[identifier] else { return }
        tags.removeAll { $0 == name }
        tagsByIdentifier[identifier] = tags.isEmpty ? nil : tags
        persist()
    }

    /// Removes every tag attached to the given identifiers, for photos deleted from the system library.
    func removeTags(forIdentifiers identifiers: [String]) {
        var changed = false
        for identifier in identifiers {
            if tagsByIdentifier.removeValue(forKey: identifier) != nil {
                changed = true
            }
        }
        guard changed else { return }
        persist()
    }

    private func persist() {
        guard let userDefaults else { return }
        guard !tagsByIdentifier.isEmpty else {
            userDefaults.removeObject(forKey: storageKey)
            return
        }
        guard let data = try? JSONEncoder().encode(tagsByIdentifier) else { return }
        userDefaults.set(data, forKey: storageKey)
    }
}
