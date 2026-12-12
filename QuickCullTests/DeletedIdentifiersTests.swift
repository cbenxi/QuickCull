import Testing
@testable import QuickCull

@Suite("CullSession deletedIdentifiers")
@MainActor
struct DeletedIdentifiersTests {

    private func makeSession(_ count: Int = 4) -> CullSession {
        CullSession(fixedIdentifiers: (0..<count).map { "asset-\($0)" })
    }

    @Test func emptyWhenNothingMarked() {
        let session = makeSession()
        session.setDecision(.keep, forIdentifier: "asset-0")
        #expect(session.deletedIdentifiers.isEmpty)
    }

    @Test func returnsMarkedIdentifiersInLibraryOrder() {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-3")
        session.setDecision(.delete, forIdentifier: "asset-1")
        #expect(session.deletedIdentifiers == ["asset-1", "asset-3"])
    }

    @Test func excludesFavoritedAndKeptPhotos() {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.favorited, forIdentifier: "asset-1")
        session.setDecision(.keep, forIdentifier: "asset-2")
        #expect(session.deletedIdentifiers == ["asset-0"])
    }

    @Test func unmarkedPhotoDropsOutOfList() {
        let session = makeSession()
        session.setDecision(.delete, forIdentifier: "asset-0")
        session.setDecision(.undecided, forIdentifier: "asset-0")
        #expect(session.deletedIdentifiers.isEmpty)
    }

    @Test func emptyWithoutAnySource() {
        let session = CullSession()
        #expect(session.deletedIdentifiers.isEmpty)
    }
}
