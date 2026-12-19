import Photos
import Testing
@testable import QuickCull

@Suite("Scope switch")
@MainActor
struct ScopeSwitchTests {

    private func makeSession(_ count: Int = 4) -> CullSession {
        CullSession(fixedIdentifiers: (0..<count).map { "asset-\($0)" })
    }

    // MARK: - Confirmation rule

    @Test func noMarksNeedNoConfirmation() {
        let session = makeSession()
        #expect(ScopeSwitchPolicy.needsConfirmation(session) == false)
    }

    @Test func deleteMarkNeedsConfirmation() {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        #expect(ScopeSwitchPolicy.needsConfirmation(session))
    }

    @Test func keepMarkNeedsConfirmation() {
        let session = makeSession()
        session.setDecision(.keep, forIdentifier: "asset-0")
        #expect(ScopeSwitchPolicy.needsConfirmation(session))
    }

    @Test func favoriteNeedsConfirmation() {
        let session = makeSession()
        session.setDecision(.favorited, forIdentifier: "asset-0")
        #expect(ScopeSwitchPolicy.needsConfirmation(session))
    }

    @Test func undoneMarkNoLongerNeedsConfirmation() {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        _ = session.undo()
        #expect(ScopeSwitchPolicy.needsConfirmation(session) == false)
    }

    // MARK: - Confirmation text

    @Test func messageCountsKeepsFavoritesAndDeletes() {
        let session = makeSession()
        session.setDecision(.keep, forIdentifier: "asset-0")
        session.setDecision(.favorited, forIdentifier: "asset-1")
        session.setDecision(.delete, forIdentifier: "asset-2")

        #expect(ScopeSwitchPolicy.confirmationMessage(session) == "切换范围会清空当前 3 项标记，是否继续？")
    }

    // MARK: - Applying a scope

    @Test func applyScopeClearsMarksAndUndoHistory() {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.keep, forIdentifier: "asset-1")

        session.applyScope(
            PHAsset.fetchAssets(with: .image, options: nil),
            scope: .album(identifier: "album-1", title: "测试相册")
        )

        #expect(session.decisions.isEmpty)
        #expect(session.canUndo == false)
        #expect(session.currentIndex == 0)
        #expect(session.scopeTitle == "测试相册")
        #expect(session.scope?.kind == .album)
        #expect(session.scope?.albumIdentifier == "album-1")
    }

    @Test func scopeTitleIsNilUntilAScopeIsApplied() {
        let session = makeSession()
        #expect(session.scopeTitle == nil)
        #expect(session.scope == nil)
    }
}
