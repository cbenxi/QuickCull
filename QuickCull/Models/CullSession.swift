import Photos

@Observable
final class CullSession {
    private(set) var decisions: [String: CullDecision] = [:]
    private(set) var undoStack: [CullAction] = []
    private(set) var currentIndex: Int = 0
    var assets: PHFetchResult<PHAsset>?
    /// Name of the chosen clean-up scope. nil means the default scope for the page (all photos or all videos).
    var scopeTitle: String?

    /// Ordering used when the session runs without a fetch result, such as in tests and previews.
    private let fixedIdentifiers: [String]?

    init(fixedIdentifiers: [String]? = nil) {
        self.fixedIdentifiers = fixedIdentifiers
    }

    var totalCount: Int {
        assets?.count ?? fixedIdentifiers?.count ?? 0
    }

    var reviewedCount: Int {
        decisions.values.filter { $0 != .undecided }.count
    }

    var keepCount: Int {
        decisions.values.filter { $0 == .keep || $0 == .favorited }.count
    }

    var deleteCount: Int {
        decisions.values.filter { $0 == .delete }.count
    }

    /// Marks that a scope switch would clear: keeps, favorites, and deletes.
    var markCount: Int {
        keepCount + deleteCount
    }

    func identifier(at index: Int) -> String? {
        if let assets {
            guard index >= 0, index < assets.count else { return nil }
            return assets.object(at: index).localIdentifier
        }
        guard let fixedIdentifiers, index >= 0, index < fixedIdentifiers.count else { return nil }
        return fixedIdentifiers[index]
    }

    var currentIdentifier: String? {
        identifier(at: currentIndex)
    }

    var currentAsset: PHAsset? {
        guard let assets, currentIndex >= 0, currentIndex < assets.count else { return nil }
        return assets.object(at: currentIndex)
    }

    var canUndo: Bool {
        !undoStack.isEmpty
    }

    var deletedAssets: [PHAsset] {
        guard let assets else { return [] }
        var result: [PHAsset] = []
        for i in 0..<assets.count {
            let asset = assets.object(at: i)
            if decisions[asset.localIdentifier] == .delete {
                result.append(asset)
            }
        }
        return result
    }

    /// Identifiers marked for deletion, in library order. Works with or without a fetch result.
    var deletedIdentifiers: [String] {
        (0..<totalCount).compactMap { index in
            guard let identifier = identifier(at: index), decisions[identifier] == .delete else {
                return nil
            }
            return identifier
        }
    }

    func setDecision(_ decision: CullDecision, forIdentifier identifier: String) {
        let previous = decisions[identifier] ?? .undecided
        decisions[identifier] = decision

        // Only setting and clearing a delete mark are undoable (PRD 5.4).
        guard decision == .delete || (previous == .delete && decision == .undecided) else {
            // Keep and favorite changes are permanent. Drop this photo's pending undo entries so
            // undo never restores a delete mark that this change replaced.
            if previous != decision {
                undoStack.removeAll { $0.assetIdentifier == identifier }
            }
            return
        }

        undoStack.append(CullAction(
            assetIdentifier: identifier,
            previousDecision: previous,
            newDecision: decision,
            index: currentIndex
        ))
    }

    func setDecision(_ decision: CullDecision, for asset: PHAsset) {
        setDecision(decision, forIdentifier: asset.localIdentifier)
    }

    func undo() -> CullAction? {
        guard let action = undoStack.popLast() else { return nil }
        decisions[action.assetIdentifier] = action.previousDecision
        currentIndex = action.index
        return action
    }

    func moveToIndex(_ index: Int) {
        guard index >= 0, index < totalCount else { return }
        currentIndex = index
    }

    func advanceToNextUndecided() {
        let count = totalCount
        guard count > 1 else { return }
        // Search forward from current position
        for offset in 1..<count {
            let idx = (currentIndex + offset) % count
            guard let id = identifier(at: idx) else { continue }
            if (decisions[id] ?? .undecided) == .undecided {
                currentIndex = idx
                return
            }
        }
        // All reviewed — stay at current
    }

    func decision(forIdentifier identifier: String) -> CullDecision {
        decisions[identifier] ?? .undecided
    }

    func decisionFor(_ asset: PHAsset) -> CullDecision {
        decision(forIdentifier: asset.localIdentifier)
    }

    func removeDeletedAssets(_ identifiers: Set<String>) {
        for id in identifiers {
            decisions.removeValue(forKey: id)
        }
        undoStack.removeAll { identifiers.contains($0.assetIdentifier) }
    }

    func reset() {
        decisions.removeAll()
        undoStack.removeAll()
        currentIndex = 0
    }

    /// Switches to a new clean-up scope. This clears every mark and the undo history,
    /// so the UI must confirm with the user first whenever marks exist.
    func applyScope(_ assets: PHFetchResult<PHAsset>, title: String) {
        reset()
        self.assets = assets
        scopeTitle = title
    }
}
