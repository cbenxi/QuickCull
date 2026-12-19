# Design：清理会话进度跨启动持久化

需求和验收标准见 [prd.md](prd.md)。本文只写技术方案。

## 0. 环境事实

- 部署目标 iOS 18.0，Swift 5 语言模式，`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`（新类型默认主线程隔离，不需要额外标注）。
- 项目使用 Xcode 文件系统同步目录（`PBXFileSystemSynchronizedRootGroup`），新建的 `.swift` 文件自动加入 target，不需要改 `project.pbxproj`。
- 单元测试用 Swift Testing，UI 测试用 XCTest。

---

## 1. 一个文件还是两个文件

照片页和视频页是两个独立的 `CullSession` 实例（`QuickCullApp.session` / `ContentView.videoSession`）。

**决定：一个 JSON 文件，顶层按会话种类分两段。**

| | 一个文件两段（采用） | 每页一个文件 |
|---|---|---|
| 版本号与格式迁移 | 一处 | 两处，且可能出现版本不一致 |
| `isExcludedFromBackup` | 设置一次 | 每个文件都要设置，且每个都要处理"文件还不存在"的情况 |
| 并发写 | 两个会话都在 MainActor 上，store 持有完整内存快照整体写，不存在竞争 | 同样没有竞争，但多一个文件要管理 |
| 一页的数据损坏 | 解码按段进行，一段坏不影响另一段（见 4.3） | 天然隔离 |

一个文件的唯一劣势是"一段坏可能拖累另一段"，通过按段解码（每段单独 `try?`）消除。

---

## 2. 数据模型

### 2.1 清理范围：`CullScope`（新文件 `QuickCull/Models/CullScope.swift`）

现在 `CullSession.scopeTitle: String?` 只是给用户看的字符串，无法据此重建 `PHFetchResult`。改为结构化表示：

```swift
import Foundation

/// A clean-up scope that can be rebuilt after a cold start.
///
/// `title` is what the bottom bar shows. `albumIdentifier` is only set for `.album` and is the
/// album's PhotoKit local identifier, so the album can be fetched again on the next launch.
struct CullScope: Codable, Equatable {
    enum Kind: String, Codable {
        case allPhotos
        case allVideos
        case album
    }

    var kind: Kind
    var title: String
    var albumIdentifier: String?

    static func allPhotos() -> CullScope { CullScope(kind: .allPhotos, title: "所有照片") }
    static func allVideos() -> CullScope { CullScope(kind: .allVideos, title: "所有视频") }
    static func album(identifier: String, title: String) -> CullScope {
        CullScope(kind: .album, title: title, albumIdentifier: identifier)
    }
}
```

相册范围在视频页要只取视频（现在由 `ScopeSelectionSheet.videoOnly` 决定）。这个过滤**不存进 `CullScope`**，由会话种类推断：视频会话用 `.video` 过滤，照片会话不过滤。理由：照片页也能选「所有视频」范围，所以 `kind` 必须独立存；但相册的媒体类型过滤始终等于"这是哪个页签"，存了反而可能和页签矛盾。

### 2.2 排序：`CullSortOrder`（同文件）

```swift
/// How the clean-up list is ordered. The scope sheet will let the user switch this; see PRD §16.2.
enum CullSortOrder: String, Codable {
    case newestFirst
    case oldestFirst

    static let `default` = CullSortOrder.newestFirst

    var sortDescriptors: [NSSortDescriptor] {
        [NSSortDescriptor(key: "creationDate", ascending: self == .oldestFirst)]
    }
}
```

`PhotoLibraryService` 的三个 fetch 方法各加一个 `sortOrder: CullSortOrder = .default` 参数，内部用 `sortOrder.sortDescriptors` 替换写死的 `NSSortDescriptor(key: "creationDate", ascending: false)`。默认值等于现有行为，现有调用点不受影响。

### 2.3 标记的存储表示：为"收藏将来移出 `CullDecision`"留余地

`CullDecision` 现在是 `enum { undecided, keep, delete, favorited }`。将来收藏要改成写回 `PHAsset.isFavorite`，`.favorited` 会从枚举里消失。

**不让 `CullDecision` 直接 `Codable`**，而是单独定义存储字符串，并在解码时把**不认识的值当作未标记跳过**：

```swift
// CullDecision.swift
extension CullDecision {
    /// How this decision is written to the progress file. `undecided` is not stored at all.
    ///
    /// Decoding ignores values it does not know, so removing a case from this enum — the planned
    /// move of favorites to `PHAsset.isFavorite` — leaves older files readable instead of failing.
    var storageValue: String? {
        switch self {
        case .undecided: return nil
        case .keep: return "keep"
        case .delete: return "delete"
        case .favorited: return "favorited"
        }
    }

    init?(storageValue: String) {
        switch storageValue {
        case "keep": self = .keep
        case "delete": self = .delete
        case "favorited": self = .favorited
        default: return nil
        }
    }
}
```

满足 R4：`.favorited` 移除后，`init?(storageValue:)` 的 `"favorited"` 分支一并删除，旧文件里的收藏条目被跳过，当作未标记。文件格式和版本号都不需要动。

### 2.4 文件结构：`CullProgressFile`（新文件 `QuickCull/Models/CullProgress.swift`）

```swift
import Foundation

/// Which page a saved progress record belongs to.
enum CullSessionKind: String, Codable, CaseIterable {
    case photos
    case videos
}

/// One page's saved clean-up progress.
struct CullProgressRecord: Codable, Equatable {
    var scope: CullScope
    var sortOrder: CullSortOrder
    /// The current photo first, then the photos after it, then the ones before it — the order the
    /// position is searched for on restore. See `CullSession.positionAnchors(limit:)`.
    var positionAnchors: [String]
    /// Decision per PhotoKit local identifier. Values are `CullDecision.storageValue`.
    var marks: [String: String]
}

/// The whole progress file. Undo history is deliberately absent (PRD R3).
struct CullProgressFile: Codable, Equatable {
    static let currentVersion = 1

    var version: Int = CullProgressFile.currentVersion
    var records: [String: CullProgressRecord] = [:]   // keyed by CullSessionKind.rawValue

    subscript(kind: CullSessionKind) -> CullProgressRecord? {
        get { records[kind.rawValue] }
        set { records[kind.rawValue] = newValue }
    }
}
```

JSON 示例：

```json
{
  "version": 1,
  "records": {
    "photos": {
      "scope": { "kind": "album", "title": "旅行", "albumIdentifier": "ABC-123/L0/040" },
      "sortOrder": "newestFirst",
      "positionAnchors": ["id-17", "id-18", "id-19", "id-16", "id-15"],
      "marks": { "id-03": "delete", "id-07": "keep", "id-12": "delete" }
    },
    "videos": { "...": "..." }
  }
}
```

1000 条标记约 50KB，符合 PRD 的数据量估计。

---

## 3. 持久化层

### 3.1 协议与实现（新文件 `QuickCull/Services/CullProgressStore.swift`）

参照 `PhotoDeleting` 的做法用协议注入，使单测完全不碰文件系统（R9）。

```swift
import Foundation

/// Reads and writes the clean-up progress file.
///
/// Views and view models depend on this protocol rather than the file system, so tests can run
/// against an in-memory store.
protocol CullProgressStoring {
    /// The saved progress, or nil when there is nothing usable to restore.
    func load() -> CullProgressFile?
    /// Best effort. A failed write is ignored: the app keeps working without persistence (PRD R10).
    func save(_ file: CullProgressFile)
}

/// Keeps progress in memory only. Used by tests and by UI test runs.
final class InMemoryCullProgressStore: CullProgressStoring {
    private var file: CullProgressFile?

    init(file: CullProgressFile? = nil) { self.file = file }

    func load() -> CullProgressFile? { file }
    func save(_ file: CullProgressFile) { self.file = file }
}
```

```swift
/// Stores progress as a JSON file in Application Support.
///
/// The file is excluded from iCloud and iTunes backups: restoring a backup onto a new phone gives
/// every photo a new local identifier, so the saved marks would all be stale anyway (PRD R7).
final class FileCullProgressStore: CullProgressStoring {
    private let fileURL: URL

    init?(fileName: String = "cull-progress.json") {
        guard let support = try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        ) else { return nil }
        let directory = support.appendingPathComponent("QuickCull", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent(fileName)
    }

    func load() -> CullProgressFile? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return CullProgressDecoding.decode(data)
    }

    func save(_ file: CullProgressFile) {
        guard let data = try? JSONEncoder().encode(file) else { return }
        do {
            try data.write(to: fileURL, options: .atomic)
            excludeFromBackup()
        } catch {
            // Disk full or sandbox unwritable. This run simply does not persist (PRD R10).
        }
    }

    private func excludeFromBackup() {
        var url = fileURL
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }
}
```

说明：
- `Application Support` 而不是 `Documents`：`Documents` 是放用户自己能看到、能通过「文件」App 取走的内容的地方；清理进度是 App 的内部状态。
- `init?` 可失败：取不到 Application Support 目录时返回 nil，调用方退回内存实现（见 5.1）。
- `.atomic` 写入：写临时文件再替换，进程被杀时不会留下半个 JSON。
- `isExcludedFromBackup` 每次写后设置。文件不存在时设置会失败，所以放在写成功之后。

### 3.2 降级解码（R17）

```swift
/// Decoding that never throws: a damaged or unknown file is treated as "nothing to restore".
enum CullProgressDecoding {
    static func decode(_ data: Data) -> CullProgressFile? {
        let decoder = JSONDecoder()
        // Version first: an unknown version means a newer build wrote this file.
        guard let probe = try? decoder.decode(VersionProbe.self, from: data),
              probe.version == CullProgressFile.currentVersion else { return nil }
        guard let raw = try? decoder.decode(RawFile.self, from: data) else { return nil }

        var file = CullProgressFile()
        for (key, value) in raw.records {
            // One damaged page must not cost the other page its progress.
            guard CullSessionKind(rawValue: key) != nil,
                  let encoded = try? JSONEncoder().encode(value),
                  let record = try? decoder.decode(CullProgressRecord.self, from: encoded)
            else { continue }
            file.records[key] = record
        }
        return file.records.isEmpty ? nil : file
    }

    private struct VersionProbe: Decodable { let version: Int }
    private struct RawFile: Decodable { let records: [String: AnyCodableValue] }
}
```

`AnyCodableValue` 是一个最小的 JSON 值容器（`null` / `Bool` / `Double` / `String` / 数组 / 字典），只用于把一段原样接住再单独解码。写在同一个文件里，约 40 行。

降级矩阵：

| 情况 | 结果 |
|---|---|
| 文件不存在 | `load()` 返回 nil |
| 内容不是 JSON | `VersionProbe` 解码失败 → nil |
| 缺 `version` 字段 | 同上 → nil |
| `version` 不是 1 | → nil |
| `records` 中某段字段缺失或类型不对 | 跳过该段，另一段照常恢复 |
| 某段 `marks` 里有不认识的标记值 | 该条标记跳过（2.3），该段其余标记正常（见 4.2） |
| 两段都不可用 | → nil |

任何一条都不抛出、不崩溃、不弹窗。

---

## 4. `CullSession` 的改动

### 4.1 范围与排序

```swift
// 替换 scopeTitle 存储属性
private(set) var scope: CullScope?
private(set) var sortOrder: CullSortOrder = .default

/// Name of the chosen clean-up scope. nil means the default scope for the page.
var scopeTitle: String? { scope?.title }
```

`scopeTitle` 变成计算属性，`PhotoCleanupView` / `VideoCleanupView` 里的 `session.scopeTitle ?? "所有照片"` 不用改。

`applyScope` 改签名：

```swift
/// Switches to a new clean-up scope. This clears every mark and the undo history,
/// so the UI must confirm with the user first whenever marks exist.
func applyScope(_ assets: PHFetchResult<PHAsset>, scope: CullScope, sortOrder: CullSortOrder = .default) {
    reset()
    self.assets = assets
    self.scope = scope
    self.sortOrder = sortOrder
    saveProgress()
}
```

调用点同步更新：`ScopeSelectionSheet` 的 `onSelect` 回调由 `(PHFetchResult, String)` 改为 `(PHFetchResult, CullScope)`，`ScopeSwitchModifier.onApply`、两个 ViewModel 的 `applyScope` 一路跟着改。`ScopeSwitchTests` 里 `applyScope(..., title: "测试相册")` 的两处断言同步更新为 `scope: .album(identifier: "x", title: "测试相册")`。

### 4.2 恢复与对账

```swift
/// Restores saved marks and position, keeping only photos that are still in the current scope.
///
/// Undo history stays empty: undoing an action from a previous launch is confusing, and a saved
/// `CullAction` holds an index that the library order may no longer match (PRD R3).
/// - Returns: true when at least one mark survived.
@discardableResult
func restore(marks: [String: String], positionAnchors: [String]) -> Bool {
    let present = Set(allIdentifiers)
    var restored: [String: CullDecision] = [:]
    for (identifier, raw) in marks {
        // Reconcile against the library: a photo deleted while the app was closed loses its mark.
        guard present.contains(identifier) else { continue }
        // Skip marks this build no longer understands, instead of failing the whole restore.
        guard let decision = CullDecision(storageValue: raw) else { continue }
        restored[identifier] = decision
    }

    decisions = restored
    undoStack.removeAll()
    moveToFirstSurviving(of: positionAnchors)
    return !restored.isEmpty
}
```

**对账为什么不用 `PHAsset.fetchAssets(withLocalIdentifiers:)`**：恢复发生在 fetch result 已经取好之后，`allIdentifiers` 就是当前范围内全部仍然存在的照片。用集合判断是 O(n)，不需要再查一次 PhotoKit。这也正确处理了"照片还在库里，但已经不在当前相册范围内"——那条标记同样该丢弃，因为会话只针对当前范围。

与现有 `reconcile(previous:current:)` 的区别：`reconcile` 处理的是运行期间一次库变化，已知变化前后的完整顺序，还要搬运 `undoStack` 的 index；`restore` 处理冷启动，没有"变化前的顺序"，也不搬运撤销历史。两者都保留。

### 4.3 位置锚点：可复用的定位逻辑

排序切换功能（PRD §16.2，不在本任务范围）需要的是同一套逻辑：换掉 fetch result，然后让当前位置跟着当前照片走。做成两个公开方法：

```swift
/// Identifiers that pin the current position, in the order a restore should try them: the current
/// photo first, then the photos after it, then the ones before it.
///
/// Used when the list order changes — a cold start, or a sort-order switch — so the position can
/// follow the photo it pointed at instead of a numeric index that no longer means the same thing.
func positionAnchors(limit: Int = 10) -> [String] {
    guard totalCount > 0 else { return [] }
    var anchors: [String] = []
    if let current = currentIdentifier { anchors.append(current) }
    for offset in 1...max(1, limit) {
        if let after = identifier(at: currentIndex + offset) { anchors.append(after) }
    }
    for offset in 1...max(1, limit) {
        if let before = identifier(at: currentIndex - offset) { anchors.append(before) }
    }
    return anchors
}

/// Moves to the first identifier that is still in the list. Falls back to the first photo.
func moveToFirstSurviving(of anchors: [String]) {
    var indexByIdentifier: [String: Int] = [:]
    for (index, identifier) in allIdentifiers.enumerated() { indexByIdentifier[identifier] = index }
    currentIndex = anchors.compactMap { indexByIdentifier[$0] }.first ?? 0
}
```

锚点顺序正好实现 PRD R13：当前照片 → 其后最近的 → 其前最近的 → 第一张。`limit: 10` 让记录里最多 21 个标识符（约 1KB），同时覆盖了"关闭期间删掉了当前照片附近十几张"这种现实情况。

排序切换以后会这样复用：

```swift
let anchors = session.positionAnchors()
session.assets = photoLibraryService.fetchAllPhotos(sortOrder: newOrder)
session.moveToFirstSurviving(of: anchors)
```

### 4.4 保存的触发点与合并

`CullSession` 自己持有 store 并在每次状态变化后保存，比让每个 ViewModel 记得调用可靠（R1）。

```swift
@ObservationIgnored private let progressStore: CullProgressStoring?
@ObservationIgnored private let sessionKind: CullSessionKind
@ObservationIgnored private var isSavePending = false

init(
    fixedIdentifiers: [String]? = nil,
    kind: CullSessionKind = .photos,
    progressStore: CullProgressStoring? = nil
) { ... }
```

现有的 `CullSession()` 和 `CullSession(fixedIdentifiers:)` 调用（测试、预览、`ContentView.videoSession`）不传 store，行为完全不变。

要调用 `saveProgress()` 的位置：`setDecision`、`undo`、`reset`、`applyScope`、`removeDeletedAssets`、`reconcile`、`restore`、`moveToIndex` / `advanceToNextUndecided`（位置变化也要记）。

**合并写入**，避免连续滑动时每一下都编码加写盘：

```swift
/// Queues a write for the end of this run loop turn, so a burst of swipes writes once.
/// The write itself is not deferred past that: iOS can kill the process without running any
/// background callback, so progress must not wait for `didEnterBackground` (PRD R1).
private func saveProgress() {
    guard progressStore != nil, !isSavePending else { return }
    isSavePending = true
    Task { @MainActor [weak self] in
        self?.isSavePending = false
        self?.writeProgress()
    }
}

private func writeProgress() {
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
```

`scope == nil`（还没加载完）时不写，避免把空范围覆盖掉上次的记录。

编码和写盘都在主线程：50KB 的 atomic write 是毫秒级，合并后每次滑动最多一次。若 Mac 上实测有卡顿，再把 `FileCullProgressStore.save` 移到串行后台队列（协议不变，只改实现）。

---

## 5. 恢复流程

### 5.1 注入（`QuickCullApp` / `ContentView`）

```swift
// QuickCullApp.swift
/// Launch argument used by UI tests so each launch starts with no saved progress.
static let inMemoryProgressArgument = "-UITestInMemoryProgress"

static func makeProgressStore() -> CullProgressStoring {
    if ProcessInfo.processInfo.arguments.contains(inMemoryProgressArgument) {
        return InMemoryCullProgressStore()
    }
    return FileCullProgressStore() ?? InMemoryCullProgressStore()
}

@State private var progressStore: CullProgressStoring = QuickCullApp.makeProgressStore()
@State private var session = CullSession(kind: .photos, progressStore: QuickCullApp.makeProgressStore())
```

两个会话必须共用同一个 store 实例（否则 `InMemoryCullProgressStore` 下两段互相看不见）。所以 store 在 `QuickCullApp` 建一次，照片会话在那里建，视频会话从 `ContentView` 接收 store 后建：`ContentView` 新增 `let progressStore: CullProgressStoring`，`@State private var videoSession: CullSession` 在 `init` 中用它构造。

`FileCullProgressStore()` 返回 nil（拿不到 Application Support）时退回内存实现，App 照常可用，只是不持久化（R10）。

### 5.2 重建范围：`CullProgressRestorer`（新文件 `QuickCull/Services/CullProgressRestorer.swift`）

```swift
import Photos

/// Rebuilds a page's fetch result and marks from the saved progress file.
struct CullProgressRestorer {
    let photoLibraryService: PhotoLibraryService

    struct Outcome {
        let assets: PHFetchResult<PHAsset>
        let scope: CullScope
        let sortOrder: CullSortOrder
        /// Empty when the scope could not be rebuilt, so the page starts fresh.
        let marks: [String: String]
        let positionAnchors: [String]
    }

    /// - Parameter kind: which page is being restored; decides the default scope and whether an
    ///   album scope is limited to videos.
    func restore(_ record: CullProgressRecord?, kind: CullSessionKind) -> Outcome {
        let sortOrder = record?.sortOrder ?? .default

        guard let record else { return freshOutcome(kind: kind, sortOrder: sortOrder) }

        switch record.scope.kind {
        case .allPhotos:
            return outcome(photoLibraryService.fetchAllPhotos(sortOrder: sortOrder), record)
        case .allVideos:
            return outcome(photoLibraryService.fetchAllVideos(sortOrder: sortOrder), record)
        case .album:
            guard let identifier = record.scope.albumIdentifier,
                  let album = Self.fetchAlbum(identifier) else {
                // The album was deleted while the app was closed. Fall back to the page's default
                // scope and drop the marks: they belonged to a scope that no longer exists.
                return freshOutcome(kind: kind, sortOrder: sortOrder)
            }
            let assets = photoLibraryService.fetchAssets(
                in: album,
                mediaType: kind == .videos ? .video : nil,
                sortOrder: sortOrder
            )
            return outcome(assets, record)
        }
    }

    private static func fetchAlbum(_ identifier: String) -> PHAssetCollection? {
        PHAssetCollection.fetchAssetCollections(
            withLocalIdentifiers: [identifier], options: nil
        ).firstObject
    }
    ...
}
```

`freshOutcome` 返回该页默认范围（照片页 `fetchAllPhotos` + `CullScope.allPhotos()`，视频页 `fetchAllVideos` + `CullScope.allVideos()`）、空 marks、空 anchors。

**排序丢失的旧文件**：`CullProgressRecord.sortOrder` 是非可选字段，旧文件缺它会让该段解码失败并被跳过（3.2 的"某段字段缺失"），结果是该页从零开始。考虑到本任务是第一个写该文件的版本，线上不存在缺这个字段的文件；R15 的兜底由 `record?.sortOrder ?? .default` 覆盖（记录整体缺失的情况）。这一点在 PRD R15 上是满足的，但如果将来要容忍字段缺失，把 `sortOrder` 改为可选并在读取时取默认值即可。

### 5.3 ViewModel 接线

`PhotoCleanupViewModel.loadPhotos()` 现在是：

```swift
func loadPhotos() {
    guard !isLoaded else { return }
    let result = photoLibraryService.fetchAllPhotos()
    session.assets = result
    isLoaded = true
    startObservingLibrary()
    updateCacheWindow()
}
```

改为：

```swift
func loadPhotos() {
    guard !isLoaded else { return }
    let restorer = CullProgressRestorer(photoLibraryService: photoLibraryService)
    let outcome = restorer.restore(progressStore?.load()?[.photos], kind: .photos)
    session.adoptRestored(outcome)   // sets assets, scope, sortOrder, then restore(marks:anchors:)
    isLoaded = true
    startObservingLibrary()
    updateCacheWindow()
}
```

`CullSession.adoptRestored(_:)` 按顺序做四件事：设置 `assets` / `scope` / `sortOrder`，调用 `restore(marks:positionAnchors:)` 对账并定位，然后 `writeProgress()` 把对账结果立即写回（R16）。注意这里直接调 `writeProgress()` 而非 `saveProgress()`，不走合并，保证对账结果落盘不依赖下一轮事件循环。

`VideoCleanupViewModel.loadVideos()` 同理，`kind: .videos`。

两个 ViewModel 的 `init` 新增 `progressStore: CullProgressStoring?` 参数（默认 nil），现有测试 `PhotoCleanupViewModelTests` 不传即可，行为不变。

### 5.4 数据流

```
冷启动
  QuickCullApp 创建共享 store（文件实现，或 UI 测试下的内存实现）
    → CullSession(kind:progressStore:) ×2
    → PhotoCleanupView.task → loadPhotos()
        → store.load()                      文件损坏/不存在 → nil → 全新会话
        → CullProgressRestorer.restore()    相册已删 → 退回默认范围、丢弃标记
        → session.adoptRestored()
            → 设置 assets / scope / sortOrder
            → restore(marks:anchors:)       按 allIdentifiers 对账，丢弃已不存在的
            → undoStack 保持空              撤销按钮不可用
            → moveToFirstSurviving(anchors) 位置跟着照片走
            → writeProgress()               把对账结果写回

运行中
  划动 / 撤销 / 清除标记 / 范围切换 / 库变化
    → CullSession 状态变化
    → saveProgress() 合并到本轮事件循环末尾
    → writeProgress() → store.save() → 原子写 + isExcludedFromBackup
```

---

## 6. UI 测试的影响

现有 UI 测试在同一台模拟器上连续启动 App，并断言「划一下后待删除数为 1」。一旦进度落盘，第二个测试启动时会恢复上一个测试留下的标记，计数不再从 0 开始——**现有 22 项 UI 测试会大面积失败**。

照搬标签的做法：新增启动参数 `-UITestInMemoryProgress`，在 `UITestSupport.launchQuickCull()` 里和 `-UITestInMemoryTags` 一起加上（5.1 已含读取逻辑）。所有 UI 测试都走 `launchQuickCull()`，只需改这一处。

`QuickCullUITestsLaunchTests` 自己 `XCUIApplication()` 不走 `launchQuickCull()`，但它只截图不断言计数，不受影响。

---

## 7. 风险

| 风险 | 处理 |
|---|---|
| 大相册冷启动时 `allIdentifiers` 遍历（`PHFetchResult` 逐个取 `localIdentifier`）较慢 | 对账只做一次，发生在已有的 fetch 之后。若实测慢，改用 `PHFetchResult.objects(at:)` 批量取。先按简单实现做，在 Mac 上观察启动耗时。 |
| 主线程写盘 | 合并到每轮事件循环一次，50KB 原子写。实测卡顿则把 `save` 移到串行后台队列，协议不变。 |
| `isExcludedFromBackup` 在某些沙盒配置下设置失败 | `try?` 忽略。最坏结果是文件进了备份，不影响功能。 |
| 恢复出的标记指向的照片在恢复后、确认删除前又被外部删除 | 已有机制覆盖：运行期间由 `PhotoLibraryObserver` + `applyLibraryChange` 处理；`SystemPhotoDeleter` 对已不存在的标识符也会正常返回 true。 |
| `CullScope` 改动波及 `ScopeSelectionSheet` → `ScopeSwitchModifier` → 两个 ViewModel → `CullSession` 四层 | 编译器会把所有调用点标出来；`ScopeSwitchTests` 两处断言同步更新。改动是机械的。 |
| API 签名未经编译验证 | 本设计中的签名按文档写成，以 Xcode 编译结果为准。实现阶段在 Mac 上用 `Scripts/run-tests.sh` 验证。 |

---

## 8. 回滚

新增文件：`CullScope.swift`、`CullProgress.swift`、`CullProgressStore.swift`、`CullProgressRestorer.swift`，以及对应测试文件。

修改文件：`CullSession.swift`、`CullDecision.swift`、`PhotoLibraryService.swift`、`QuickCullApp.swift`、`ContentView.swift`、两个 CleanupViewModel、`ScopeSelectionSheet.swift`、`ScopeSwitchModifier.swift`、`ScopeSwitchTests.swift`、`UITestSupport.swift`、`PRODUCT_REQUIREMENTS.md`。

本任务在自己的 worktree 分支上单独提交，回滚即 `git revert` 该提交。中间回滚点见 [implement.md](implement.md)。
