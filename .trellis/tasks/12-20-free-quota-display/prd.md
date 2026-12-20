# 待删除 Sheet 常驻免费额度显示

## Goal

按 PRODUCT_REQUIREMENTS.md 第 16 节第 8 条，在待删除 Sheet 内常驻显示剩余免费额度。

PRD 原文的要求是：「额度必须全程可见——在待删除 Sheet 内常驻显示剩余额度（如「免费额度剩余 73 张」），不得等到用户标记了数百张、点击确认删除时才告知上限。后者观感形同绑架，且清理进度已持久化（第 4 条）会加重『劳动成果被扣押』的感受。此项应在待删除 Sheet 的四处改进（第 3 条）交付后，作为独立改动加入。」

第 3 条已于 `12-19-delete-review-polish` 交付，前置条件满足。

## Background（已核实）

### 当前实现

[`DeleteReviewView`](../../../QuickCull/Features/DeleteReview/DeleteReviewView.swift)（285 行）底部已有 `.safeAreaInset(edge: .bottom)` 挂一个 `deletionNotice`，内部是 `VStack(spacing: 4)`，当前只有一行文字：

```swift
Text("照片将移至系统「最近删除」，30 天内可恢复。删除后无法再通过 App 内的撤销恢复。")
```

`12-19-delete-review-polish` 的交付记录明确写着：「第 8 条新敲定的免费额度显示按主会话要求留到后续独立改动，本次只把底部说明条改为 VStack 预留位置，未加任何额度逻辑。」——**位置已经预留好，本任务填进去。**

### 现在没有的

- 没有任何已删除计数的持久化。`CullProgressStore` 存的是当前会话的标记，不是累计删除量。
- 没有 StoreKit、没有购买状态、没有任何付费相关代码。

## Decisions

1. **免费额度 150 张，解锁价 18 元**（PRD 第 8 条已拍板）。本任务只做额度的计数与显示。
2. **首个版本不启用收费闸门**（PRD 第 8 条原文）。达到上限后**不拦截**，用户仍可继续删除。显示逻辑必须据此设计——到达 0 之后的文案不能是「已用尽，请购买」这种拦截口吻。
3. **不做 StoreKit 接入、不做购买流程、不做服务端**（PRD 第 8 条明确「不自建服务端」，且首版不启用闸门，购买入口无处可去）。
4. **累计删除量存 `UserDefaults`**。它是一个随时间缓慢增长的整数，正是 `UserDefaults` 的典型用途；而 `CullProgressStore` 的 JSON 文件被设为 `isExcludedFromBackup`（换机后 `localIdentifier` 全失效，备份无意义），累计删除量却**应该**跟着用户走。两者生命周期不同，不混在一起。
5. **计数时机**：在删除**成功之后**累加，按实际删除成功的张数。删除失败或用户在系统授权框取消时不计。

## Requirements

- **R1** 待删除 Sheet 底部常驻显示剩余免费额度，与现有的「最近删除」说明同处底部 inset。
- **R2** 文案形如「免费额度剩余 73 张」。
- **R3** 额度 150 张，定义为常量，不散落在多处。
- **R4** 累计删除量持久化到本机，跨启动保留。
- **R5** 仅在删除成功后按实际成功张数累加；失败或取消不计。
- **R6** 剩余额度降到 0 之后**不拦截删除**，文案改为陈述口吻（如「免费额度已用完」），不是拦截或催购口吻。
- **R7** 额度存储需可注入内存实现，供单测与 UI 测试使用（参照 `TagStore(userDefaults:)` 的样板）。
- **R8** UI 测试必须从零额度状态启动，不得受上一轮测试累计的影响（参照 `-UITestInMemoryTags` / `-UITestInMemoryProgress` 的启动参数做法）。
- **R9** 不做购买按钮、不做 StoreKit、不做解锁流程。
- **R10** 不改待删除 Sheet 的其余四处改进、不改删除流程本身。

## Acceptance Criteria

- **AC1** 打开待删除 Sheet（有待删除项时），底部同时可见「最近删除」说明与剩余额度文案。
- **AC2** 初始状态显示「免费额度剩余 150 张」。
- **AC3** 成功删除 3 张后，重开 Sheet 显示「免费额度剩余 147 张」。
- **AC4** 删除失败（或用户取消系统授权框）后，剩余额度不变。
- **AC5** 冷启动后剩余额度保持上次的值。
- **AC6** 累计删除量达到或超过 150 时，文案为陈述口吻，且「全部删除」按钮**仍然可用**，删除仍然成功。
- **AC7** 传入内存实现时，每个测试从 150 开始，互不影响。
- **AC8** `Scripts/run-tests.sh` 全量通过，含本任务新增测试。

## Out of Scope

- StoreKit 接入、购买流程、恢复购买、`Transaction.currentEntitlements` 查询。
- 收费闸门（拦截逻辑）。
- 设置页里的购买入口或额度展示。
- 订阅制、广告（PRD 第 8 条明确排除）。

## 实现要点

- 新建 `QuickCull/Models/DeletionQuota.swift`：`@Observable`，`init(userDefaults: UserDefaults?)`（nil 为纯内存），`freeLimit = 150` 常量、`usedCount`、`remaining`、`record(deleted:)`。样板是 [`TagStore`](../../../QuickCull/Models/TagStore.swift)。
- `DeleteReviewViewModel.confirmDeletion()` 已有 `DeleteOutcome` 记录成功张数，在成功分支调 `record(deleted:)`。
- `QuickCullApp` 加 `-UITestInMemoryQuota` 启动参数与 `makeDeletionQuota()`，与现有两个参数并列；`UITestSupport.launchQuickCull()` 一并加上。
- 底部文案接进现有的 `deletionNotice` 的 `VStack`，这是上一个任务预留的位置。
- 无障碍标识 `deleteReview.quota`，加在 `Text` 上（非交互元素，无容器折叠风险）。

## 为什么是 PRD-only

单一职责的小改动：一个新的小模型（约 40 行，有现成样板）、一处 ViewModel 调用、一行 UI 文案接进已预留的位置。没有跨层契约需要设计，没有需要排序的回滚点，没有存储格式兼容问题（全新的 key）。`design.md` 会把「实现要点」那几行抄一遍，`implement.md` 会把 AC 抄一遍。
