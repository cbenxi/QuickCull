# Journal - caobenxi (Part 1)

> AI development session journal
> Started: 2026-12-17

---



## Session 1: 视频页横屏与离开恢复竖屏
<!-- trellis-session: v=2 fp=625479eefd5fa0ab -->

**Date**: 2026-12-18
**Task**: 视频页横屏与离开恢复竖屏
**Branch**: `feature/library-change-refresh`

### Summary

新增 OrientationManager + AppDelegate 让方向设置生效，ContentView 按 Tab 切换掩码并立即转回竖屏，横屏沉浸布局，补单元测试与前端规范；未编译未验证

### Git Commits

| Hash | Message |
|------|---------|
| `e811068` | feat(video): 视频页支持横屏，离开后恢复竖屏 |

### Status

[OK] **Completed**

### Next Steps

- 在 Mac Xcode 中编译并验证 AC1–AC11


## Session 2: Mac 上验证 library-change-refresh 分支的 6 个提交
<!-- trellis-session: v=2 fp=c599c0e61beac341 -->

**Date**: 2026-12-19
**Task**: Mac 上验证 library-change-refresh 分支的 6 个提交
**Branch**: `feature/library-change-refresh`

### Summary

这 6 个提交都在 Windows 上写成，首次在 Mac 上编译和验证。结果：零编译错误，零需要的修复。

自动化测试：Scripts/run-tests.sh -only-testing:QuickCullTests 与全量各跑一轮，92 项单元测试 + 22 项 UI 测试全部通过。

编译警告 36 条，均标注 this is an error in the Swift 6 language mode，当前不影响构建，未改动：
- reference to captured var 'self' 2 条，位于 PhotoCleanupViewModel.swift:33 与 VideoCleanupViewModel.swift:32 的库变化回调（weak self 先被 @Sendable 闭包捕获，再被内层 Task 捕获）。
- main actor-isolated conformance of 'CullDecision' to 'Equatable' 34 条，全部在 swift-testing 的 #expect 宏展开里；成因是 -default-isolation=MainActor 让 CullDecision 的 Equatable 实现成为 MainActor 隔离，而比较发生在 nonisolated 上下文。
- 预期中的 PHChange Sendable 警告并未出现：PhotoLibraryObserver 将 handler 声明为 @Sendable (PHChange) -> Void，配合项目开启的 InferSendableFromCaptures，在 -swift-version 5 下未触发检查。PHChange 本身仍非 Sendable，切换到 Swift 6 语言模式后此处大概率变为真实错误。

模拟器手动验证（通过临时 XCUITest 驱动 QuickCull 与系统照片 App，验证后已全部删除）：
a. 照片库刷新：系统相册删 1 张后列表 14→13；被删照片的标记被清理，其余标记原样保留；撤销仍可用且计数正确递减。
b. 分享原始资源：照片写出 seed-2.heic 26284797 字节，与源文件 iMac Blue.heic 逐字节一致；视频写出 sample-video.mov 68941619 字节，同样一致。确认分享的是原始资源而非缩略图或低质量版本。iCloud 断网场景无法在模拟器验证（模拟器没有 iCloud 照片图库），需在真机补验。
c. 横屏：视频页旋转后窗口 874x402，切回照片页自动恢复 402x874。
d. 标签：加标签后杀进程重启，标签仍在且 UserDefaults plist 确认落盘；系统相册删除带标签的照片后，重启遍历全部幸存照片无残留，plist 中 tags.byIdentifier 键被整个移除（未残留空数组）；相册范围内将照片移出相册，列表 3→2 而 applyLibraryChange 返回空，标签完整保留。

调试教训：验证 d2 时一度误报标签清理失效。根因是测试脚本选错照片——库中有 5 张照片共享同一 creationDate，QuickCull 按时间倒序取首张，而系统照片 App 网格按正序排列，两种排序下的目标并非同一张。改用 creationDate 唯一的最老照片后 d2 与 d3 均正常。由此连带得出的 PhotoKit 对已删除资源仍按标识符返回结果的结论同样不成立，该次探测的照片根本未被删除。applyLibraryChange 的存活检查未被证伪。

另一条教训：在 @MainActor 隔离的测试套件中调用 PHPhotoLibrary.performChanges 会死锁，因为其完成回调同样需要主线程。去掉套件的 @MainActor 隔离、改用 async performChanges 并将 CullSession 调用显式 hop 到主actor后恢复正常。此外 PHAssetChangeRequest.deleteAssets 在模拟器上会弹系统确认框，单元测试无法应答，删除类验证应走 XCUITest 驱动系统照片 App。

### Git Commits

| Hash | Message |
|------|---------|
| `a640fb3` | 监听照片库变化，删除后同步清理列表 |
| `91ddfa3` | fix(share): 分享原始照片/视频资源，失败时弹窗提示 |
| `e811068` | feat(video): 视频页支持横屏，离开后恢复竖屏 |
| `5ac3750` | feat(tags): 标签持久化到本机，照片删除后清理对应标签 |

### Status

[OK] **Completed**

---

## Session 3: 待删除 Sheet 四处改进

**Date**: 2026-12-19
**Task**: `.trellis/tasks/12-19-delete-review-polish`
**Branch**: `claude/delete-review-polish-10329e`

### Summary

实现 PRD 第 16 节第 3 条敲定的四项改进，判定为轻量任务走 PRD-only（理由写在 prd.md 的「为什么是 PRD-only」一节）。

本 worktree 从 main 切出，先合并 feature/library-change-refresh 取得第 16 节第 3 条的需求原文——main 上该条仍是「待定」。

四项改动：
- 大图查看。覆盖层而非导航推入，网格保持挂载因而滚动位置不丢；走 requestFullImage，缩略图作加载期占位。大图上允许直接取消标记并自动退回网格——放大的目的就是做最终判断，看清后当场能行动才符合第 2.2 节「让纠错尽可能容易」。
- 删除反馈。新增 DeleteOutcome 枚举记录成功张数或失败，Sheet 内 alert 呈现，成功后关闭 Sheet、失败留在 Sheet 且标记完整保留。失败文案同时容纳「用户取消授权」与「系统未完成」，因为 SystemPhotoDeleter 返回 false 最常见的原因是用户在系统授权框点了取消，属正常路径而非错误。
- 底部 safeAreaInset 常驻「最近删除」说明，承担第 11 节告知义务。不跟在滚动内容末尾，否则在列表顶部按删除的用户根本看不见。
- 两个 CleanupView 的待删除入口按钮改为常驻、计数为 0 时置灰。

### 修正：UI 测试基线是 18 项，不是 22 项

Session 2 的记录与本次任务简报都写作「92 单元测试 + 22 项 UI 测试」。实际用 git ls-tree 在 main、feature/library-change-refresh、HEAD 三个 ref 上逐个文件枚举 func test，UI 测试均为 18 项（QuickCullUITests 7、TagUITests 5、ScopeSwitchUITests 3、PhotoPermissionUITests 1、UndoTagUITests 1、QuickCullUITestsLaunchTests 1）。单元测试 92 项无误。

本次交付后为 98 单元测试 + 21 项 UI 测试（新增 6 单测 + 3 UI 测试），全部通过。

### 调试教训一：accessibilityIdentifier 不能加在含交互子元素的容器上

大图覆盖层最初把 identifier 加在 ZStack 上，SwiftUI 因此将整个子树折叠为单个 accessibility 元素，内部的关闭与取消标记按钮在 UI 测试中报 No matches found for Descendants matching type Button。人手点击一切正常，只有 UI 测试能发现。改为挂在背景色层（Color.black）上，交互子元素恢复为独立元素。已写入 spec/frontend/component-guidelines.md。

### 调试教训二：多 worktree 并行时必须用 DEVICE_NAME 隔离模拟器

Scripts/run-tests.sh 默认对固定名字的 QuickCull-Tests 做 erase，三个 worktree 同时跑测试会互相抢同一台设备。症状极具迷惑性：UI 测试在 bootstrap 阶段即崩（Test crashed with signal kill while preparing to run tests）、addmedia 报 LaunchdSimError code=133、每次失败项不同且包含与改动无关的测试，而单元测试始终全绿、单跑失败项又能过。

我的误判值得记下：把改动 stash 掉在干净基线上重跑，同样崩溃，据此正确排除了自己的代码；但接着归因为「那台模拟器损坏」并删除重建，这个结论是错的。删除重建看似见效（新设备尚未被抢），实则竞争仍在。真正的解法是 DEVICE_NAME="QuickCull-DeleteReview" Scripts/run-tests.sh，换用后一次通过。判断设备或代码有问题之前，先确认是否有另一个 worktree 正在跑测试。已写入 spec/frontend/quality-guidelines.md。

### 顺带修复

Scripts/run-tests.sh 的 simctl addmedia 加了最多 10 次、间隔 5 秒的重试。bootstatus 会在模拟器照片服务就绪前返回，刚 erase 的设备上播种会失败。该文件为三个 worktree 共用，改动已同步给主会话。

### 未做

按 PRD 第 16 节第 3 条明确排除，不提供删除前的可释放空间统计。第 8 条新敲定的免费额度显示按主会话要求留到后续独立改动，本次只把底部说明条改为 VStack 预留位置，未加任何额度逻辑。

删除成功与失败两条路径不做 UI 测试：需触发 SpringBoard 授权框，CI 上不稳定，且成功路径会真实删除模拟器种子照片污染同一轮后续测试，改由单元测试覆盖。

### Git Commits

| Hash | Message |
|------|---------|
| `17feef7` | feat(delete-review): 待删除 Sheet 四处改进 |
| `74ec31a` | chore(task): record commit on delete-review-polish |

### Status

[OK] **Completed**

---

## Session 4: 清理范围 Sheet 重构（排序 + 年份 + 四段列表）

**Date**: 2026-12-20
**Task**: `.trellis/tasks/12-20-scope-sheet-redesign`
**Branch**: `feature/library-change-refresh`（未开 worktree，三任务串行）

### 任务拆分

PRD 第 16 节剩余 5 条未实现需求拆为三个任务：

| 任务 | 覆盖 | 规划 |
|---|---|---|
| `12-20-scope-sheet-redesign` | 第 2、7、9 条 | prd + design + implement |
| `12-20-free-quota-display` | 第 8 条 | PRD-only |
| `12-20-onboarding-gesture-permission` | 第 1 条 | PRD-only |

第 2、7、9 条合为一个任务，因为它们在同一块 UI 上且共享同一次资产遍历：排序控件在 Sheet 顶部，
年份是列表第二段，年份张数与相册张数来自同一次统计。拆开会让同一文件被改三遍，统计逻辑无处安放。

本次只做任务 A。

### 交付

- `CullScope.Kind` 加 `.year` + 可选 `year` 字段。老进度文件无此键解为 nil，且其 `kind` 不可能是
  `.year`，故无需迁移代码。
- `PhotoLibraryService`：`albums` 拆为 `userAlbums` / `systemAlbums`；新增
  `fetchAssets(inYear:mediaType:sortOrder:calendar:)`，用半开区间谓词。
- 新增 `ScopeCatalog` + `ScopeCatalogStore`：年份一次遍历归类，相册张数按页媒体类型计，
  空相册丢弃，两页共用缓存，`PhotoLibraryObserver` 变化时整体失效。
- `CullProgressRestorer`：抽出 `fetchResult(for:kind:sortOrder:)`，冷启动恢复与排序切换共用。
- `CullSession.applySortOrder(_:assets:)`：**不走 `applyScope`**（它第一行就 `reset()`）。
  走 `replaceAssets` → `reconcile`，标记全存活、undo 的 index 重映射、位置按标识符找回。
- Sheet 重写：顶部 `Picker(.segmented)` 在 `List` 之外，四段列表，每行带张数，
  系统相册 `DisclosureGroup` 默认折叠，选中行打勾 + `ScrollViewReader` 定位。

### 设计取舍

**排序切换不关闭 Sheet**。切完顺手再选范围是常见操作，强制关闭会让用户重开。

**当前范围落在系统相册时，该段初始展开**。`scrollTo` 够不到不在视图树里的行，折叠会让滚动静默失效。

**统计同步构建**，不做异步加载态——几万张在 Sheet 呈现动画期间能完成，异步会换来「先空后填」的闪烁。

**删掉了从未渲染的 `@State selectedScope`**。原实现赋值后立即 `dismiss()`，用户无从得知当前范围，
这正是 PRD 第 9 条点名的缺陷。

### 顺带修复

`fetchAssets(in:mediaType:)` 的 `mediaType` 为 nil 时不加谓词，照片页因此把相册里的视频也算进去。
现在照片页显式传 `.image`，与年份统计口径一致。

### 调试教训：PhotoKit 没有「最近删除」这个 subtype

PRD 第 9 条要求过滤「最近删除」和「已隐藏」。照着写 `.smartAlbumRecentlyDeleted` 直接编译失败——
公开 SDK 的 21 个 SmartAlbum subtype（200–220）里**没有**它，PhotoKit 根本不从
`fetchAssetCollections` 返回该相册。需求由 API 本身满足，不需要代码。

我在这上面绕了弯路：先写了个探针测试想枚举模拟器上的真实相册，结果 `auth=0`、`allPhotos=0`。
原因是单测 target 的宿主没有照片授权，而 `xcrun simctl privacy grant` 在 `xcodebuild test`
重装 App 时被清掉，`test-without-building` 也救不回来。**判断 PhotoKit 行为不要从单测 target 验证**，
查 SDK 头文件或在运行的 App 里看。探针已删除。

已写入 `spec/backend/database-guidelines.md`（该文件原为空模板，本次填入 PhotoKit 数据层约定：
一次遍历不逐组查询、计数用 `count` 不用 `estimatedAssetCount`、按页必传 mediaType、
持久化格式只加可选字段）。

### 测试

全量 `Scripts/run-tests.sh` 一次通过：**200 单测 + 28 UI 测试**，零失败。

新增单测：`ScopeCatalogTests`（年份倒序、张数不超总数、日历一致性、相册过滤、缓存分页与失效）、
`SortOrderTests`（排序值、标记/undo/位置保全、反序 reconcile、持久化、`.year` 编解码）、
`CullProgressRestorerTests` 补 `.year` 分支与 `fetchResult` 的 nil 路径。

新增 UI 测试 3 项（`ScopeSheetUITests`）：排序切换不关 Sheet、当前范围打勾、行显示张数。
年份段与相册段的具体内容不写 UI 测试——依赖模拟器照片库构成，断言不稳。

既有 `ScopeSwitchUITests` 的 `app.buttons["所有照片"]` 按文本定位已失效（行文案现在带张数），
改为按 `scope.row.allPhotos` 标识符定位。

### 顺带澄清：session-persistence 的 F2

该任务遗留的「全量 UI 测试未在干净环境验证」本次一并解决——本轮全量跑的就是干净独占环境，
18 项既有 UI 测试全绿。

### 未做

- 按文件大小 / 随机排序（PRD 第 2 条明确排除）。
- 起止日期范围选择器（第 7 条明确排除）。
- AC17（缓存命中）、AC18（缓存失效）需人工在设备上验证，自动化需注入计数器，成本高于收益。

### trellis-check 复查

报告 7 条，5 条属实已修，1 条已修但属设计约束，1 条误报。详见 implement.md 的处理表。

值得记下的两条：

**滚动定位本来是坏的，而测试看不出来。** `scrollTo` 在 catalog 载入前就跑了——父视图的
`onAppear` 晚于子 `List` 的 `onAppear`，且 `@State` 赋值要到下一个 transaction 才生效。
年份行、相册行那时都还不在视图树里，`scrollTo` 找不到目标就静默放弃，不报错不打日志。
唯独「所有照片」行在首帧就存在，所以我那条只覆盖它的 UI 测试一路绿灯。
修法：`load()` 挪进 `List` 的 `onAppear`，滚动用 `DispatchQueue.main.async` 推迟一轮。

**`accessibilityIdentifier` 的坑又踩了一次，这次在 `DisclosureGroup` 上。** spec 里明明写着
「不要加在含交互子元素的容器上」，我还是把 `scope.systemAlbums.toggle` 挂在了整个
`DisclosureGroup` 上，里面是一堆 `Button`。而且系统相册段当时没有 UI 测试，所以没被发现。
补了 `testSystemAlbumsExpandToReachableRows`：先断言折叠态下相册行数为 0，展开后断言 > 0。
这条测试如果标识符挂错就会失败。

顺带发现分段 `Picker` 的标识符两处都挂不上去——挂 `Picker` 会折叠 segment，挂内部 `Text`
够不到真正渲染的 segment 控件。这是 SwiftUI 的固有约束，UI 测试只能按 label 定位，
已在代码与测试里都写明原因，避免下次有人「修正」它。

误报那条（#7：`fetchResult` 对 `.allPhotos`/`.allVideos` 忽略 `kind`，建议归一）没有采纳：
`CullProgressRestorerTests.swift:69` 的既有测试明确断言照片页可以持有 allVideos 范围，
按建议改会让它失败。复查意见不是都对，照单全收会弄坏东西。

### 复查后

全量重跑：**202 单测 + 29 UI 测试**全绿。

### Status

[OK] **Completed**（代码与测试完成；五项人工验证未执行，见 implement.md）

---

## Session 5: 待删除 Sheet 常驻免费额度显示

**Date**: 2026-12-20
**Task**: `.trellis/tasks/12-20-free-quota-display`
**Branch**: `feature/library-change-refresh`

### 交付

PRD 第 16 节第 8 条的额度显示部分。新建 `DeletionQuota`（`@Observable`，`UserDefaults` backed，
`freeLimit = 150`），在删除成功后按实际张数累加，文案常驻待删除 Sheet 底部——接进上个任务
（delete-review-polish）预留好的 `deletionNotice` 的 `VStack`。

**首版不设闸门**。额度耗尽后 `statusText` 变成「免费额度已用完」，但「全部删除」照常可用、
删除照常成功。有一条单测专门守这个：`anExhaustedAllowanceDoesNotBlockDeletion`。
文案也据此写成陈述口吻——首版没有购买入口，写「请购买」是承诺一扇不存在的门。

### 两处判断

**额度存 `UserDefaults` 而不是进度 JSON。** 进度文件设了 `isExcludedFromBackup`，因为它的 key 是
`localIdentifier`，换机后全部失效。但累计删除量是「用户花掉了多少」，**应该**跟着用户走。
两者写在同一条代码路径上，生命周期却相反。

**删掉了 `DeleteReviewView.init(session:)` 这个便利 init。** 它内部 `DeletionQuota()` 就地构造，
意味着每次打开 Sheet 都是新实例、照片页和视频页各算各的。改为 `QuickCullApp` 持有
`@State`，经 `ContentView` → 两个页面传下去，与 `progressStore` / `catalogStore` 一致。
便利 init 留着比删掉危险：下一个调用方会伸手去拿，而且不会报错。

### 测试

全量 `Scripts/run-tests.sh`：**218 单测 + 32 UI 测试**全绿。

新增 `DeletionQuotaTests` 12 项（起始态、累加、零与负数、超额、持久化往返、实例隔离）、
`DeleteReviewViewModelTests` 补 4 项（成功扣额度、失败不扣、空标记不扣、超额不拦截）、
`DeletionQuotaUITests` 3 项（额度可见、与「最近删除」说明同处底部、标记不扣额度）。

**不为「扣额度」写 UI 测试**：需触发 SpringBoard 授权框且成功路径会真删模拟器种子照片，
污染同轮后续测试。沿用 quality-guidelines 里已有的决定，改由单测对假 deleter 覆盖。

### 未做

StoreKit 接入、购买流程、恢复购买、设置页入口——PRD 第 8 条明确首版不启用闸门，
`Transaction.currentEntitlements` 这些等真要收费时再说。

### trellis-check 复查：抓到一条真缺陷

**额度按「请求张数」扣，而不是「实际删除张数」。** `SystemPhotoDeleter` 在资产已不存在时
直接返回 `true`（「没什么可删的」也算成功），而 `confirmDeletion` 照着 `identifiers.count` 扣。
场景很具体：用户在系统照片 App 里先删了几张，本会话的 `PHChange` 回调还没追上，
这时点确认删除，就会为几张根本不存在的照片扣掉额度。

这条我自己没想到——写的时候只盯着「失败不扣」这一条路径，没意识到「成功」里还藏着
「成功但什么都没删」。PRD R5 写的是「按实际删除成功的张数累加」，所以这是实打实的违反。

修法：`PhotoDeleting.delete` 的返回类型从 `Bool` 换成 `DeletionResult`（`saved` + `deletedCount`），
只有真正 fetch 到的资产才计数。顺带把成功弹窗的「已删除 N 张」也修准了——它之前
同样用的是请求张数。

教训记下来：**布尔返回值掩盖了一个必要的数字**。「成功了吗」和「做了多少」是两个问题，
一个 `Bool` 回答不了第二个，而扣费逻辑恰恰只关心第二个。

另外两条 nit 也修了：日志把 12 项测试写成 13 项；`makeDefaults(_ name: String = #function)`
的 `#function` 默认值会解析到 helper 自己的名字（不是调用方的），导致两个测试共用同一个
`UserDefaults` suite——现在同步执行所以碰巧安全，哪天改成 `async` 就会偶发失败。改为必传显式名字。

第四条（`theCountSurvivesARelaunch` 验证的是读写缓存而非真冷启动）没改：真要验证得起 UI 测试
重启 App，成本远超收益。已在 prd.md 里记为已知局限。

### Status

[OK] **Completed**
