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

    /// Applies a PhotoKit change to the fetch result this session shows. Does nothing when the change
    /// does not affect that fetch result.
    /// - Returns: Identifiers that left the fetch result and no longer exist anywhere in the photo
    ///   library, in library order. A photo that only left an album or smart album scope is not
    ///   included. Empty when the change does not affect this session's fetch result.
    @discardableResult
    func applyLibraryChange(_ change: PHChange) -> [String] {
        guard let assets, let details = change.changeDetails(for: assets) else { return [] }
        let previous = allIdentifiers
        replaceAssets(with: details.fetchResultAfterChanges)
        let current = Set(allIdentifiers)
        let gone = previous.filter { !current.contains($0) }
        guard !gone.isEmpty else { return [] }

        let options = PHFetchOptions()
        options.includeHiddenAssets = true
        options.includeAllBurstAssets = true
        let stillInLibrary = PHAsset.fetchAssets(withLocalIdentifiers: gone, options: options)
        var surviving = Set<String>()
        for index in 0..<stillInLibrary.count {
            surviving.insert(stillInLibrary.object(at: index).localIdentifier)
        }
        return gone.filter { !surviving.contains($0) }
    }

    /// Updates marks, undo history and the current position after the photo library changed.
    /// `previous` and `current` are the identifier order before and after the change.
    /// Photos that no longer exist lose their marks and undo entries. Each undo entry and the current
    /// position follow the photo they point to. If the current photo is gone, the session moves to the
    /// next surviving photo, or to the previous one when none follows.
    func reconcile(previous: [String], current: [String]) {
        var newIndexByIdentifier: [String: Int] = [:]
        for (index, identifier) in current.enumerated() {
            newIndexByIdentifier[identifier] = index
        }

        decisions = decisions.filter { newIndexByIdentifier[$0.key] != nil }
        undoStack = undoStack.compactMap { action in
            guard let newIndex = newIndexByIdentifier[action.assetIdentifier] else { return nil }
            return CullAction(
                assetIdentifier: action.assetIdentifier,
                previousDecision: action.previousDecision,
                newDecision: action.newDecision,
                index: newIndex
            )
        }

        let start = min(currentIndex, previous.count)
        if let newIndex = Self.firstSurvivor(in: previous[start...], lookup: newIndexByIdentifier) {
            currentIndex = newIndex
        } else if let newIndex = Self.firstSurvivor(in: previous[..<start].reversed(), lookup: newIndexByIdentifier) {
            currentIndex = newIndex
        } else {
            currentIndex = 0
        }
    }

    /// Swaps in the fetch result after a library change, then reconciles the session with it.
    func replaceAssets(with newAssets: PHFetchResult<PHAsset>) {
        let previous = allIdentifiers
        assets = newAssets
        reconcile(previous: previous, current: allIdentifiers)
    }

    private var allIdentifiers: [String] {
        (0..<totalCount).compactMap { identifier(at: $0) }
    }

    private static func firstSurvivor<S: Sequence>(
        in identifiers: S,
        lookup: [String: Int]
    ) -> Int? where S.Element == String {
        for identifier in identifiers {
            if let index = lookup[identifier] { return index }
        }
        return nil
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
