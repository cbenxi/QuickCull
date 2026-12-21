# 测试卫生与 Swift 6 警告清理

## Goal

1. 让 `CullSessionRestoreTests` 中所有 `adoptRestored` 调用显式传入 `prunesSavedMarks`，不再依赖测试宿主实时的 PhotoKit 授权状态（模拟器处于有限访问时会静默改变语义）。
2. 在保持 `SWIFT_VERSION = 5.0`、不改变行为的前提下，清理 36 条「this is an error in the Swift 6 language mode」警告：
   - `PhotoCleanupViewModel` / `VideoCleanupViewModel` 库变化回调中 `weak self` 被内层并发闭包捕获（2 条）。
   - `CullDecision` 的 `Equatable` 一致性被默认 `MainActor` 隔离，在 swift-testing `#expect` 展开中不可用（34 条）。

## Background（已核实）

- 工程设置：App target 开启 `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` 与 `SWIFT_APPROACHABLE_CONCURRENCY = YES`，语言模式仍为 Swift 5。默认隔离让 `CullDecision` 成为 main-actor 隔离类型，`InferIsolatedConformances` 又把它合成的 `Equatable`/`Hashable` 一致性推断为 `@MainActor` 隔离；`#expect` 宏在 nonisolated 上下文比较决策时产生 34 条警告。
- `PhotoLibraryObserver` 的 `handler` 是 `@Sendable (PHChange) -> Void`。两个 ViewModel 的外层闭包用 `[weak self]` 捕获后，内层 `Task { @MainActor in guard let self ... }` 又捕获了这份可变的 weak 存储，编译器报 `reference to captured var 'self' in concurrently-executing code`。
- `CullSession.adoptRestored(..., prunesSavedMarks: Bool = CullSession.libraryListingIsComplete())` 的默认值读取实时授权状态；规范（`.trellis/spec/backend/database-guidelines.md`）明确要求把该开关作为测试接缝显式传入。
- 工作区当前快照：`CullSessionRestoreTests.swift` 共 10 处 `adoptRestored` 调用，其中 5 处未传 `prunesSavedMarks`（收藏任务在 `HEAD` 之后新增了 `adoptRestoredDropsLegacyFavoritedMarksFromTheFile`，同时移除了 `.favorited` 相关用例；与任务描述里的 12 处 / 7 处不一致，以当前文件为准，全部补齐后为 10/10）。
- 同类问题：`CullSessionTests.swift`（7 处）与 `SortOrderTests.swift`（3 处）调用 `reconcile(previous:current:)` 时未传 `prunesMissingMarks`，同样落回读取实时授权状态的默认值。

## Requirements

- **R1** `CullSessionRestoreTests.swift` 中每一处 `adoptRestored` 调用都显式传入 `prunesSavedMarks: true` 或 `false`，取值符合该用例意图，并附简短注释说明；断言保持不变。
- **R2** 不改变 `adoptRestored` 的生产实现和默认参数；测试不再依赖模拟器的实时授权状态。
- **R3** 两个 ViewModel 的库变化回调改用安全的捕获写法，消除 `reference to captured var 'self'` 警告，回调触发后的行为（应用到会话、清理标签、刷新当前照片显示）不变。
- **R4** 消除 `CullDecision` 在 `#expect` 中的 main actor 隔离一致性警告：让 `CullDecision` 本身（含其 `Equatable`/`Hashable` 一致性）不参与默认 `MainActor` 隔离，不改变其 case、存储值与解码行为。
- **R5** 不切换 Swift 语言模式，不修改项目构建设置。
- **R6** 同类卫生修复：`CullSessionTests.swift`、`SortOrderTests.swift` 中的 `reconcile` 调用显式传入 `prunesMissingMarks: true`（这些用例均为完整列表场景），断言不变。
- **R7** 本机为 Windows，无法编译或运行测试；仅做静态自查，并在报告注明「未编译、未验证」。

## Acceptance Criteria

- [ ] **AC1** `grep -n "adoptRestored(" QuickCullTests/CullSessionRestoreTests.swift` 的每一处调用块内都有显式 `prunesSavedMarks:`；为 `false` 的仍是有限访问相关用例，其余为 `true`。
- [ ] **AC2** `anEmptyListDoesNotEraseSavedMarks` 传入 `prunesSavedMarks: true`，证明保护来自「空列表但仍有标记」守卫，而不是有限访问分支；`anEmptyListWithNothingToRestoreStillWritesBack` 传 `true`，写回复原路径仍被覆盖。
- [ ] **AC3** `PhotoCleanupViewModel.startObservingLibrary` 与 `VideoCleanupViewModel.startObservingLibrary` 在创建 `Task` 之前完成 `guard let self`，`Task { @MainActor in ... }` 内不再捕获 weak `self` 变量。
- [ ] **AC4** `CullDecision` 声明为 `nonisolated`，case 仍为 `undecided` / `keep` / `delete`，`storageValue` 与 `init?(storageValue:)` 逻辑未变。
- [ ] **AC5** `CullSessionTests.swift`、`SortOrderTests.swift` 中所有 `reconcile(` 调用显式传入 `prunesMissingMarks: true`。
- [ ] **AC6** 未修改任何测试断言、未修改 `PhotoCleanupView.swift` / `VideoCleanupView.swift` / `GestureHintUITests.swift` / `GestureHintOverlay.swift` / `UITestSupport.swift` / `QuickCullApp.swift` / `project.pbxproj` / 规范文件 / 其它任务目录。

## Out of Scope

- 不切换 `SWIFT_VERSION`、不开启 Swift 6 语言模式、不改工程配置。
- 不处理 `ScopeCatalog.startObservingLibrary`（不在允许修改的文件范围内；其回调当前未出现在警告清单中）。
- 不处理 `PHChange` 非 Sendable 的潜在 Swift 6 错误（journal 已记录为切到 Swift 6 模式后的问题）。
- 不改动收藏任务留下的生产逻辑与测试用例。

## Notes

- 轻量任务，保持 PRD-only。
- 本机无 Xcode / 模拟器，所有改动均为静态编写与自查，未编译、未运行。

## 实现记录

- `QuickCull/Models/CullDecision.swift`：类型声明改为 `nonisolated enum CullDecision: Equatable, Hashable`。该类型是纯值类型、无 actor 状态；去掉默认 `MainActor` 隔离后，合成的 `Equatable`/`Hashable` 一致性不再被推断为主线程隔离，`#expect` 中所有决策比较（当前 56 处，覆盖任务描述中的 34 条警告）不再依赖主线程上下文。case 与存储值/解码逻辑未改。
- `QuickCull/Features/PhotoCleanup/PhotoCleanupViewModel.swift` 中的 `FavoriteFailure`（收藏任务新增）同属纯值 `Equatable` 且在 `PhotoCleanupViewModelTests` 的 `#expect` 中被比较，预判会产生同类的 main actor 隔离一致性警告，一并标记为 `nonisolated enum FavoriteFailure: Equatable`。
- `QuickCull/Features/PhotoCleanup/PhotoCleanupViewModel.swift`、`QuickCull/Features/VideoCleanup/VideoCleanupViewModel.swift`：`startObservingLibrary` 中外层 `@Sendable` 闭包先 `guard let self else { return }`，再启动 `Task { @MainActor in ... }`。内层闭包捕获的是不可变的强引用常量而非 weak 变量；回调触发时若视图模型已释放则提前返回（与原先在 Task 内判空等价），任务执行期间会短期持有视图模型（观察者本就由视图模型持有并在 deinit 注销）。
- `QuickCullTests/CullSessionRestoreTests.swift`：补齐 5 处缺失的 `prunesSavedMarks`，全部为 `true`，并各加一行注释说明为何是完整列表；4 处有限访问用例保留 `false`，`aCompleteListStillPrunesAndPersists` 保留 `true`。
- `QuickCullTests/CullSessionTests.swift`（7 处）与 `QuickCullTests/SortOrderTests.swift`（3 处）：`reconcile` 调用补显式 `prunesMissingMarks: true`，并在 `MARK` 注释中说明原因；断言与用例语义不变。
