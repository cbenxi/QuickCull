import Photos

@Observable
final class CullSession {
    private(set) var decisions: [String: CullDecision] = [:]
    private(set) var undoStack: [CullAction] = []
    private(set) var currentIndex: Int = 0
    var assets: PHFetchResult<PHAsset>?
    /// The chosen clean-up scope. nil until the page has loaded.
    private(set) var scope: CullScope?
    private(set) var sortOrder: CullSortOrder = .default

    /// Name of the chosen clean-up scope. nil means the default scope for the page (all photos or all videos).
    var scopeTitle: String? { scope?.title }

    /// Ordering used when the session runs without a fetch result, such as in tests and previews.
    private let fixedIdentifiers: [String]?

    /// Which page this session belongs to. Decides which record in the progress file it owns.
    @ObservationIgnored private let sessionKind: CullSessionKind
    /// Where progress is saved. nil means this session does not persist, as in tests and previews.
    @ObservationIgnored private let progressStore: CullProgressStoring?
    /// True while a save is already queued for the end of this run loop turn.
    @ObservationIgnored private var isSavePending = false

    init(
        fixedIdentifiers: [String]? = nil,
        kind: CullSessionKind = .photos,
        progressStore: CullProgressStoring? = nil
    ) {
        self.fixedIdentifiers = fixedIdentifiers
        self.sessionKind = kind
        self.progressStore = progressStore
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
            saveProgress()
            return
        }

        undoStack.append(CullAction(
            assetIdentifier: identifier,
            previousDecision: previous,
            newDecision: decision,
            index: currentIndex
        ))
        saveProgress()
    }

    func setDecision(_ decision: CullDecision, for asset: PHAsset) {
        setDecision(decision, forIdentifier: asset.localIdentifier)
    }

    func undo() -> CullAction? {
        guard let action = undoStack.popLast() else { return nil }
        decisions[action.assetIdentifier] = action.previousDecision
        currentIndex = action.index
        saveProgress()
        return action
    }

    func moveToIndex(_ index: Int) {
        guard index >= 0, index < totalCount else { return }
        currentIndex = index
        saveProgress()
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
                saveProgress()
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
        saveProgress()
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
        saveProgress()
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
        saveProgress()
    }

    /// Switches to a new clean-up scope. This clears every mark and the undo history,
    /// so the UI must confirm with the user first whenever marks exist.
    ///
    /// - Parameter assets: The new fetch result. nil leaves the current list in place, which is how
    ///   a session backed by `fixedIdentifiers` adopts a scope in tests and previews.
    func applyScope(
        _ assets: PHFetchResult<PHAsset>?,
        scope: CullScope,
        sortOrder: CullSortOrder = .default
    ) {
        reset()
        if let assets { self.assets = assets }
        self.scope = scope
        self.sortOrder = sortOrder
        saveProgress()
    }

    // MARK: - Position anchors

    /// Identifiers that pin the current position, in the order a restore should try them: the
    /// current photo, then the photos just after it, then the ones just before it, and finally a
    /// few progressively more distant ones from earlier in the list.
    ///
    /// A position is stored as identifiers rather than as an index because the list order can
    /// change while nothing is watching — a cold start, or a sort-order switch — and an index would
    /// then point at a different photo. The distant anchors matter when the user deletes a whole
    /// stretch of photos in the system Photos app: without them, losing every nearby photo would
    /// send someone who had reached photo 800 back to the beginning.
    ///
    /// - Parameters:
    ///   - limit: How many immediate neighbours to record on each side.
    ///   - distantLimit: How many progressively more distant anchors to record, at doubling
    ///     distances before the current position.
    func positionAnchors(limit: Int = 10, distantLimit: Int = 6) -> [String] {
        guard totalCount > 0, limit > 0 else { return [] }

        var anchors: [String] = []
        var seen = Set<String>()

        func append(_ index: Int) {
            guard let identifier = identifier(at: index), seen.insert(identifier).inserted else { return }
            anchors.append(identifier)
        }

        append(currentIndex)
        for offset in 1...limit { append(currentIndex + offset) }
        for offset in 1...limit { append(currentIndex - offset) }

        // Doubling distances backwards: 2x, 4x, 8x... the neighbour window. Each one is a coarser
        // fallback, so the position lands as close to where the user left off as still exists.
        var distance = limit * 2
        for _ in 0..<max(0, distantLimit) {
            guard currentIndex - distance >= 0 else { break }
            append(currentIndex - distance)
            distance *= 2
        }
        // The very first photo is the last resort before giving up and starting over.
        append(0)

        return anchors
    }

    /// Moves to the first identifier that is still in the list, falling back to the first photo.
    ///
    /// Shared by the cold-start restore and, later, by the sort-order switch: both replace the
    /// fetch result and then need the position to follow the photo it pointed at.
    func moveToFirstSurviving(of anchors: [String]) {
        var indexByIdentifier: [String: Int] = [:]
        for (index, identifier) in allIdentifiers.enumerated() {
            indexByIdentifier[identifier] = index
        }
        currentIndex = anchors.lazy.compactMap { indexByIdentifier[$0] }.first ?? 0
    }

    // MARK: - Persistence

    /// Restores saved marks and position, keeping only photos that are still in the current scope.
    ///
    /// This is the cold-start counterpart to `reconcile(previous:current:)`. That one handles a
    /// library change while the app runs, where the order before and after the change are both
    /// known and undo entries have to follow their photos. Here there is no "order before": the
    /// saved identifiers are checked against the list as it is now, and the undo history stays
    /// empty — undoing an action from a previous launch is confusing, and a saved `CullAction`
    /// holds an index the library order may no longer match (PRD R3).
    ///
    /// - Returns: true when at least one mark survived.
    @discardableResult
    func restore(marks: [String: String], positionAnchors anchors: [String]) -> Bool {
        let present = Set(allIdentifiers)
        var restored: [String: CullDecision] = [:]

        for (identifier, raw) in marks {
            // Reconcile against the library. This also drops a photo that still exists but has
            // left the current scope, whose mark belongs to a list this session no longer shows.
            guard present.contains(identifier) else { continue }
            // Skip a value this build does not know rather than failing the whole restore.
            guard let decision = CullDecision(storageValue: raw) else { continue }
            restored[identifier] = decision
        }

        decisions = restored
        undoStack.removeAll()
        moveToFirstSurviving(of: anchors)
        return !restored.isEmpty
    }

    /// Takes on a rebuilt scope and its saved progress, then writes the reconciled result back so
    /// marks for photos that are gone do not linger in the file (PRD R16).
    ///
    /// - Parameter assets: The rebuilt fetch result. nil leaves the current list in place, which is
    ///   how a session backed by `fixedIdentifiers` adopts a scope in tests and previews.
    func adoptRestored(
        assets: PHFetchResult<PHAsset>?,
        scope: CullScope,
        sortOrder: CullSortOrder,
        marks: [String: String],
        positionAnchors anchors: [String]
    ) {
        if let assets { self.assets = assets }
        self.scope = scope
        self.sortOrder = sortOrder
        restore(marks: marks, positionAnchors: anchors)
        // Written directly rather than queued: the reconciled result should not depend on the
        // next run loop turn arriving.
        writeProgress()
    }

    /// Queues a write for the end of this run loop turn, so a burst of swipes writes once.
    ///
    /// The write is not deferred any further than that: iOS can kill the process without running
    /// a background callback, so progress must not wait for the app to enter the background.
    private func saveProgress() {
        guard progressStore != nil, !isSavePending else { return }
        isSavePending = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isSavePending = false
            self.writeProgress()
        }
    }

    private func writeProgress() {
        // No scope yet means the page has not finished loading. Writing now would replace a usable
        // record with an empty one.
        guard let progressStore, let scope else { return }

        var file = progressStore.load() ?? CullProgressFile()
        file[sessionKind] = CullProgressRecord(
            scope: scope,
            sortOrder: sortOrder,
            positionAnchors: positionAnchors(),
            marks: decisions.compactMapValues { $0.storageValue }
        )
        progressStore.save(file)
    }
}
