# 清理范围 Sheet 重构：排序切换、年份筛选与四段列表

## Goal

把清理范围 Sheet 从「媒体类型 + 相册」两段的简陋列表，重构为 PRD 第 16 节第 9 条敲定的「顶部排序控件 + 四段列表」结构，一并落地第 2 条的排序切换和第 7 条的年份快捷筛选。

这三条 PRD 需求合为一个任务，因为它们在同一块 UI 上、共享同一次资产遍历：排序控件在 Sheet 顶部（第 2 条），年份项是列表的第二段（第 7 条），年份张数与相册张数来自同一次统计（第 7、9 条的共同实现约束）。拆开做会让同一个文件被改三遍，且统计逻辑无处安放。

## Background（已核实）

### 当前实现

[`ScopeSelectionSheet`](../../../QuickCull/Features/ScopeSelection/ScopeSelectionSheet.swift)（74 行）：

- 只有两段：「媒体类型」（所有照片 / 所有视频）和「相册」。
- 相册段直接渲染 `photoLibraryService.albums`，用户相册与系统智能相册混在一起。
- 没有张数、没有排序控件、没有年份。
- `@State private var selectedScope: ScopeType` 在每个按钮里赋值后立刻 `dismiss()`，**从未被渲染**——用户无从得知当前处在哪个范围。这是 PRD 第 9 条点名的缺陷。
- `.onAppear { photoLibraryService.fetchAlbums() }`，每次打开都重新抓取。

[`PhotoLibraryService`](../../../QuickCull/Services/PhotoLibraryService.swift)（60 行）：

- `fetchAlbums()` 把 `.album`（用户相册）和 `.smartAlbum`（系统相册）顺序追加进同一个 `albums: [PHAssetCollection]` 数组，调用方无法区分。
- 不过滤空相册、「最近删除」、「已隐藏」。
- 无任何缓存，无照片库变化失效机制。
- 三个 fetch 方法都已接受 `sortOrder: CullSortOrder = .default`（12-19-session-persistence 任务预留）。

### 已经就位的基础设施

12-19-session-persistence 任务已经铺好排序切换所需的数据层，本任务只补 UI：

- [`CullSortOrder`](../../../QuickCull/Models/CullScope.swift)：`.newestFirst` / `.oldestFirst`，`sortDescriptors` 已实现，已随进度持久化。
- [`CullSession.positionAnchors(limit:)`](../../../QuickCull/Models/CullSession.swift) 和 `moveToFirstSurviving(of:)`：按标识符重新定位当前位置，注释里明确写着「排序切换将复用它们」。
- [`CullScope`](../../../QuickCull/Models/CullScope.swift)：`.allPhotos` / `.allVideos` / `.album` 三种 Kind，可跨启动重建。**年份范围是新增的第四种 Kind，需要扩展此枚举及其持久化。**
- [`PhotoLibraryObserver`](../../../QuickCull/Services/PhotoLibraryObserver.swift)：照片库变化回调，可用于让统计缓存失效。
- [`ScopeSwitchModifier`](../../../QuickCull/Features/ScopeSelection/ScopeSwitchModifier.swift)：Sheet 呈现 + 有标记时的确认弹窗。排序切换**不**走这条确认路径。

### 两个调用点

照片页 [`PhotoCleanupView:118`](../../../QuickCull/Features/PhotoCleanup/PhotoCleanupView.swift) 和视频页 [`VideoCleanupView:81`](../../../QuickCull/Features/VideoCleanup/VideoCleanupView.swift) 都通过 `.scopeSwitch(...)` 修饰符呈现同一个 Sheet，视频页传 `videoOnly: true`。

## Requirements

### 排序（PRD 第 16 节第 2 条）

- **R1** Sheet 顶部放「最新优先 / 最旧优先」分段控件，固定在列表之上，不作为列表项。
- **R2** 默认「最新优先」（按 `creationDate` 倒序），与系统照片 App 一致。
- **R3** 切换排序**不清空任何标记**，**不弹确认框**。标记按照片标识符存储，与顺序无关。
- **R4** 切换排序后，当前浏览位置按当前照片的标识符在新顺序中重新定位（复用 `positionAnchors` / `moveToFirstSurviving`）。
- **R5** 排序方式随清理进度持久化，跨启动恢复（数据层已就绪，确认接通即可）。
- **R6** 不提供按文件大小或随机排序。

### 年份（PRD 第 16 节第 7 条）

- **R7** 列表中列出当前页媒体类型下**实际存在照片的年份及张数**，形如「2025 年（3,891 张）」，点击即选中该年份范围。
- **R8** 年份按倒序排列（新年份在前），与默认排序方向一致。
- **R9** 不做起止日期范围选择器。
- **R10** 年份统计**遍历一次**当前页的全部资产按 `creationDate` 归类，**不可逐年份发起 fetch**。
- **R11** 没有 `creationDate` 的照片**不单列分组**，但必须保证其在「所有照片」范围内仍然可见。
- **R12** 视频页的年份统计**只计视频**，不得出现年份显示数千张、进入后只有十余个视频的情况。
- **R13** 年份范围需能跨启动重建（扩展 `CullScope`）。

### 列表结构（PRD 第 16 节第 9 条）

- **R14** 列表四组，顺序固定为：媒体类型 → 年份 → 我的相册 → 系统相册。
- **R15** 用户自建相册（`.album`）与系统智能相册（`.smartAlbum`）**必须分成两组**，不得混排。
- **R16** 系统相册组**默认折叠**，点击展开。
- **R17** 过滤掉「最近删除」、「已隐藏」、以及任何**空相册**。
- **R18** 每行显示资产张数，形如「所有照片（12,847）」「旅行（234）」。
- **R19** 当前选中范围**打勾标识**，Sheet 打开时**滚动定位到该行**。
- **R20** 相册列表与张数统计需**缓存**，不得每次打开 Sheet 重新抓取；照片库变化时失效（复用 `PhotoLibraryObserver`）。

### 兼容性

- **R21** 不改标签、不改待删除 Sheet、不改清理页的滑动手势。
- **R22** 现有的「切换范围会清空标记」确认流程保持不变（`ScopeSwitchPolicy`），**仅适用于范围切换，不适用于排序切换**。
- **R23** 已有的 160 项单测与 18 项 UI 测试不得回归。

## Acceptance Criteria

### 排序

- **AC1** Sheet 顶部存在分段控件，两档可切换，当前档位高亮。
- **AC2** 以「最新优先」进入，切到「最旧优先」后，列表第一项的 `creationDate` 早于切换前的第一项。
- **AC3** 标记 3 张后切换排序，`markCount` 仍为 3，且无确认弹窗出现。
- **AC4** 切换排序前当前照片为 X，切换后当前照片仍为 X（X 在新顺序中仍存在时）。
- **AC5** 切换排序后冷启动，恢复的排序方式与切换后一致。

### 年份

- **AC6** 照片页年份段列出的年份集合，等于照片库中全部**照片**的 `creationDate` 年份去重集合；每个年份的张数等于该年份的照片数。
- **AC7** 视频页年份段的张数只计视频。
- **AC8** 统计全程只遍历一次资产：`YearStatistics` 的实现中不存在按年份的 `PHAsset.fetchAssets` 调用（静态检查）。
- **AC9** 无 `creationDate` 的资产不产生年份分组，但仍计入「所有照片」的张数。
- **AC10** 选中某年份后，会话的资产数等于该年份行显示的张数。
- **AC11** 选中年份范围后冷启动，该范围被正确重建。

### 列表

- **AC12** 四段顺序为媒体类型、年份、我的相册、系统相册；相册为空时该段不出现。
- **AC13** 系统相册段首次渲染为折叠态，点击后展开。
- **AC14** 「最近删除」「已隐藏」及空相册不出现在任何一段中。
- **AC15** 每一个可选行都带张数。
- **AC16** 打开 Sheet 时当前范围所在行带勾选标识，且该行可见（已滚动定位）。
- **AC17** 连续打开 Sheet 两次，第二次不触发新的相册抓取与年份统计（缓存生效）。
- **AC18** 照片库发生变化后再打开 Sheet，张数已更新（缓存失效生效）。

### 回归

- **AC19** `Scripts/run-tests.sh` 全量通过，含本任务新增测试。

## Out of Scope

- 不做按文件大小、随机排序（PRD 第 2 条明确排除）。
- 不做起止日期范围选择器（PRD 第 7 条明确排除）。
- 不做按标签筛选（PRD 第 5 条暂缓）。
- 不做免费额度显示（PRD 第 8 条，另有任务 `12-20-free-quota-display`）。
- 不做首启手势浮层与权限时机调整（PRD 第 1 条，另有任务 `12-20-onboarding-gesture-permission`）。
- 不动 `TagStore`、待删除 Sheet、滑动手势。

## 为什么是复杂任务

本任务新增一种 `CullScope.Kind`（影响已持久化的存储格式）、新增一个带缓存与失效的统计服务、重构一个被两个页面共用的 Sheet、并接通一条贯穿 ViewModel → Session → 持久化的排序切换链路。需要 `design.md` 明确存储格式的兼容策略与缓存的失效边界，需要 `implement.md` 排出可回滚的步骤顺序。
