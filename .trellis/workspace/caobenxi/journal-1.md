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
