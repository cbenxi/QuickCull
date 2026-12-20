# Design：清理范围 Sheet 重构

需求和验收标准见 [prd.md](prd.md)。本文只写技术方案。

## 0. 环境事实

- 部署目标 iOS 18.0，Swift 5 语言模式，`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`（新类型默认主线程隔离）。
- Xcode 文件系统同步目录，新建 `.swift` 自动入 target，不改 `project.pbxproj`。
- 单测 Swift Testing，UI 测试 XCTest。
- 注释用英文，UI 文案用中文。

---

## 1. 年份范围如何表示

### 1.1 扩展 `CullScope.Kind` 而不是新建类型

`CullScope` 已经是「可跨启动重建的清理范围」的唯一表示，并且已写进进度文件。年份是第四种范围，走同一条路：

```swift
enum Kind: String, Codable {
    case allPhotos
    case allVideos
    case album
    case year      // new
}

var kind: Kind
var title: String
var albumIdentifier: String?
var year: Int?     // new, only set for .year
```

`year` 是新增的可选字段。老的进度文件没有这个键，`Codable` 解到 `nil`，而老文件的 `kind` 必然不是 `.year`，所以读老文件不受影响——无需写迁移代码。

反过来（新版本写的 `.year` 被老版本读）不是 iOS 上的真实场景，不做处理。但 `CullProgressDecoding` 已经做到「一段解码失败只丢那一段」，即使发生也只是该页从零开始，不会崩。

工厂方法：

```swift
static func year(_ year: Int, kind sessionKind: CullSessionKind) -> CullScope {
    CullScope(kind: .year, title: "\(year) 年", year: year)
}
```

`title` 里不带张数——张数会随照片库变化，而 `title` 要存进文件并显示在底部栏，带上就会过期。

### 1.2 年份范围怎么 fetch

`creationDate` 落在 `[当年1月1日, 次年1月1日)` 内，且媒体类型匹配当前页：

```swift
func fetchAssets(inYear year: Int, mediaType: PHAssetMediaType, sortOrder: CullSortOrder) -> PHFetchResult<PHAsset>
```

用 `Calendar.current` 的 `date(from: DateComponents(year:month:day:))` 算边界，`NSCompoundPredicate` 合并媒体类型与日期区间。日历用当前时区，与统计时的归类保持一致（见 3.2）。

**为什么不用 `.smartAlbum` 的年份相册**：PhotoKit 没有按年份的智能相册；`PHAssetCollection` 的 `.moment` 系列在 iOS 13 已废弃。谓词是唯一可行的做法。

### 1.3 `CullProgressRestorer` 补 `.year` 分支

```swift
case .year:
    guard let year = record.scope.year else { return freshOutcome(...) }
    let assets = photoLibraryService.fetchAssets(
        inYear: year,
        mediaType: kind == .videos ? .video : .image,
        sortOrder: sortOrder
    )
    return outcome(assets, record, sortOrder)
```

`year` 缺失时退回该页默认范围并丢弃标记，与相册取不到时的处理一致。

---

## 2. 相册分组与过滤

### 2.1 `PhotoLibraryService.albums` 拆成两个数组

现在用户相册和系统相册混在一个 `albums: [PHAssetCollection]` 里，调用方分不开（R15）。改为：

```swift
private(set) var userAlbums: [PHAssetCollection] = []
private(set) var systemAlbums: [PHAssetCollection] = []
```

`fetchAlbums()` 分别填充，并在填充时过滤（R17）：

```swift
private static func isExcluded(_ collection: PHAssetCollection) -> Bool {
    switch collection.assetCollectionSubtype {
    case .smartAlbumRecentlyDeleted, .smartAlbumAllHidden: return true
    default: return false
    }
}
```

空相册的过滤**不在这里做**——判断空需要知道张数，而张数依赖当前页的媒体类型（视频页下一个只有照片的相册是空的）。放到 3.3 的目录构建里。

保留 `albums` 这个名字会让「到底包含哪些」含糊，直接改名，两个调用点（`ScopeSelectionSheet`、以及测试）一并改。

---

## 3. 目录与统计：`ScopeCatalog`

新文件 `QuickCull/Services/ScopeCatalog.swift`。

### 3.1 职责

一个页面（照片 / 视频）打开 Sheet 需要的全部数据：

```swift
struct ScopeCatalog {
    let totalCount: Int                 // 所有照片 / 所有视频的张数
    let years: [YearBucket]             // 倒序
    let userAlbums: [AlbumEntry]
    let systemAlbums: [AlbumEntry]
}

struct YearBucket: Identifiable, Equatable {
    let year: Int
    let count: Int
    var id: Int { year }
}

struct AlbumEntry: Identifiable, Equatable {
    let identifier: String
    let title: String
    let count: Int
    var id: String { identifier }
}
```

### 3.2 年份统计：一次遍历（R10、R11、R12）

```swift
static func yearBuckets(of assets: PHFetchResult<PHAsset>, calendar: Calendar = .current) -> [YearBucket] {
    var counts: [Int: Int] = [:]
    assets.enumerateObjects { asset, _, _ in
        guard let date = asset.creationDate else { return }   // R11: no bucket, still in 所有照片
        counts[calendar.component(.year, from: date), default: 0] += 1
    }
    return counts.map { YearBucket(year: $0.key, count: $0.value) }
                 .sorted { $0.year > $1.year }                 // R8
}
```

传进来的 `assets` 就是该页「所有照片」或「所有视频」的 fetch 结果，媒体类型天然正确（R12）。`enumerateObjects` 是 PhotoKit 的批量遍历，比逐个 `object(at:)` 高效。

**没有 `creationDate` 的资产**：跳过不建分组，但它仍在「所有照片」的 fetch 结果里，`totalCount` 包含它（R11、AC9）。因此年份张数之和可能小于 `totalCount`，这是预期行为。

### 3.3 相册张数与空相册过滤

每个相册 fetch 一次拿 `count`。`PHFetchResult.count` 不会把资产读进内存，代价可接受；而 `estimatedAssetCount` 在智能相册上经常是 `NSNotFound`，不可用。

```swift
let assets = service.fetchAssets(in: collection, mediaType: mediaType)
guard assets.count > 0 else { continue }   // R17: drop empty albums
```

`mediaType` 由页面决定：照片页 `.image`，视频页 `.video`。

> 注意现有 `fetchAssets(in:mediaType:)` 的 `mediaType` 为 `nil` 时不加谓词，照片页因此会把相册里的视频也算进去。照片页应显式传 `.image`，与年份统计的口径一致。这顺带修正了照片页相册张数偏大的现有缺陷。

### 3.4 缓存与失效（R20）

```swift
@Observable
final class ScopeCatalogStore {
    private(set) var photos: ScopeCatalog?
    private(set) var videos: ScopeCatalog?

    func catalog(for kind: CullSessionKind, service: PhotoLibraryService) -> ScopeCatalog
    func invalidate()
}
```

- `catalog(for:service:)` 命中缓存直接返回，未命中则构建并存下。
- 自己持有一个 `PhotoLibraryObserver`，收到变化就 `invalidate()`（两段一起清——照片库变化通常同时影响两页，分段失效的复杂度换不来什么）。
- 构建是同步的。`PHFetchResult` 的 `count` 和 `enumerateObjects` 都在主线程上跑，几万张的量级在 Sheet 呈现动画期间完成得了；异步会引入「Sheet 先空后填」的闪烁和一堆加载态。如果实测卡顿，再改成 `.task` 里异步构建 + 骨架态，**本任务先不做**。

`ScopeCatalogStore` 的生命周期：在 `QuickCullApp` 建一个 `@State`，和 `progressStore` 一样传给 `ContentView` 再传到两个页面——两页共用一个实例，缓存才共享。

### 3.5 为什么统计不挂在 `PhotoLibraryService` 上

`PhotoLibraryService` 是对 PhotoKit 的薄封装，无状态、无缓存。把带失效逻辑的缓存塞进去会让它同时承担「取数据」和「管生命周期」两件事。分开之后 `ScopeCatalog` 的纯函数部分（`yearBuckets`）可以用假数据直接测，不碰 PhotoKit。

---

## 4. 排序切换

### 4.1 `CullSession.applySortOrder(_:assets:)`

**不能复用 `applyScope`**——它第一行就是 `reset()`，会清空全部标记，与 R3 直接冲突。

新方法：

```swift
func applySortOrder(_ order: CullSortOrder, assets newAssets: PHFetchResult<PHAsset>?) {
    sortOrder = order
    if let newAssets {
        replaceAssets(with: newAssets)   // keeps marks, remaps undo indices, repositions
    } else {
        saveProgress()
    }
}
```

`replaceAssets(with:)` 已有，内部走 `reconcile(previous:current:)`：

- `decisions` 按标识符过滤。重排前后是同一批标识符，**全部存活**（R3 ✓）。
- `undoStack` 的 `index` 按新顺序重映射。这一步是必要的：`CullAction.index` 存的是位置，不重映射则撤销会跳到错误的照片。
- 位置：`firstSurvivor(in: previous[start...])` 第一个就是当前照片的标识符，它在新顺序里一定存在 → 定位到它（R4 ✓）。
- 末尾 `saveProgress()`（R5 ✓）。

所以排序切换没有新的对账逻辑，只是换一个 fetch 结果进去。

### 4.2 排序切换不走确认弹窗

`ScopeSwitchModifier` 当前的流程是「Sheet 记下选择 → dismiss → 有标记则确认 → apply」。排序切换必须绕开它（R3、R22）：

Sheet 的回调拆成两个：

```swift
let onSelectScope: (PHFetchResult<PHAsset>, CullScope) -> Void   // 走确认
let onSelectSortOrder: (CullSortOrder) -> Void                   // 不走确认，立即生效
```

`onSelectSortOrder` 在用户点分段控件时立刻触发，**Sheet 不关闭**——切排序和选范围是两件事，切完顺手再选范围是常见操作，强制关闭 Sheet 会让用户重新打开。

### 4.3 排序切换时谁来重新 fetch

当前范围是什么，就用新的 `sortOrder` 重新 fetch 什么。这段逻辑在两个 ViewModel 里重复，抽成一个纯函数：

```swift
extension CullProgressRestorer {
    /// Rebuilds the fetch result for a scope that is already in effect, under a new sort order.
    func fetchResult(for scope: CullScope, kind: CullSessionKind, sortOrder: CullSortOrder) -> PHFetchResult<PHAsset>?
}
```

`CullProgressRestorer.restore(_:kind:)` 内部本就在做「由 `CullScope` 重建 `PHFetchResult`」，把那段 switch 提出来复用，`restore` 改为调用它。相册已被删除时返回 `nil`，调用方保持原顺序不动（不该因为切个排序就把用户踢回默认范围）。

ViewModel 侧：

```swift
func applySortOrder(_ order: CullSortOrder) {
    guard order != session.sortOrder, let scope = session.scope else { return }
    let restorer = CullProgressRestorer(photoLibraryService: photoLibraryService)
    let assets = restorer.fetchResult(for: scope, kind: .photos, sortOrder: order)
    session.applySortOrder(order, assets: assets)
    updateCacheWindow()
}
```

### 4.4 `applyScope` 补上 `sortOrder` 参数的传递

现在两个 ViewModel 的 `applyScope` 都硬写 `sortOrder: .default`（当时排序 UI 还不存在，注释里写明了「当排序切换到来时，所选顺序随 fetch 结果一起传进来」）。改为传 `session.sortOrder`，并且 Sheet 在构造 fetch 结果时就用当前排序——否则选完范围排序会被悄悄重置成「最新优先」。

---

## 5. Sheet 的结构

### 5.1 新的参数

```swift
struct ScopeSelectionSheet: View {
    let photoLibraryService: PhotoLibraryService
    let catalogStore: ScopeCatalogStore
    let sessionKind: CullSessionKind        // replaces `videoOnly`
    let currentScope: CullScope?            // new: for the checkmark and scroll target
    let currentSortOrder: CullSortOrder     // new
    let onSelectScope: (PHFetchResult<PHAsset>, CullScope) -> Void
    let onSelectSortOrder: (CullSortOrder) -> Void
}
```

`videoOnly: Bool` 换成 `sessionKind: CullSessionKind`：目录、年份谓词、相册过滤的媒体类型都要用它，再用一个布尔到处转换容易出错。

### 5.2 布局

```
NavigationStack
├─ Picker（.segmented）最新优先 / 最旧优先     ← 列表之外，固定在顶部
└─ ScrollViewReader { List {
     Section 媒体类型   所有照片（12,847）        ← 视频页只有「所有视频」
     Section 年份       2025 年（3,891）…
     Section 我的相册   旅行（234）…              ← 为空则整段不渲染
     Section 系统相册   [折叠/展开]               ← 默认折叠
   } }
```

分段控件放在 `List` 之上、`NavigationStack` 之内（PRD 第 9 条：「固定在列表之上、不作为列表项」）。

### 5.3 选中标识与滚动定位（R19）

删掉现有那个赋值后立即 dismiss、从未渲染的 `@State selectedScope`。改为由传进来的 `currentScope` 直接算：

```swift
private enum RowID: Hashable {
    case allPhotos, allVideos
    case year(Int)
    case album(String)
}

private func rowID(of scope: CullScope) -> RowID?
```

每行 `.id(rowID)`，选中行尾部加 `Image(systemName: "checkmark")`。`ScrollViewReader` 在 `.onAppear` 里 `proxy.scrollTo(selectedRowID, anchor: .center)`。

系统相册折叠时，目标行不在视图树里，`scrollTo` 无效。因此：**当前范围落在系统相册里时，该段初始为展开**。这个判断在 `.onAppear` 之前就能从 `currentScope` 算出来，作为 `@State isSystemAlbumsExpanded` 的初值。

### 5.4 无障碍标识

按 [component-guidelines](../../spec/frontend/component-guidelines.md) 已沉淀的教训，**不要把 `accessibilityIdentifier` 加在含交互子元素的容器上**，否则 SwiftUI 会把整棵子树折叠成一个元素，UI 测试找不到内部按钮。

标识符命名：`scope.sort.newestFirst` / `scope.sort.oldestFirst` / `scope.row.allPhotos` / `scope.row.year.2025` / `scope.systemAlbums.toggle`。

---

## 6. 接线

| 文件 | 改动 |
|---|---|
| `QuickCullApp.swift` | 新建 `@State catalogStore`，传给 `ContentView` |
| `ContentView.swift` | 新增 `catalogStore` 参数，传给两个页面 |
| `PhotoCleanupView` / `VideoCleanupView` | `.scopeSwitch(...)` 多传 `catalogStore` 与 `sessionKind`，新增 `onSortOrder` 回调 |
| `ScopeSwitchModifier` | 透传新参数；`onSelectSortOrder` 不进 `pendingScope`，直接调用 |
| 两个 ViewModel | 新增 `applySortOrder(_:)`；`applyScope` 改传 `session.sortOrder` |

---

## 7. 测试策略

### 7.1 能用单测覆盖的（优先）

- `ScopeCatalog.yearBuckets(of:)`：需要 `PHFetchResult`，模拟器照片库里有种子照片，可直接调。断言「年份集合非空」「张数之和 ≤ totalCount」「倒序排列」，不断言具体年份（种子照片的日期不受我们控制）。
- `CullScope` 的 `.year` 往返编解码。
- `CullSession.applySortOrder`：用 `fixedIdentifiers` 构造，传 `nil` assets，断言 `sortOrder` 变了、`decisions` 原样、`canUndo` 不变。
- 换序后标记与位置的保全：用两个 `fixedIdentifiers` 顺序相反的 session 不好造（`fixedIdentifiers` 是 `let`），改为直接测 `reconcile(previous:current:)` 在「同一批标识符、顺序反转」下的行为——这正是排序切换走的那条路径。
- `CullProgressRestorer.fetchResult(for:kind:sortOrder:)` 对四种 Kind 的分支，含 `.year` 缺 `year` 时返回 `nil`、相册不存在时返回 `nil`。
- 相册过滤：`isExcluded` 对 `.smartAlbumRecentlyDeleted` / `.smartAlbumAllHidden` 返回 true，对普通相册返回 false。

### 7.2 UI 测试（克制）

现有 18 项 UI 测试跑一轮约数分钟，且在多 worktree 并发下极不稳定（见 quality-guidelines）。只加 2 项：

- 打开 Sheet → 排序分段控件存在且可切换 → Sheet 未关闭。
- 打开 Sheet → 当前范围行带勾选。

年份段、相册段的内容依赖模拟器照片库的具体构成，断言不稳，交给单测。

### 7.3 必须人工验证的

- AC17（缓存命中，不重复抓取）与 AC18（照片库变化后失效）：自动化需要注入计数器，成本高于收益。改为在实机/模拟器上连开两次 Sheet 观察响应，并在相册里删一张后重开确认张数变化。

---

## 8. 回滚点

1. **第 1 节 + 第 2 节 + 第 3 节完成**：新增 `ScopeCatalog`、扩展 `CullScope`、拆分 `albums`。除 `albums` 改名外均为纯新增，Sheet 尚未使用，运行时行为不变。
2. **第 4 节完成**：`applySortOrder` 存在但无人调用，行为不变。
3. **第 5、6 节完成**：Sheet 换新，这是第一个用户可见的节点，也是最需要在模拟器上实际点一遍的节点。
4. 整体：本任务在自己的分支上提交，`git revert` 即可。
