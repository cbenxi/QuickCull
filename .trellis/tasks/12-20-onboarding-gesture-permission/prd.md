# 首次手势提示浮层与权限请求时机

## Goal

按 PRODUCT_REQUIREMENTS.md 第 16 节第 1 条的两项决定改造首次使用体验：

1. 首次进入清理页展示一次性手势提示浮层，并移除底部常驻的手势提示文字。
2. 权限请求改为「先说明、后请求」，不再在 App 启动时立即弹系统授权框。

PRD 原文：「改为：首次进入清理页时展示一次性手势提示浮层（半透明覆盖在照片上，示意滑动方向），点击任意处或完成第一次滑动即消失，此后不再出现（以本机标志位记录）。同时移除底部常驻的手势提示文字——该文字首次使用时不被注意（用户注意力在照片上），熟练后又长期占用空间，其职责由浮层接管，移除后底部区域也更符合第 5.2 节「底部 UI 应简洁」的要求。」

「权限请求时机一并调整：当前实现在 App 启动时立即弹出系统授权框，用户尚未看到任何界面就被索要权限。应改为先展示权限说明界面（`PermissionView` 已实现），由用户主动点击后再触发系统授权框。iOS 的授权弹框仅有一次机会，误拒后只能前往系统设置修改，先解释再请求可显著降低流失，亦符合第 12 节『清楚告知用户应用访问照片的用途』。」

## Background（已核实）

### 权限现状

[`QuickCullApp.swift:54`](../../../QuickCull/QuickCullApp.swift)：

```swift
.task {
    if permissionManager.authorizationStatus == .notDetermined {
        await permissionManager.requestAuthorization()
    }
}
```

App 一启动就弹系统授权框——正是 PRD 要改掉的行为。

[`PermissionView`](../../../QuickCull/Views/PermissionView.swift) **已经实现**，内部第 40 行就有 `await permissionManager.requestAuthorization()`，按钮齐备。但 [`ContentView.swift:66`](../../../QuickCull/ContentView.swift) 只在权限**被拒之后**才显示它。所以这个界面目前基本见不到——用户在看到它之前，系统弹框早就出现过了。

**改动很小**：删掉 `QuickCullApp` 的 `.task` 自动请求，让 `ContentView` 在 `.notDetermined` 时也走 `PermissionView` 分支。`PermissionView` 本身大概率只需微调文案（当前文案是写给「已被拒绝」的用户看的，需要同时适用于「尚未请求」）。

### 手势提示现状

[`CullBottomBar`](../../../QuickCull/Shared/CullBottomBar.swift) 有一个 `let hint: String?` 参数，渲染一行 caption 文字。

调用点：
- `PhotoCleanupView:172` 传 `"左右滑删除 · 上下滑保留 · 双击收藏"`
- `PhotoCleanupView:189`（空状态）传 `nil`
- `VideoCleanupView:143` / `:161` 同理

**没有任何浮层**，也没有任何「是否已展示过提示」的标志位——`grep -rln "GestureHint\|hasSeenGesture\|onboard" QuickCull/` 无结果。

### 可复用的样板

- `TagStore(userDefaults:)` 是本机标志位注入的样板。
- `QuickCullApp.inMemoryTagsArgument` / `.inMemoryProgressArgument` 是 UI 测试启动参数的样板。

## Requirements

### 手势浮层

- **R1** 首次进入清理页时展示手势提示浮层，半透明覆盖在照片之上，示意滑动方向。
- **R2** 点击任意处**或**完成第一次滑动，浮层即消失。
- **R3** 消失后不再出现，以本机标志位记录，跨启动有效。
- **R4** 移除 `CullBottomBar` 的 `hint` 参数及其在两个页面的四处传值。
- **R5** 浮层只在照片页与视频页的**清理界面**出现，空状态不出现（无可滑动内容）。
- **R6** 照片页与视频页共用同一个标志位——手势是同一套，在任一页看过就不必再看（滑动方向一致，仅视频页多出播放控件）。
- **R7** 标志位需可注入内存实现，供 UI 测试从「未展示过」状态启动。

### 权限时机

- **R8** App 启动时**不**自动请求照片权限。
- **R9** 权限状态为 `.notDetermined` 时展示 `PermissionView`，由用户点击按钮后才触发系统授权框。
- **R10** 权限被拒（`.denied` / `.restricted`）时的现有行为保持不变（仍展示 `PermissionView` 并提供「打开设置」）。
- **R11** `PermissionView` 的文案需同时适用于「尚未请求」与「已被拒绝」两种状态，或按状态区分。
- **R12** 已授权（`.authorized` / `.limited`）时行为不变，直接进入清理页。

### 兼容性

- **R13** 不改滑动手势本身的行为、不改标签、不改清理范围 Sheet、不改待删除 Sheet。
- **R14** 现有 UI 测试的 `grantPhotoAccessIfPrompted` 依赖「App 启动即弹系统框」这一行为，**必须随之调整**——权限框现在要等用户点了 `PermissionView` 的按钮才出现。这是本任务风险最高的一处。
- **R15** 已有的 160 项单测与 18 项 UI 测试不得回归。

## Acceptance Criteria

### 手势浮层

- **AC1** 全新安装后首次进入照片清理页，浮层出现在照片之上。
- **AC2** 点击浮层任意处，浮层消失、照片可正常操作。
- **AC3** 不点浮层直接滑动，浮层消失且该次滑动**正常生效**（不被浮层吞掉）。
- **AC4** 浮层消失后切到视频页，不再出现浮层。
- **AC5** 冷启动后不再出现浮层。
- **AC6** 底部栏不再有手势提示文字；`grep -rn "左右滑删除" QuickCull/` 只命中浮层文案。
- **AC7** 空状态（范围内无照片）不出现浮层。

### 权限时机

- **AC8** 全新安装启动后，**先**看到 `PermissionView`，系统授权框**未**出现。
- **AC9** 点击 `PermissionView` 的按钮后，系统授权框出现。
- **AC10** 授权「完全访问」后进入清理页。
- **AC11** 已授权状态下启动，直接进入清理页，不经过 `PermissionView`。
- **AC12** 拒绝授权后展示 `PermissionView` 的「打开设置」入口（现有行为）。

### 回归

- **AC13** `Scripts/run-tests.sh` 全量通过。UI 测试的权限授予辅助方法已适配新时机。

## Out of Scope

- 不做多页轮播引导页（PRD 第 1 条明确否决）。
- 不做浮层的动画演示（箭头动起来之类）——静态示意即可，动效可后续独立评估。
- 不改滑动手势的判定阈值与方向映射。
- 不做「有限访问」下的二次引导。

## 实现要点

- 新建 `QuickCull/Models/OnboardingFlags.swift`：`@Observable`，`init(userDefaults: UserDefaults?)`，`hasSeenGestureHint` + `markGestureHintSeen()`。样板是 `TagStore`。
- 新建 `QuickCull/Shared/GestureHintOverlay.swift`：半透明背景 + 四向箭头示意 + 文案。`accessibilityIdentifier` 加在背景层上，**不加在含交互元素的容器上**（spec/frontend/component-guidelines.md 的既有教训，`DeleteReviewFullImage` 就栽过）。
- 浮层以 `.overlay` 挂在照片卡片之上。点击由浮层自身的 `.onTapGesture` 处理；滑动触发消失则在 `vm.handleSwipe` 的调用处顺带 `markGestureHintSeen()`——注意**不能**让浮层拦截滑动手势，否则 AC3 失败。
- `QuickCullApp` 加 `-UITestResetOnboarding` 启动参数与 `makeOnboardingFlags()`。
- `QuickCullApp` 删掉 `.task { requestAuthorization() }`；`ContentView` 的权限分支把 `.notDetermined` 并入展示 `PermissionView`。
- `UITestSupport.grantPhotoAccessIfPrompted` 需改为：先等 `PermissionView` 的按钮出现并点击，再去 SpringBoard 找授权框。这是本任务最可能卡住的地方，预留调试时间。

## 为什么是 PRD-only

两处改动各自独立且边界清晰：一个新的小标志位模型（有现成样板）、一个纯展示的浮层视图、删掉一个 `.task`、调整一处分支判断。没有跨层数据契约，没有存储格式兼容问题，没有需要排序的回滚点。

唯一的技术风险集中在 UI 测试的权限授予时机（R14），那是调试问题而非设计问题——`design.md` 写不出比「先点 App 内按钮，再去 SpringBoard」更多的东西。
