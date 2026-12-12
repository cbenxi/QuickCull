import Testing
@testable import QuickCull

@Suite("TagStore")
@MainActor
struct TagStoreTests {

    @Test func newIdentifierHasNoTags() {
        let store = TagStore()
        #expect(store.tags(for: "asset-0").isEmpty)
    }

    @Test func addStoresTagForIdentifier() {
        let store = TagStore()
        store.add("旅行", to: "asset-0")
        #expect(store.tags(for: "asset-0") == ["旅行"])
    }

    @Test func addTrimsWhitespace() {
        let store = TagStore()
        store.add("  家人  \n", to: "asset-0")
        #expect(store.tags(for: "asset-0") == ["家人"])
    }

    @Test func blankTagIsIgnored() {
        let store = TagStore()
        store.add("", to: "asset-0")
        store.add("   ", to: "asset-0")
        #expect(store.tags(for: "asset-0").isEmpty)
        #expect(store.tagsByIdentifier["asset-0"] == nil)
    }

    @Test func duplicateTagIsIgnored() {
        let store = TagStore()
        store.add("旅行", to: "asset-0")
        store.add(" 旅行 ", to: "asset-0")
        #expect(store.tags(for: "asset-0") == ["旅行"])
    }

    @Test func tagsKeepInsertionOrder() {
        let store = TagStore()
        store.add("旅行", to: "asset-0")
        store.add("家人", to: "asset-0")
        store.add("美食", to: "asset-0")
        #expect(store.tags(for: "asset-0") == ["旅行", "家人", "美食"])
    }

    @Test func tagsAreIsolatedPerIdentifier() {
        let store = TagStore()
        store.add("旅行", to: "asset-0")
        store.add("工作", to: "asset-1")
        #expect(store.tags(for: "asset-0") == ["旅行"])
        #expect(store.tags(for: "asset-1") == ["工作"])
    }

    @Test func removeDeletesOnlyThatTag() {
        let store = TagStore()
        store.add("旅行", to: "asset-0")
        store.add("家人", to: "asset-0")
        store.remove("旅行", from: "asset-0")
        #expect(store.tags(for: "asset-0") == ["家人"])
    }

    @Test func removingLastTagClearsTheIdentifier() {
        let store = TagStore()
        store.add("旅行", to: "asset-0")
        store.remove("旅行", from: "asset-0")
        #expect(store.tags(for: "asset-0").isEmpty)
        #expect(store.tagsByIdentifier["asset-0"] == nil)
    }

    @Test func removeOnUnknownIdentifierDoesNothing() {
        let store = TagStore()
        store.remove("旅行", from: "asset-0")
        #expect(store.tagsByIdentifier.isEmpty)
    }

    @Test func removeMissingTagLeavesOthersAlone() {
        let store = TagStore()
        store.add("旅行", to: "asset-0")
        store.remove("工作", from: "asset-0")
        #expect(store.tags(for: "asset-0") == ["旅行"])
    }
}
