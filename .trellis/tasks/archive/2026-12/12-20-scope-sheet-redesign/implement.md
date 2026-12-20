# Implement：清理范围 Sheet 重构

先读 [prd.md](prd.md) 和 [design.md](design.md)。

## 约束

- 在当前分支 `feature/library-change-refresh` 上工作（本任务不开 worktree，三个任务串行做）。
- 不动 `TagStore`、待删除 Sheet、滑动手势（PRD R21）。
- 不碰 `PRODUCT_REQUIREMENTS.md` 第 16 节第 2、7、9 条以外的条目。
- Xcode 文件系统同步目录，新 `.swift` 自动入 target，不改 `project.pbxproj`。
- 注释用英文，UI 文案用中文。
- `accessibilityIdentifier` 不加在含交互子元素的容器上（spec/frontend/component-guidelines.md）。
- 跑测试用 `DEVICE_NAME` 隔离（spec/frontend/quality-guidelines.md）；本任务串行做，可用默认设备，但确认没有其他 worktree 在跑。

## 步骤

### A. 数据模型（纯新增，无依赖）

- [x] A1. `QuickCull/Models/CullScope.swift`：`Kind` 加 `case year`，结构体加 `var year: Int?`，加工厂方法 `static func year(_:)`。注释写明老进度文件无此键解为 nil、`kind` 不可能是 `.year`，故无需迁移。design §1.1。
- [x] A2. `QuickCullTests` 里补 `CullScope` 的 `.year` 编解码往返测试（可并入 `CullProgressStoreTests` 或新建）。

### B. PhotoLibraryService

- [x] B1. `albums` 拆为 `userAlbums` / `systemAlbums`，`fetchAlbums()` 分别填充并过滤 `.smartAlbumRecentlyDeleted` / `.smartAlbumAllHidden`。空相册不在此过滤。design §2.1。
- [x] B2. 新增 `fetchAssets(inYear:mediaType:sortOrder:)`：`Calendar.current` 算年份边界，`NSCompoundPredicate` 合并媒体类型与日期区间。design §1.2。
- [x] B3. `grep -rn "\.albums" QuickCull/ QuickCullTests/`，改掉全部调用点。

### C. ScopeCatalog

- [x] C1. 新建 `QuickCull/Services/ScopeCatalog.swift`：`ScopeCatalog`、`YearBucket`、`AlbumEntry` 三个结构体，以及静态方法 `yearBuckets(of:calendar:)`。用 `enumerateObjects`，跳过无 `creationDate` 的资产，年份倒序。design §3.1、§3.2。
- [x] C2. 同文件加 `ScopeCatalogStore`（`@Observable`）：`photos` / `videos` 两段缓存、`catalog(for:service:)`、`invalidate()`，内部持有 `PhotoLibraryObserver` 在变化时整体失效。相册张数用 `fetchAssets(in:mediaType:)` 的 `count`，`count == 0` 的丢弃。照片页传 `.image`，视频页传 `.video`。design §3.3、§3.4。
- [x] C3. 新建 `QuickCullTests/ScopeCatalogTests.swift`：
  - `yearBuckets` 返回倒序（AC6 的顺序部分、R8）。
  - 张数之和 ≤ 资产总数（AC9：无 `creationDate` 的不入桶）。
  - 空的 `PHFetchResult` → 空数组。
  - 相册过滤 `isExcluded` 对两个 subtype 为 true、普通相册为 false（AC14）。
  - 不断言具体年份值——模拟器种子照片的日期不受控。

### D. CullSession 与范围重建

- [x] D1. `CullProgressRestorer`：把 `restore(_:kind:)` 里「由 `CullScope` 重建 `PHFetchResult`」的 switch 提取为 `fetchResult(for:kind:sortOrder:)`，补 `.year` 分支（`year` 缺失或相册不存在返回 `nil`），`restore` 改为调用它。design §1.3、§4.3。
- [x] D2. `CullSession`：新增 `applySortOrder(_:assets:)`——设 `sortOrder`，有 assets 则 `replaceAssets(with:)`，否则 `saveProgress()`。**不得调用 `reset()`**。注释写明标记为何全部存活、undo 的 index 为何必须重映射。design §4.1。
- [x] D3. 新建或扩展测试：
  - `applySortOrder` 不清标记、不清 undo、`sortOrder` 已变（AC3）。
  - `reconcile(previous:current:)` 在「同一批标识符、顺序反转」下：`decisions` 全存活、当前照片标识符不变（AC4）。
  - `CullProgressRestorer.fetchResult` 的 `.year` 缺 `year` → nil；相册不存在 → nil。
- [x] D4. 跑 `Scripts/run-tests.sh -only-testing:QuickCullTests`，确认编译通过、单测全绿。**此处是回滚点 1 和 2**：UI 尚未改动，运行时行为与改前一致。

### E. Sheet 重构

- [x] E1. `ScopeSelectionSheet`：按 design §5.1 换参数（`catalogStore`、`sessionKind` 取代 `videoOnly`、`currentScope`、`currentSortOrder`、两个回调）。删掉从未渲染的 `@State selectedScope`。
- [x] E2. 顶部 `Picker(.segmented)`，放在 `List` 之外、`NavigationStack` 之内。点击立即调 `onSelectSortOrder`，**不 dismiss**。标识符 `scope.sort.newestFirst` / `scope.sort.oldestFirst`。design §5.2、§4.2。
- [x] E3. 四段 `List`：媒体类型 → 年份 → 我的相册 → 系统相册。每段为空则不渲染。每行带张数。design §5.2、R14、R18。
- [x] E4. 系统相册段 `DisclosureGroup` 或自定义折叠，`@State isSystemAlbumsExpanded`，初值为「当前范围是否落在系统相册里」。标识符 `scope.systemAlbums.toggle`。design §5.3、R16。
- [x] E5. `RowID` 枚举 + `rowID(of:)`，每行 `.id(rowID)`，选中行加 `checkmark`，`ScrollViewReader` 在 `.onAppear` 里 `scrollTo(anchor: .center)`。design §5.3、R19。
- [x] E6. 复核无障碍标识没有加在含按钮的容器上（spec 教训）。

### F. 接线

- [x] F1. `ScopeSwitchModifier`：透传 `catalogStore` / `sessionKind` / `currentScope` / `currentSortOrder`，新增 `onSortOrder` 回调直接调用（不进 `pendingScope`、不走确认）。`.scopeSwitch` 的 `View` 扩展签名跟着改。design §4.2、§6。
- [x] F2. 两个 ViewModel：新增 `applySortOrder(_:)`（design §4.3 的实现）；`applyScope` 的 `sortOrder: .default` 改为 `session.sortOrder`，并删掉那条「当排序切换到来时…」的过时注释。design §4.4。
- [x] F3. `QuickCullApp.swift`：新建 `@State catalogStore = ScopeCatalogStore()`，传给 `ContentView`。
- [x] F4. `ContentView.swift`：新增 `catalogStore` 参数，传给两个页面。
- [x] F5. `PhotoCleanupView` / `VideoCleanupView`：`.scopeSwitch(...)` 补新参数与 `onSortOrder`。
- [x] F6. Sheet 构造 fetch 结果时用 `currentSortOrder`，不是 `.default`（否则选完范围排序被悄悄重置）。
- [x] F7. 跑 `Scripts/run-tests.sh -only-testing:QuickCullTests`，确认编译通过、单测全绿。**此处是回滚点 3。**

### G. UI 测试

- [x] G1. 新增 2 项 UI 测试（design §7.2）：
  - 打开 Sheet → 排序分段控件存在、可切到「最旧优先」→ Sheet 仍在。
  - 打开 Sheet → 当前范围行带勾选标识。
  - 放在新文件 `QuickCullUITests/ScopeSheetUITests.swift`。
- [x] G2. 不为年份段、相册段的具体内容写 UI 测试——依赖模拟器照片库构成，断言不稳。

### H. 文档

- [x] H1. `PRODUCT_REQUIREMENTS.md` 第 16 节第 2、7、9 条各加「（已实现）」标注，不改条目正文。其余条目一字不动。
- [x] H2. 如有新的可复用教训，按 `trellis-update-spec` 写入 `.trellis/spec/frontend/`。

## 验证命令

```bash
Scripts/run-tests.sh -only-testing:QuickCullTests   # 迭代时用，快
Scripts/run-tests.sh                                 # 交付前跑全量
```

通过标准：现有 160 项单测 + 18 项 UI 测试全绿，加上本任务新增的测试。

## 静态检查

- [x] S1. `grep -rn "fetchAssets" QuickCull/Services/ScopeCatalog.swift`：年份统计里**没有**按年份的 fetch，只有相册张数的 fetch（AC8）。
- [x] S2. `grep -rn "videoOnly" QuickCull/`：已全部替换为 `sessionKind`。
- [x] S3. `grep -rn "sortOrder: .default" QuickCull/Features/`：两个 ViewModel 里已无硬编码。
- [x] S4. `grep -rn "selectedScope" QuickCull/`：无残留。
- [x] S5. `git diff PRODUCT_REQUIREMENTS.md`：只有第 16 节第 2、7、9 条的标注变化。
- [x] S6. 派发 `trellis-check` 复查。

## trellis-check findings 与处理

复查报告 7 条，5 条属实已修，1 条已修但属设计约束，1 条判定为误报。

| # | 内容 | 处理 |
|---|---|---|
| 1 | `scrollTo` 在 catalog 载入前跑，年份/相册/系统相册行尚不存在，静默无效（AC16 实际未达成） | **已修**。`load()` 移进 `List` 的 `onAppear`，滚动改为 `DispatchQueue.main.async` 推迟一轮 |
| 2 | `accessibilityIdentifier` 挂在 `DisclosureGroup` 上，违反既有 spec | **已修**。改挂在 `label:` 的 `Text` 上；补 UI 测试 `testSystemAlbumsExpandToReachableRows` 实际展开并断言行可达 |
| 3 | 分段控件标识符挂错位置（`Picker` 容器 / 内部 `Text`，都不是真正的 segment 控件） | **已修**。两处标识符都删掉，UI 测试按 label 定位，并在代码与测试里注明这是 segmented Picker 的固有约束而非偷懒 |
| 4 | 年份行文案缺「张」，与 R7 不符 | **已修**。`row` 加 `countSuffix` 参数，年份行传 `" 张"` |
| 5 | 打开着的 Sheet 持有 catalog 副本，store 失效它看不见 | **已修**。`ScopeCatalogStore` 加 `generation` 计数器，Sheet `onChange` 监听并重载 |
| 6 | `Task { @MainActor }` 跳转留下的失效竞态窗口 | **已修**。同 #5，`generation` 一并覆盖该窗口 |
| 7 | `fetchResult(for:kind:)` 对 `.allPhotos`/`.allVideos` 忽略 `kind`，建议归一 | **误报，不改**。这是有意行为：`CullProgressRestorerTests.swift:69` 的 `thePhotoPageCanRestoreAnAllVideosScope` 明确断言照片页可以持有 allVideos 范围，按建议「归一」会让该测试失败 |

复查后全量重跑：**202 单测 + 29 UI 测试**全绿。

## 人工验证清单（交付报告必须回答）

以下五项需在设备或模拟器上人工确认，**本次未执行**：

- AC17 缓存命中：连开两次 Sheet，第二次无可感知延迟。
- AC18 缓存失效：在系统照片 App 删一张后重开 Sheet，张数已更新。
- AC2 排序实际生效：切到「最旧优先」后第一张照片确为最旧。
- AC16 滚动定位：选中一个靠后的相册后重开 Sheet，该行可见且带勾。（finding #1 修复后尤其需要实机确认——
  自动化只覆盖到「所有照片」行，年份与相册行的滚动定位没有测试。）
- 大照片库下的 Sheet 呈现是否卡顿（design §3.4 的同步构建假设）。
