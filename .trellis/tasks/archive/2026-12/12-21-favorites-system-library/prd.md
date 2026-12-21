# 收藏写回系统照片库

## Goal

实现 PRODUCT_REQUIREMENTS.md 第 5.5 节「收藏功能」：双击照片把收藏状态写回系统照片库 `PHAsset.isFavorite`，收藏不再是清理会话的决策；显示状态以系统照片库为准，双指反馈（心形动画 + 角标）到位，有限访问写入失败必须提示用户。

## Background（已核实）

- 当前 `.favorited` 是 `CullDecision` 的一个 case，`PhotoCleanupViewModel.toggleFavorite()` 通过 `session.setDecision(.favorited, ...)` 写入清理会话。
- `CullSession.keepCount` 把 `.favorited` 计入保留数；`markCount = keepCount + deleteCount`，因此收藏也会被 `ScopeSwitchPolicy` 计入「切换范围会清空的标记数」。
- `PhotoCardView.triggerFavoriteAnimation()` 已实现但从未被调用，只有静态角标。
- `PhotoDeleting` / `SystemPhotoDeleter` 是依赖注入与 fake 的既有样板；`DeleteReviewViewModelTests` 里的 `@MainActor FakePhotoDeleter` 是测试 fake 的样板。
- 进度文件 `marks` 的值是字符串，`CullDecision(storageValue:)` 对未知值返回 nil，`CullSession.restore` 逐条跳过未知值——这是去掉 `.favorited` 后旧文件仍可读的机制，不需要升版本或迁移。
- 已知教训（`.trellis/workspace/caobenxi/journal-1.md`）：在 `@MainActor` 测试套件里直接调用 `PHPhotoLibrary.performChanges` 会死锁（完成回调同样需要主线程）；收藏写入必须经协议抽象，单测只用 fake。

## Requirements

- **R1** 收藏状态写回系统照片库 `PHAsset.isFavorite`，经 `PHAssetChangeRequest` + `PHPhotoLibrary.performChanges`；收藏不属于清理会话状态。
- **R2** 删除 `CullDecision.favorited`；旧进度文件中的 `"favorited"` 值被安全跳过，不允许整条记录或整页恢复失败。
- **R3** 双击当前照片切换其 `PHAsset.isFavorite`（收藏 ↔ 取消收藏）。
- **R4** 显示状态以系统照片库的 `isFavorite` 为准：系统相册里原本已收藏的照片进入页面即显示为已收藏，双击应取消收藏而不是再收藏。
- **R5** 收藏需有即时视觉反馈：接通 `PhotoCardView.triggerFavoriteAnimation()`，并保留清晰的收藏角标。
- **R6** 收藏与保留/待删除互不覆盖：给已标记待删除（或已保留）的照片收藏不得清除其标记，反之亦然。
- **R7** 收藏不计入「切换范围时被清空的标记数」；`keepCount` 只统计 `.keep`；`markCount = keepCount + deleteCount`。
- **R8** 收藏不进入撤销历史，也不影响已有的删除撤销记录。
- **R9** 写入失败（如有限访问下对未授权照片写入）必须提示用户，不得静默吞掉；提示沿用现有 alert 模式。
- **R10** 收藏写入经协议抽象注入（参照 `PhotoDeleting` / `SystemPhotoDeleter`），单测用 fake 验证成功/失败、读取源状态、互不覆盖等路径，不直接调用 `PHPhotoLibrary.performChanges`。
- **R11** 手势提示浮层未看过时，双击仍只关闭浮层、不触发收藏（保留现有守卫）。
- **R12** 同步更新所有引用 `.favorited` 的单测与 UI 测试，并补充新行为的测试源码。

## Acceptance Criteria

- **AC1** `CullDecision` 只剩 `undecided` / `keep` / `delete`；`CullDecision(storageValue: "favorited") == nil`，且恢复含 `"favorited"` 的旧 marks 时其余 `keep`/`delete` 标记照常恢复。
- **AC2** 双击当前照片后，系统照片库中该照片 `isFavorite` 切换，角标显示/隐藏「已收藏」。
- **AC3** fake 中预置 `asset-0` 已收藏：ViewModel 初始化/同步后即显示为已收藏，双击写入 `false`。
- **AC4** 收藏已标记待删除的照片后，`session.decision == .delete`、`deleteCount == 1` 不变；收藏已保留的照片后 `keepCount == 1` 不变；先收藏再左滑标记待删除，系统收藏不变。
- **AC5** 仅收藏后：`session.decisions` 为空、`keepCount == 0`、`markCount == 0`、`reviewedCount == 0`、`canUndo == false`、`ScopeSwitchPolicy.needsConfirmation == false`；撤销已有删除记录后，收藏仍在系统库中。
- **AC6** 写入返回失败时：照片显示状态保持原值，`favoriteFailure` 为 `.favorite` / `.unfavorite`，页面弹出对应标题与说明的 alert；成功后清除失败状态。
- **AC7** 收藏成功时心形动画触发器递增（仅收藏方向），取消收藏不递增。
- **AC8** UI 测试断言收藏角标（新标识 `photo.favoriteBadge`，label 为「已收藏」），收藏后不出现撤销按钮；再次双击取消收藏后角标消失，并恢复模拟器照片库原状态，避免测试间互相污染。
- **AC9** `Scripts/run-tests.sh` 全量通过（本机为 Windows，无法执行，需在 Mac 上验证）。

## Out of Scope

- 独立的收藏浏览页面（PRD 16 节第 6 条已明确不做）。
- 收藏操作进入撤销历史（PRD 5.4 明确不可撤销）。
- 修改视频页手势行为、`PhotoLibraryService`、`QuickCullApp`、`UITestSupport`、`GestureHint*` 等其它 lane 的文件。
- StoreKit、标签筛选等未排期功能。

## 约束

- 不修改 `PRODUCT_REQUIREMENTS.md`、`.trellis/spec/`、`QuickCullApp.swift`、`PhotoLibraryService.swift`、`UITestSupport.swift`、`GestureHintUITests.swift`、`OnboardingFlags.swift`、`GestureHintOverlay.swift`、`VideoCleanup/*`、`OnboardingFlagsTests.swift`、`project.pbxproj`。
- 代码注释英文、UI 文案中文；`accessibilityIdentifier` 不放在含交互子元素的容器上。
