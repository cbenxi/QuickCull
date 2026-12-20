# Implement：清理会话进度跨启动持久化

先读 [prd.md](prd.md) 和 [design.md](design.md)。

## 约束

- 在 worktree `session-persistence-a5c4ef` 的分支 `claude/session-persistence-a5c4ef` 上工作。不切分支，不动主 checkout。
- 分支已快进到 `feature/library-change-refresh`（3689697），`PhotoLibraryObserver`、`CullSession.reconcile/applyLibraryChange`、`TagStore` 持久化都在。
- 不动 `TagStore` 和标签的 `UserDefaults` 存储（PRD R22）。
- 不实现排序切换的 UI（PRD Out of Scope），只让数据结构和 `positionAnchors` / `moveToFirstSurviving` 支持它。
- 不碰 `PRODUCT_REQUIREMENTS.md` 第 16 节第 4 条以外的条目。
- 项目用 Xcode 文件系统同步目录，新 `.swift` 文件自动入 target，不改 `project.pbxproj`。
- 注释用英文，UI 文案用中文。

## 步骤

### A. 数据模型（无依赖，可先全部写完）

- [x] A1. 新建 `QuickCull/Models/CullScope.swift`：`CullScope`（`Kind` / `title` / `albumIdentifier` + 三个工厂方法）和 `CullSortOrder`（`sortDescriptors`、`default`）。design §2.1、§2.2。
- [x] A2. `QuickCull/Models/CullDecision.swift`：加 `storageValue` 和 `init?(storageValue:)`，注释写明"解码忽略不认识的值，以便将来移除 `.favorited`"。design §2.3。
- [x] A3. 新建 `QuickCull/Models/CullProgress.swift`：`CullSessionKind`、`CullProgressRecord`、`CullProgressFile`（含 `currentVersion` 和 `subscript(kind:)`）。design §2.4。

### B. 持久化层

- [x] B1. 新建 `QuickCull/Services/CullProgressStore.swift`：`CullProgressStoring` 协议、`InMemoryCullProgressStore`、`FileCullProgressStore`（Application Support / QuickCull / cull-progress.json，`init?`，`.atomic` 写，写后设 `isExcludedFromBackup`）。design §3.1。
- [x] B2. 同文件加 `CullProgressDecoding.decode(_:)` 和内部的 `AnyCodableValue`：先验版本号，再按段单独解码，坏的一段跳过。design §3.2。
- [x] B3. 新建 `QuickCullTests/CullProgressStoreTests.swift`（Swift Testing，风格参照 `TagStoreTests`）：
  - 存取往返（AC1）。
  - 版本号不认识 → nil（AC5）。
  - 非 JSON 内容 → nil（AC5）。
  - 缺 `version` → nil（AC5）。
  - 一段损坏、另一段完好 → 完好的那段恢复（AC5、AC6）。
  - `marks` 含不认识的标记值 → 该条跳过，同段其余正常。
  - `FileCullProgressStore` 用独立临时文件名，测试结束删除；取不到目录时的 `init?` 不便构造，不测。

### C. `CullSession`

- [x] C1. `scopeTitle` 存储属性改为 `scope: CullScope?` + `sortOrder: CullSortOrder`，`scopeTitle` 变成 `scope?.title` 的计算属性。design §4.1。
- [x] C2. `applyScope` 改签名为 `applyScope(_:scope:sortOrder:)`，末尾调 `saveProgress()`。
- [x] C3. `init` 新增 `kind: CullSessionKind = .photos` 和 `progressStore: CullProgressStoring? = nil`，存为 `@ObservationIgnored`。
- [x] C4. 加 `positionAnchors(limit:)` 和 `moveToFirstSurviving(of:)`。design §4.3。注释里写明排序切换将复用它们。
- [x] C5. 加 `restore(marks:positionAnchors:)`：按 `allIdentifiers` 对账、跳过不认识的标记值、清空 `undoStack`、定位。design §4.2。
- [x] C6. 加 `saveProgress()`（合并到本轮事件循环末尾）和 `writeProgress()`（读 → 改本段 → 写）。design §4.4。
- [x] C7. 加 `adoptRestored(_:)`：设 `assets` / `scope` / `sortOrder` → `restore(...)` → `writeProgress()`（直接写，不走合并）。design §5.3。
- [x] C8. 在 `setDecision`、`undo`、`reset`、`removeDeletedAssets`、`reconcile`、`moveToIndex`、`advanceToNextUndecided` 末尾调 `saveProgress()`。
      注意 `applyScope` 调用了 `reset()`，确认不会因此多写一次空范围记录（`writeProgress` 在 `scope == nil` 时直接返回，`reset` 不清 `scope`，所以这里是一次合并后的写，没问题——实现时复核）。
- [x] C9. 跑 `Scripts/run-tests.sh -only-testing:QuickCullTests`，修复 `ScopeSwitchTests` 里 `applyScope(..., title:)` 的两处调用和 `scopeTitle` 断言。

### D. 范围重建与接线

- [x] D1. `QuickCull/Services/PhotoLibraryService.swift`：三个 fetch 方法各加 `sortOrder: CullSortOrder = .default`，用 `sortOrder.sortDescriptors`。默认值等于现有行为。
- [x] D2. 新建 `QuickCull/Services/CullProgressRestorer.swift`：`restore(_:kind:)` 和 `Outcome`，相册取不到时退回该页默认范围并丢弃标记。design §5.2。
- [x] D3. `ScopeSelectionSheet.swift`：`onSelect` 回调改为 `(PHFetchResult<PHAsset>, CullScope)`，三个按钮分别传 `.allPhotos()` / `.allVideos()` / `.album(identifier:title:)`。
- [x] D4. `ScopeSwitchModifier.swift`：`onApply` 和 `PendingScope` 跟着改成 `CullScope`。
- [x] D5. 两个 ViewModel：`init` 加 `progressStore: CullProgressStoring? = nil`；`applyScope` 签名跟着改；`loadPhotos` / `loadVideos` 改为走 `CullProgressRestorer` + `session.adoptRestored(...)`。design §5.3。
- [x] D6. `QuickCullApp.swift`：加 `inMemoryProgressArgument`、`makeProgressStore()`、共享 store 的 `@State`，照片会话用 `CullSession(kind: .photos, progressStore:)` 构造，store 传给 `ContentView`。design §5.1。
- [x] D7. `ContentView.swift`：新增 `let progressStore: CullProgressStoring`，`videoSession` 用它和 `kind: .videos` 构造（`@State` 需要在 `init` 里用 `_videoSession = State(initialValue:)`），store 传给两个 ViewModel 所在的 View。
- [x] D8. 跑 `Scripts/run-tests.sh -only-testing:QuickCullTests`，确认编译通过、单测全绿。

### E. 恢复与对账的测试

- [x] E1. 新建 `QuickCullTests/CullSessionRestoreTests.swift`：
  - 往返：存标记 + 位置 + 范围 + 排序，读回一致（AC1、AC9）。
  - 撤销历史不跨启动：保存时有 undo 记录，`restore` 后 `canUndo == false`（AC2、PRD R3）。
  - 冷启动对账：50 项标记中 20 项的标识符不在 `fixedIdentifiers` 里 → 只剩 30 项（AC3、PRD R12）。
  - 位置恢复：锚点第一项存在 → 落在它身上；第一项已删 → 落到后一个锚点；全部已删 → 落到 0（AC4、PRD R13）。
  - 不认识的标记值被跳过，不影响同段其余标记。
  - `positionAnchors` 的顺序：当前 → 其后 → 其前。
  - 对账后 store 里的记录已更新，失效条目不在了（AC7、PRD R16）。
  - 用 `CullSession(fixedIdentifiers:kind:progressStore:)` + `InMemoryCullProgressStore`，完全不碰 PhotoKit 和文件系统。
- [x] E2. 新建或扩展测试覆盖照片段与视频段互不干扰（AC6）：同一个 `InMemoryCullProgressStore` 上建两个 `CullSession`（`.photos` / `.videos`），各自写标记，互不覆盖。
- [x] E3. `CullProgressRestorer` 的相册兜底（AC8）：`PHAssetCollection.fetchAssetCollections` 需要真机/模拟器照片库，用一个必然不存在的 `localIdentifier`（如 `"nonexistent-album"`）验证退回默认范围且 marks 为空。参照 `ScopeSwitchTests` 里直接调 PhotoKit 的做法。

### F. UI 测试

- [x] F1. `QuickCullUITests/UITestSupport.swift`：`launchQuickCull()` 的 `launchArguments` 加 `"-UITestInMemoryProgress"`，注释注明必须与 `QuickCullApp.inMemoryProgressArgument` 一致（照搬标签那条注释的写法）。
- [x] F2. 跑完整的 `Scripts/run-tests.sh`，确认 18 项 UI 测试无回归（AC10）。
      **已完成（2026-12-20，独占环境）**：当初挂起是因为多 worktree 并发下模拟器不稳定，
      失败项每次不同。后续三个任务（scope-sheet-redesign / free-quota-display /
      onboarding-gesture-permission）期间在机器独占下跑了多轮全量，均 `TEST SUCCEEDED`，
      最后一轮为 227 项单测 + 38 项 UI 测试全绿、0 失败。UI 测试数已从 18 增至 38，
      涵盖本任务修复后的 limited 访问与 scenePhase flush 路径。

### G. 文档

- [x] G1. `PRODUCT_REQUIREMENTS.md` 第 16 节第 4 条改为：
      `4. 已解决：清理会话中途退出后恢复操作进度。删除标记、保留标记、当前浏览位置、当前清理范围、当前排序方式持久化到本机沙盒，每次标记改动即写入，冷启动时与照片库对账后恢复；撤销历史不跨启动，重新启动后撤销不可用。`
      只改这一条，其余条目一字不动（开发者在主会话另有编辑）。
- [x] G2. PRD 第 14.2 节「保证清理状态和撤销历史的一致性」的补充说明，由主会话处理（会补「撤销历史仅在单次运行内保持一致，不跨启动恢复」）。本会话不动。

## 验证命令

```bash
Scripts/run-tests.sh -only-testing:QuickCullTests   # 迭代时用，快
Scripts/run-tests.sh                                 # 交付前跑全量（单测 + UI 测试）
```

通过标准：原有 92 项单测 + 18 项 UI 测试全绿，加上本任务新增的测试。

## 静态检查

- [x] S1. `grep -rn "scopeTitle" QuickCull/`：只剩计算属性定义和两个 View 的读取，没有写入。
- [x] S2. `grep -rn "UserDefaults" QuickCull/`：只有 `TagStore`，持久化层没有误用。
- [x] S3. `grep -rn "undoStack" QuickCull/Models/CullSession.swift`：`restore` 里清空，没有任何地方从文件恢复它。
- [x] S4. `grep -rn "inMemoryProgressArgument\|UITestInMemoryProgress" QuickCull/ QuickCullUITests/`：App 侧和 UI 测试侧字符串一致。
- [x] S5. `git diff PRODUCT_REQUIREMENTS.md`：只有第 16 节第 4 条一行变化。
- [x] S6. 派发 `trellis-check` 复查。
      **已完成（2026-12-20）**：复查对 `9c761d2^..02bd4ba` 四个提交加上后续 `aa19b39` 的影响做了审查，
      报 1 个 Medium、5 个 Low、1 个 Nit。全部处理如下。

      **Medium（真 bug，已修）**：limited 访问下运行中收窄选择会销毁标记。
      冷启动路径 `adoptRestored` 有 `prunesSavedMarks` 守卫，把看不见的标记存进 `withheldMarks`；
      但 `reconcile` 没有守卫，无条件把「不在列表里」当成「已删除」，过滤后写盘。
      可达路径确凿：`SettingsView` 有「管理可访问的照片」按钮直接调系统选择器，
      用户收窄选择后 PhotoKit 发变更 → `applyLibraryChange` → `reconcile` → 标记被删并落盘，
      重新放宽也回不来。违反 PRD 16.4 的 limited 例外（R12a）。
      02bd4ba 当初修的是冷启动路径，漏了这条。
      修法：`reconcile` 加 `prunesMissingMarks` 参数（默认 `libraryListingIsComplete()`），
      为假时把要过滤掉的标记移入 `withheldMarks`。该参数同时作为测试接缝，
      使新测试不依赖模拟器的实时授权状态。
      **反向验证**：临时撤掉修复后 `narrowingTheSelectionMidRunKeepsTheMarksItHides` 立即失败
      （标记变 nil），而 `aPhotoLeavingACompleteListLosesItsMark` 仍通过——
      确认测试钉住的是 bug 本身而非代码形状。

      **Low 已修 4 项**：
      - `reset()` 清空 `withheldMarks`。原先确认过的「清空全部标记」会留下隐藏标记，
        且 `writeProgress` 总按当前作用域归档，会把相册的隐藏标记改挂到新作用域上。
        R19 是用户明确确认的动作，应当胜出。
      - `removeDeletedAssets` 同步清掉 `withheldMarks`，避免确认已删除的条目一直被重写进文件。
      - `CullProgressRecord` 改为手写 `init(from:)`，`sortOrder` 宽松解码。
        原先一个未知排序值会让整页记录解码失败、丢掉全部标记——
        为一个只决定展示顺序的字段付这个代价不划算。
        相应把 `unknownSortOrderMakesTheRecordUnusable` 改写为
        `unknownSortOrderKeepsTheRestOfTheRecord`。
      - `CullProgressRestorer` 补注释，说明它为何是唯一不套用 limited 规则的地方
        （安全的：后续 `adoptRestored` 以 `prunesSavedMarks: false` 运行并跳过写回，
        相册记录原样留在文件里）。

      **Nit 已修**：`flushCancelsTheQueuedWrite` 改名为 `flushLeavesLaterChangesWritingNormally`。
      那个 Task 并未被取消，只是重复写一次（幂等、无害），旧名字承诺了代码没做到的保证。

      **未修 1 项（已知）**：12 处 `adoptRestored` 调用中有 7 处未显式传 `prunesSavedMarks`，
      依赖测试宿主的实时 PhotoKit 授权状态。若模拟器处于 limited，这些用例会静默改变行为。
      属实，但这是更大范围的测试卫生整顿，不在本次复查范围内。

      验证：231 项单测 + 38 项 UI 测试全绿、0 失败（新增 4 项单测）。

## 回滚点

- **A + B 完成**：纯新增文件，没有任何现有代码调用它们。单测可独立跑。此时回滚只需删新文件。
- **C 完成**：`CullSession` 能存能恢复，但没人注入 store（`progressStore` 默认 nil），运行时行为与现在完全一致。
- **D 完成**：功能接通，持久化生效。这是第一个行为会变的节点，也是最可能需要在 Mac 上实机验证的节点。
- **E + F 完成**：测试齐备。
- 整体回滚：本任务在自己的分支上单独提交，`git revert` 即可。

## 交付报告必须包含

- 改动文件列表。
- `Scripts/run-tests.sh` 的完整结果（单测数、UI 测试数、是否全绿）。
- PRD AC11–AC15 这五项需要在设备或模拟器上人工验证的清单，以及是否已验证。
- `PRODUCT_REQUIREMENTS.md` 的改动内容。
