# 执行计划

> 本机为 Windows，无 Xcode/模拟器：所有步骤只做源码编写与静态自查（grep/Read），不运行构建或测试。

## 1. 任务准备

- [x] 阅读 AGENTS.md、`.trellis/workflow.md`、frontend/backend/guides 规范。
- [x] 阅读 PRD 第 5.3–5.5 节与相关源码、测试、journal 死锁教训。
- [x] 写 `prd.md`、`design.md`、`implement.md`，填 `implement.jsonl` / `check.jsonl`，`task.json.status = in_progress`。

## 2. 模型与服务

- [ ] `QuickCull/Models/CullDecision.swift`：删除 `.favorited`，更新 storage 注释（旧 `"favorited"` 由 default 返回 nil）。
- [ ] `QuickCull/Models/CullSession.swift`：`keepCount` 只统计 `.keep`；更新 `markCount` 与 `setDecision` 注释。
- [ ] 新增 `QuickCull/Services/PhotoFavoriting.swift`：`PhotoFavoriting` 协议 + `SystemPhotoFavoriter`（`PHAssetChangeRequest(for:)` + `performChanges`）。

## 3. ViewModel

- [ ] `PhotoCleanupViewModel`：注入 `favoriter`；新增 `isCurrentPhotoFavorite`、`favoriteAnimationTrigger`、`favoriteFailure`、`isUpdatingFavorite`；`syncDisplayedPhoto()` 统一刷新收藏状态与缓存窗口；`toggleFavorite()` 改为 async 写入并处理失败；`clearFavoriteFailure()`。

## 4. View

- [ ] `PhotoCleanupView.swift`：注入 `SystemPhotoFavoriter()`；双击改调用 async `toggleFavorite`（保留手势浮层守卫）；传新参数给 `PhotoCardView`；新增收藏失败 alert。
- [ ] `PhotoCardView.swift`：新增 `isFavorite` / `favoriteAnimationTrigger`；收藏角标 `photo.favoriteBadge` 与决策角标并存；`.onChange(of: favoriteAnimationTrigger)` 调用 `triggerFavoriteAnimation()`。

## 5. 测试源码

- [ ] `QuickCullTests/PhotoCleanupViewModelTests.swift`：加 `@MainActor`、`FakePhotoFavoriter`，重写/新增收藏相关用例。
- [ ] `QuickCullTests/CullSessionTests.swift`：清理 `.favorited`，`keepOnPendingDeleteMakesThatDeleteUnundoable` 改用 `.keep`。
- [ ] `QuickCullTests/CullProgressStoreTests.swift`：storage value 断言改为 `"favorited" -> nil`，round trip 去掉 `.favorited`，文件 round trip 去掉 `"favorited"` 标记值。
- [ ] `QuickCullTests/CullSessionRestoreTests.swift`：恢复用例清理 `.favorited`，新增旧 `"favorited"` 跳过与写回清除用例。
- [ ] `QuickCullTests/DeletedIdentifiersTests.swift`、`ScopeSwitchTests.swift`、`SortOrderTests.swift`：移除 `.favorited`。
- [ ] `QuickCullUITests/QuickCullUITests.swift`、`QuickCullUITests/GestureUITests.swift`：改断言 `photo.favoriteBadge`，状态归一与恢复，断言收藏不出现撤销按钮/决策角标/计数变化。

## 6. 静态自查

- [ ] `grep -rn "favorited\|Favorite\|favorite" QuickCull QuickCullTests QuickCullUITests --include=*.swift`：确认无残留 `.favorited` 引用，UI 测试只引用新标识符。
- [ ] 检查未改动禁止文件（`git diff --name-only` 对照范围）。
- [ ] 检查 Swift 语法、访问级别、imports、参数标签与调用点一致。
- [ ] 更新 `task.json.status = in_progress`，不归档。

## 7. Mac 上需补跑的验证

- [ ] `Scripts/run-tests.sh`（或独立 `DEVICE_NAME`）跑全量单测 + UI 测试。
- [ ] 模拟器手测：已收藏照片进入即显示已收藏、双击取消；待删除 + 收藏并存；有限访问下失败弹窗；心形动画可见；重复进入页面收藏状态正确。
