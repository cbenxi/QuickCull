# 待删除 Sheet 四处改进

## Goal

在现有的待删除 Sheet（`DeleteReviewView`）形态上补齐四处缺口，使其能够支撑「最终删除判断」这一动作，并把待删除入口按钮改为常驻。需求来源：`PRODUCT_REQUIREMENTS.md` 第 16 节第 3 条（已敲定），相关约束见第 2.2 节（降低误删风险）与第 11 节（照片安全与删除机制）。

本任务不改变 Sheet 的形态——不另建独立全屏审核页，关闭 Sheet 仍回到清理流程原位。

## 为什么是 PRD-only（无 design.md / implement.md）

按 `.trellis/workflow.md` 的划分，这是一个轻量任务：

- 改动集中在 `DeleteReviewView.swift` / `DeleteReviewViewModel.swift`，加上两个 CleanupView 工具栏里各一处 `if` 条件。
- 不引入新的数据模型、不触碰持久化、不改任何协议签名（`PhotoDeleting`、`CullSession`、两个 CleanupViewModel 的 init 均保持原样）。
- 不新增依赖，不涉及跨层数据流或兼容性迁移，没有需要 rollout / rollback 形态的部分。
- 唯一需要权衡的技术选择是大图查看的呈现方式与其中允许的操作——这一项的决策与理由直接写在下面的「设计决策」中，单独开 design.md 只会把一页纸拆成三页。

## Requirements

### R1 点击缩略图放大查看大图（本任务优先级最高）

当前网格缩略图最小 100pt、请求尺寸 200×200。用户要在这个尺寸下判断「这张确定要删」，无法看清人脸是否模糊、眼睛是否闭着，而 PRD 第 2.2 节指出误删的主要来源正是缩略图太小。

- 点击网格中任意缩略图进入大图查看。
- 大图走 `ImageLoadingService.requestFullImage`（已存在）。
- 退出大图回到网格，网格滚动位置不丢失。
- 大图加载期间显示已取得的缩略图作为占位，不出现白屏或空帧。

### R2 删除结果反馈（成功与失败都要）

当前 `confirmDeletion()` 成功后直接 `dismiss()`，用户刚授权删掉几十张照片，App 什么都不说；失败路径完全静默——返回 `false` 时 Sheet 不关、不提示，用户点了「全部删除」看到没有任何反应，无法判断是卡住了还是被系统拒绝。

- 删除成功：明确告知删除数量。
- 删除失败：必须提示，不得静默。
- 失败文案不得写成像是程序出错。`SystemPhotoDeleter` 返回 `false` 的最常见原因是用户在系统授权框点了「取消」，这是正常路径，文案要同时容纳「你取消了」和「系统未能完成」两种情况，并说明照片仍在待删除列表里。

### R3 说明照片删到哪里去了

- 在确认删除入口附近说明：照片将移至系统「最近删除」，30 天内可恢复。
- 同一处承担第 11 节「已完成系统删除的照片，不能承诺能够通过 App 的 Undo 恢复」的告知义务。代码层面已经正确（删除成功后 `removeDeletedAssets` 清掉对应 undo 条目），但界面上没有任何体现。
- 该说明降低用户的心理门槛：知道还能捞回来，下手才敢果断。

### R4 待删除入口按钮常驻工具栏

当前 `PhotoCleanupView` 与 `VideoCleanupView` 的工具栏里，待删除按钮只在 `session.deleteCount > 0` 时出现，按钮随用户划动忽隐忽现，工具栏里其他按钮的位置跟着跳动。

- 两个页面的按钮都改为常驻。
- 计数为 0 时置灰不可点。
- 只改工具栏中这几行，不顺手重构这两个文件的其他部分（另有会话正在改同文件的 `.task` 区域）。

## 明确不做

**不提供删除前的可释放空间统计。** PhotoKit 无法低成本获得准确体积，逐张异步请求在数百张规模下既慢又耗电，结果还可能与系统设置中的数字不一致，反而损害信任。PRD 第 16 节第 3 条已写明此项排除，实现时不得自行加回。

同样不在本任务范围内：独立的全屏审核页、删除后的批量撤销、Sheet 内的排序或筛选。

## 设计决策

### D1 大图用覆盖层，不用导航推入

大图以 `overlay` 形式盖在网格之上，由 `@State` 持有当前查看的 asset，而不是 `NavigationLink` 推入新页面。

理由：Sheet 本身已经是盖在清理流程之上的一层，再推入一层导航会让工具栏的「完成」按钮语义变得含糊（完成什么？退出大图还是关闭 Sheet）。覆盖层方式下网格始终保持挂载，滚动位置天然不丢，退出手势也更轻（点击关闭按钮或点击背景即退出），符合「放大看一眼」的心智。

### D2 大图状态下允许直接取消标记

允许，且取消后自动退出大图回到网格。

理由：放大的目的就是做最终判断，看清之后最可能的下一个动作正是「这张留下」。若必须先退出大图才能取消标记，等于把判断和行动拆成两步，既增加操作成本，又让纠正标记这件事变难——而 PRD 第 2.2 节要求的恰恰是让纠错尽可能容易。取消后该张已不在待删除列表中，继续停留在它的大图上没有意义，所以自动退回网格。

大图上只提供「取消标记」和「关闭」两个动作，不提供删除或其他破坏性操作：这是复核场景，不应在此引入新的删除入口。

### D3 删除结果用 Sheet 内的 alert 呈现，确认后再关闭

成功与失败都在 Sheet 内弹 alert，用户确认后：成功则关闭 Sheet 回到清理流程，失败则留在 Sheet 内（照片还在列表里，用户可以重试或逐张取消）。

理由：反馈必须发生在用户当前注视的层上。若先 `dismiss()` 再由父页提示，提示与用户的动作之间隔了一次转场，容易被忽略；而且那样要同时改两个 CleanupView 的更多代码，与并行会话的改动区域冲突面变大。alert 方案把反馈完全收在 `DeleteReviewView` 内部。

`confirmDeletion()` 的返回值语义保持不变，ViewModel 另外记录一个删除结果状态供 View 驱动 alert，这样两条路径都能被单元测试覆盖。

### D4 「最近删除」说明放在底部常驻条，不放在滚动内容末尾

用 `safeAreaInset(edge: .bottom)` 固定在 Sheet 底部，不随网格滚动。

理由：确认删除按钮在工具栏，若说明文字跟在滚动内容末尾，用户在列表顶部按下删除时根本没看见它，告知义务落空。底部常驻条在任何滚动位置都可见。

## Acceptance Criteria

- [ ] 点击待删除网格中的缩略图进入大图，大图由 `ImageLoadingService.requestFullImage` 提供，加载期间以缩略图占位
- [ ] 退出大图回到网格，滚动位置保持不变
- [ ] 大图上可直接取消该张的待删除标记，取消后自动回到网格，该张不再出现在列表中
- [ ] 删除成功后弹出提示，写明删除数量；用户确认后 Sheet 关闭
- [ ] 删除失败后弹出提示，文案同时容纳「用户取消授权」与「系统未完成」，并说明照片仍在待删除列表中；Sheet 不关闭，标记不丢失
- [ ] Sheet 底部常驻说明「照片将移至系统「最近删除」，30 天内可恢复」，并说明 App 内撤销不能恢复已删除的照片
- [ ] `PhotoCleanupView` 与 `VideoCleanupView` 的待删除按钮常驻工具栏，计数为 0 时置灰不可点
- [ ] 不出现任何形式的可释放空间统计
- [ ] 新增交互元素都带 `accessibilityIdentifier`
- [ ] `Scripts/run-tests.sh` 全量通过，原有 92 项单测 + 22 项 UI 测试无回归

## 新增 accessibilityIdentifier

沿用现有命名约定（`deleteReview.confirm`、`deleteReview.done`、`toolbar.deleteReview`）：

| identifier | 元素 |
|---|---|
| `deleteReview.thumbnail` | 网格中的缩略图按钮（进入大图） |
| `deleteReview.fullImage` | 大图覆盖层 |
| `deleteReview.fullImage.close` | 大图上的关闭按钮 |
| `deleteReview.fullImage.unmark` | 大图上的取消标记按钮 |
| `deleteReview.notice` | 底部「最近删除」说明条 |

`video.*` 前缀的视频页按钮保持原有 identifier 不变。

## 测试计划

**单元测试（Swift Testing，扩展 `DeleteReviewViewModelTests`）**

- 删除成功后，ViewModel 记录的结果为「成功 + 数量」，数量取自删除前的待删除张数
- 删除失败后，ViewModel 记录的结果为「失败」，且待删除标记完整保留
- 删除结果可被清除（alert 关闭后不残留）
- 空列表确认删除时不产生任何结果提示，也不调用 deleter

**UI 测试（XCTest，扩展 `QuickCullUITests`）**

- 未标记任何照片时，`toolbar.deleteReview` 存在但不可点击；标记一张后变为可点击
- 打开 Sheet 后点击缩略图进入大图，`deleteReview.fullImage` 出现；关闭大图后网格与 `deleteReview.count` 仍在
- 底部 `deleteReview.notice` 可见

**不做 UI 测试的部分及理由**：删除成功/失败两条路径不写 UI 测试。走到那里需要触发 PhotoKit 的系统授权弹框——它属于 SpringBoard，在 CI 上不稳定，且成功路径会真的删除模拟器相册里的种子照片，污染同一次运行中后续测试的前提。这两条路径由上述单元测试覆盖。

## 实现约束

- 注释用英文，UI 文案用中文；`@Observable` 类；依赖注入沿用 `DeleteReviewViewModel` 注入 `PhotoDeleting` 的样板。
- 不修改 `PRODUCT_REQUIREMENTS.md`（需求已敲定，开发者在主会话维护该文件）。
- 不修改 `CullSession`、`CullDecision`、两个 CleanupViewModel 的 init 签名。
- 两个 CleanupView 只动工具栏里待删除按钮那几行。
- 在本会话自己的 worktree 分支上提交，不切分支、不动主 checkout。

## 基线依赖

本 worktree 从 `main` 切出，缺少 `feature/library-change-refresh` 上的提交，其中 `7eb300d docs(prd)` 正是写入第 16 节第 3 条需求的那一次提交（`main` 上该条仍是「待定」原文）。实现前需要先把该分支合并进来，否则代码基线与需求基线不一致。
