import Foundation
import Testing
@testable import QuickCull

@Suite("TagStore")
@MainActor
struct TagStoreTests {

    private let defaultStorageKey = "tags.byIdentifier"

    private func makeMemoryStore() -> TagStore {
        TagStore(userDefaults: nil)
    }

    /// Creates an isolated UserDefaults suite for persistence tests. Callers remove the suite when done.
    private func makeSuite() -> (defaults: UserDefaults, suiteName: String) {
        let suiteName = "TagStoreTests-\(UUID().uuidString)"
        return (UserDefaults(suiteName: suiteName)!, suiteName)
    }

    @Test func newIdentifierHasNoTags() {
        let store = makeMemoryStore()
        #expect(store.tags(for: "asset-0").isEmpty)
    }

    @Test func addStoresTagForIdentifier() {
        let store = makeMemoryStore()
        store.add("旅行", to: "asset-0")
        #expect(store.tags(for: "asset-0") == ["旅行"])
    }

    @Test func addTrimsWhitespace() {
        let store = makeMemoryStore()
        store.add("  家人  \n", to: "asset-0")
        #expect(store.tags(for: "asset-0") == ["家人"])
    }

    @Test func blankTagIsIgnored() {
        let store = makeMemoryStore()
        store.add("", to: "asset-0")
        store.add("   ", to: "asset-0")
        #expect(store.tags(for: "asset-0").isEmpty)
        #expect(store.tagsByIdentifier["asset-0"] == nil)
    }

    @Test func duplicateTagIsIgnored() {
        let store = makeMemoryStore()
        store.add("旅行", to: "asset-0")
        store.add(" 旅行 ", to: "asset-0")
        #expect(store.tags(for: "asset-0") == ["旅行"])
    }

    @Test func tagsKeepInsertionOrder() {
        let store = makeMemoryStore()
        store.add("旅行", to: "asset-0")
        store.add("家人", to: "asset-0")
        store.add("美食", to: "asset-0")
        #expect(store.tags(for: "asset-0") == ["旅行", "家人", "美食"])
    }

    @Test func tagsAreIsolatedPerIdentifier() {
        let store = makeMemoryStore()
        store.add("旅行", to: "asset-0")
        store.add("工作", to: "asset-1")
        #expect(store.tags(for: "asset-0") == ["旅行"])
        #expect(store.tags(for: "asset-1") == ["工作"])
    }

    @Test func removeDeletesOnlyThatTag() {
        let store = makeMemoryStore()
        store.add("旅行", to: "asset-0")
        store.add("家人", to: "asset-0")
        store.remove("旅行", from: "asset-0")
        #expect(store.tags(for: "asset-0") == ["家人"])
    }

    @Test func removingLastTagClearsTheIdentifier() {
        let store = makeMemoryStore()
        store.add("旅行", to: "asset-0")
        store.remove("旅行", from: "asset-0")
        #expect(store.tags(for: "asset-0").isEmpty)
        #expect(store.tagsByIdentifier["asset-0"] == nil)
    }

    @Test func removeOnUnknownIdentifierDoesNothing() {
        let store = makeMemoryStore()
        store.remove("旅行", from: "asset-0")
        #expect(store.tagsByIdentifier.isEmpty)
    }

    @Test func removeMissingTagLeavesOthersAlone() {
        let store = makeMemoryStore()
        store.add("旅行", to: "asset-0")
        store.remove("工作", from: "asset-0")
        #expect(store.tags(for: "asset-0") == ["旅行"])
    }

    // MARK: - Persistence

    @Test func tagsPersistAcrossRestart() {
        let (defaults, suiteName) = makeSuite()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = TagStore(userDefaults: defaults)
        store.add("旅行", to: "asset-0")
        store.add("家人", to: "asset-0")
        store.add("工作", to: "asset-1")

        let reloaded = TagStore(userDefaults: defaults)
        #expect(reloaded.tags(for: "asset-0") == ["旅行", "家人"])
        #expect(reloaded.tags(for: "asset-1") == ["工作"])
    }

    @Test func insertionOrderPersistsAcrossRestart() {
        let (defaults, suiteName) = makeSuite()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = TagStore(userDefaults: defaults)
        store.add("旅行", to: "asset-0")
        store.add("家人", to: "asset-0")
        store.add("美食", to: "asset-0")

        let reloaded = TagStore(userDefaults: defaults)
        #expect(reloaded.tags(for: "asset-0") == ["旅行", "家人", "美食"])
    }

    @Test func removalPersistsAcrossRestart() {
        let (defaults, suiteName) = makeSuite()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = TagStore(userDefaults: defaults)
        store.add("旅行", to: "asset-0")
        store.add("家人", to: "asset-0")
        store.remove("旅行", from: "asset-0")

        let reloaded = TagStore(userDefaults: defaults)
        #expect(reloaded.tags(for: "asset-0") == ["家人"])
    }

    @Test func removingLastTagLeavesNoEntryAfterRestart() {
        let (defaults, suiteName) = makeSuite()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = TagStore(userDefaults: defaults)
        store.add("旅行", to: "asset-0")
        store.remove("旅行", from: "asset-0")

        #expect(defaults.data(forKey: defaultStorageKey) == nil)

        let reloaded = TagStore(userDefaults: defaults)
        #expect(reloaded.tags(for: "asset-0").isEmpty)
        #expect(reloaded.tagsByIdentifier["asset-0"] == nil)
        #expect(reloaded.tagsByIdentifier.isEmpty)
    }

    @Test func missingPersistedDataStartsEmpty() {
        let (defaults, suiteName) = makeSuite()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = TagStore(userDefaults: defaults)
        #expect(store.tagsByIdentifier.isEmpty)
    }

    @Test func corruptedPersistedDataStartsEmptyWithoutCrashing() {
        let (defaults, suiteName) = makeSuite()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(Data("not json".utf8), forKey: defaultStorageKey)
        let storeFromInvalidJSON = TagStore(userDefaults: defaults)
        #expect(storeFromInvalidJSON.tagsByIdentifier.isEmpty)

        defaults.set(Data("{\"asset-0\": \"旅行\"}".utf8), forKey: defaultStorageKey)
        let storeFromUnexpectedShape = TagStore(userDefaults: defaults)
        #expect(storeFromUnexpectedShape.tagsByIdentifier.isEmpty)

        // The store stays usable and overwrites the unreadable data once tags are added.
        storeFromUnexpectedShape.add("旅行", to: "asset-0")
        let reloaded = TagStore(userDefaults: defaults)
        #expect(reloaded.tags(for: "asset-0") == ["旅行"])
    }

    @Test func customStorageKeyIsUsed() {
        let (defaults, suiteName) = makeSuite()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = TagStore(userDefaults: defaults, storageKey: "tags.custom")
        store.add("旅行", to: "asset-0")

        #expect(defaults.data(forKey: defaultStorageKey) == nil)
        let reloaded = TagStore(userDefaults: defaults, storageKey: "tags.custom")
        #expect(reloaded.tags(for: "asset-0") == ["旅行"])
    }

    // MARK: - Library cleanup

    @Test func removeTagsForIdentifiersRemovesOnlyGivenIdentifiersAndPersists() {
        let (defaults, suiteName) = makeSuite()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = TagStore(userDefaults: defaults)
        store.add("旅行", to: "asset-0")
        store.add("工作", to: "asset-1")
        store.add("家人", to: "asset-2")

        store.removeTags(forIdentifiers: ["asset-0", "asset-2"])

        #expect(store.tagsByIdentifier["asset-0"] == nil)
        #expect(store.tags(for: "asset-1") == ["工作"])
        #expect(store.tagsByIdentifier["asset-2"] == nil)

        let reloaded = TagStore(userDefaults: defaults)
        #expect(reloaded.tagsByIdentifier == ["asset-1": ["工作"]])
    }

    @Test func removeTagsForUnknownIdentifiersLeavesTagsAlone() {
        let store = makeMemoryStore()
        store.add("旅行", to: "asset-0")
        store.removeTags(forIdentifiers: ["asset-1", "asset-2"])
        #expect(store.tagsByIdentifier == ["asset-0": ["旅行"]])
    }

    @Test func removeTagsClearingLastEntryRemovesStoredData() {
        let (defaults, suiteName) = makeSuite()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = TagStore(userDefaults: defaults)
        store.add("旅行", to: "asset-0")
        store.removeTags(forIdentifiers: ["asset-0"])

        #expect(defaults.data(forKey: defaultStorageKey) == nil)
        let reloaded = TagStore(userDefaults: defaults)
        #expect(reloaded.tagsByIdentifier.isEmpty)
    }
}
