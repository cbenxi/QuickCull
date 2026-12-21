import Photos

@Observable
final class CullSession {
    private(set) var decisions: [String: CullDecision] = [:]
    private(set) var undoStack: [CullAction] = []
    private(set) var currentIndex: Int = 0
    /// The photos this session shows. Assigned only through `applyScope`, `adoptRestored` and
    /// `replaceAssets`, each of which keeps the marks, the position and the saved record in step.
    private(set) var assets: PHFetchResult<PHAsset>?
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
    /// Saved marks that this run pruned from `decisions` without being able to trust the pruning,
    /// under limited photo access. They are written back out unchanged so narrowing the selection
    /// never destroys them. Empty whenever the list is complete.
    @ObservationIgnored private var withheldMarks: [String: String] = [:]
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
        decisions.values.filter { $0 == .keep }.count
    }

    var deleteCount: Int {
        decisions.values.filter { $0 == .delete }.count
    }

    /// Marks that a scope switch would clear: keeps and deletes. Favorites are not clean-up marks —
    /// they live in the system photo library (PRD 5.5) — so they are never counted here.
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
            // Keep changes are permanent. Drop this photo's pending undo entries so undo never
            // restores a delete mark that this change replaced.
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
            // These are confirmed gone from the library, not merely out of view, so a withheld
            // mark for one has nothing left to come back to. Dropping it here keeps the file from
            // carrying the entry until some later full-access launch prunes it.
            withheldMarks.removeValue(forKey: id)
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
    ///
    /// - Parameter prunesMissingMarks: Whether a photo leaving the list can be trusted to mean it
    ///   was deleted. False under limited access, where the user can narrow their selection mid-run
    ///   (`SettingsView` offers the system picker), and a deselected photo leaves the fetch result
    ///   without being deleted. Its mark is withheld instead of dropped, so widening the selection
    ///   again brings it back (PRD section 16.4 exception, R12a).
    func reconcile(
        previous: [String],
        current: [String],
        prunesMissingMarks: Bool = CullSession.libraryListingIsComplete()
    ) {
        var newIndexByIdentifier: [String: Int] = [:]
        for (index, identifier) in current.enumerated() {
            newIndexByIdentifier[identifier] = index
        }

        if !prunesMissingMarks {
            // Hold on to the marks of photos that merely went out of view, so the write below
            // carries them back out instead of erasing them.
            for (identifier, decision) in decisions where newIndexByIdentifier[identifier] == nil {
                withheldMarks[identifier] = decision.storageValue
            }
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
        // Withheld marks go too. They survive a reconcile because a photo leaving the list under
        // limited access says nothing about the user's intent, but a scope switch is the opposite:
        // the user was asked and confirmed that every mark goes (R19). Keeping them would both
        // defy that confirmation and re-parent album-scoped marks onto whatever scope comes next,
        // since `writeProgress` always files them under the current scope.
        withheldMarks.removeAll()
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

    /// Re-orders the current scope, keeping every mark and the undo history (PRD section 16.2).
    ///
    /// Deliberately not routed through `applyScope`, whose first act is `reset()`. Changing the
    /// order changes nothing about which photos are in the list or what the user decided about
    /// them: the same identifiers come back in a different sequence. Clearing marks here would
    /// punish the user for looking at their photos from the other end.
    ///
    /// `replaceAssets(with:)` does the rest, and each part of it matters here:
    ///
    /// - Marks are keyed by identifier, and every identifier survives a re-order, so `reconcile`
    ///   drops none of them.
    /// - `CullAction.index` is a position, so the undo entries must be remapped — otherwise undo
    ///   would jump to whatever photo now sits at the old index.
    /// - The position is recovered by identifier, so the user stays on the photo they were looking
    ///   at rather than at the same offset into a now-different list.
    ///
    /// - Parameter assets: The same scope fetched again under `order`. nil keeps the current list,
    ///   which is what a session backed by `fixedIdentifiers` does, and what happens when the scope
    ///   can no longer be fetched — better to leave the order visually stale than to empty the page.
    func applySortOrder(_ order: CullSortOrder, assets newAssets: PHFetchResult<PHAsset>?) {
        sortOrder = order
        guard let newAssets else {
            saveProgress()
            return
        }
        replaceAssets(with: newAssets)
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
        // `limit > 0` is required, not cosmetic: the neighbour loops below use `1...limit`, which
        // traps at runtime on an empty range.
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
        currentIndex = Self.firstSurvivor(in: anchors, lookup: indexByIdentifier) ?? 0
    }

    // MARK: - Persistence

    /// Whether a fetch currently lists the whole photo library.
    ///
    /// Under `.limited` authorization every fetch returns only the photos the user picked, so a
    /// mark whose photo is outside that selection must not be read as "this photo was deleted".
    static func libraryListingIsComplete() -> Bool {
        PHPhotoLibrary.authorizationStatus(for: .readWrite) != .limited
    }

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

    /// Takes on a rebuilt scope and its saved progress.
    ///
    /// The reconciled result is normally written straight back, so marks for photos that are gone
    /// do not linger in the file (PRD R16). That write is skipped when the current list cannot be
    /// trusted to represent the whole library, because pruning against an incomplete list would
    /// discard marks for photos that still exist — and the write-back would make that permanent:
    ///
    /// - `prunesSavedMarks` is false under limited photo access, where a fetch only ever returns
    ///   the photos the user has selected. Narrowing that selection must not destroy the marks
    ///   outside it; widening it again brings them back.
    /// - An empty list with marks to restore means the fetch returned nothing — no photo access
    ///   yet, or a library still loading — rather than a library whose every photo was deleted.
    ///
    /// In both cases the marks stay in the file, and the next launch with a complete list restores
    /// and reconciles them properly.
    ///
    /// - Parameters:
    ///   - assets: The rebuilt fetch result. nil leaves the current list in place, which is how a
    ///     session backed by `fixedIdentifiers` adopts a scope in tests and previews.
    ///   - prunesSavedMarks: Whether the current list is complete enough to prune the saved marks
    ///     against. Defaults to false under limited photo access.
    func adoptRestored(
        assets: PHFetchResult<PHAsset>?,
        scope: CullScope,
        sortOrder: CullSortOrder,
        marks: [String: String],
        positionAnchors anchors: [String],
        prunesSavedMarks: Bool = CullSession.libraryListingIsComplete()
    ) {
        if let assets { self.assets = assets }
        self.scope = scope
        self.sortOrder = sortOrder
        restore(marks: marks, positionAnchors: anchors)

        let listIsEmptyButMarksExist = totalCount == 0 && !marks.isEmpty
        guard prunesSavedMarks, !listIsEmptyButMarksExist else {
            // Hold on to everything that was pruned, so later writes in this run carry it back out
            // instead of silently dropping it.
            withheldMarks = marks.filter { decisions[$0.key] == nil }
            return
        }
        withheldMarks = [:]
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

    /// Writes any queued progress immediately.
    ///
    /// `saveProgress()` merges a burst of swipes into one write at the end of the run loop turn.
    /// That leaves a short window where the newest mark is not on disk yet, so the app also flushes
    /// when it leaves the foreground. This is a second line of defence, not the main one: iOS can
    /// kill the process without running any lifecycle callback, which is why writes are not
    /// deferred to backgrounding in the first place.
    func flushPendingProgress() {
        guard isSavePending else { return }
        isSavePending = false
        writeProgress()
    }

    private func writeProgress() {
        // No scope yet means the page has not finished loading. Writing now would replace a usable
        // record with an empty one.
        guard let progressStore, let scope else { return }

        // Marks withheld under limited access ride along unchanged, so this run never erases a
        // mark for a photo it was simply not allowed to see.
        var marks = withheldMarks
        for (identifier, decision) in decisions {
            marks[identifier] = decision.storageValue
        }

        var file = progressStore.load() ?? CullProgressFile()
        file[sessionKind] = CullProgressRecord(
            scope: scope,
            sortOrder: sortOrder,
            positionAnchors: positionAnchors(),
            marks: marks
        )
        progressStore.save(file)
    }
}
