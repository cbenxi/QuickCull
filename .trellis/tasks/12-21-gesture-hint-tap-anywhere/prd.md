# 手势提示浮层点击任意处关闭

## Goal

补齐 PRODUCT_REQUIREMENTS.md 第 16 节第 1 条 AC2 的缺口：首次手势提示浮层目前只有点击照片卡片才会关闭，点进度条、底部栏、工具栏、照片外空白都不会关（底下的控件还会照常响应）。本次让清理页任意位置的首个点击都能关闭浮层，同时保持 AC3（不点击、直接第一次滑动既关浮层又正常生效）。

## Background（已核实）

- `QuickCull/Shared/GestureHintOverlay.swift` 纯展示，`.allowsHitTesting(false)`，不接触摸。
- 关闭路径只挂在 `PhotoCleanupView` / `VideoCleanupView` 里卡片的手势上：
  `onSwipeGesture` 调 `dismissGestureHint()`；卡片的单击/双击有 `hasSeenGestureHint` 守卫，未看过时只关浮层、不切全屏/不收藏。
- 因此点进度条、底部栏（范围按钮、标签）、工具栏按钮、照片外空白、导航栏、标签栏都不关闭浮层；其中按钮还会执行原动作（打开范围 Sheet、设置、分享、待删除 Sheet、切标签页、加标签）。
- 已归档任务 `.trellis/tasks/archive/2026-12/12-20-onboarding-gesture-permission/prd.md` 与 journal 的「已知未覆盖」都记录了这一缺口。
- 一个可命中（hit-testable）的 SwiftUI 浮层不能同时满足 AC2 与 AC3：它会成为拖拽的命中视图，吞掉首次滑动。

## Requirements

- **R1** 浮层展示时，点击清理页任意位置都关闭浮层：照片卡片、进度条、底部栏（空白与按钮）、工具栏按钮、照片外空白、导航栏空白、标签栏。
- **R2** 浮层展示时，首次交互只关闭浮层、不执行原动作——与卡片手势现有规则一致（单击只关浮层不切全屏，双击只关浮层不收藏）。落在按钮/控件上同样只关闭浮层：不打开范围 Sheet / 设置 / 分享 / 待删除 Sheet，不切标签页，不进入加标签状态。
- **R3** AC3 保持不变：浮层展示时直接滑动照片/视频，浮层关闭且该次滑动正常生效（删除/保留计数变化）。
- **R4** 浮层不存在时（已看过，或空状态），所有原手势与控件行为不变。
- **R5** 空状态（范围内无内容）不展示浮层，空状态的工具栏/底部栏按钮不被拦截。
- **R6** 照片页与视频页行为一致（共用同一个标志位与同一套规则）。
- **R7** 不修改 `OnboardingFlags`、启动参数、浮层视觉与文案。

## Acceptance Criteria

- [ ] **AC1** 浮层在时点击进度条：浮层消失，页面不切全屏，保留/待删除计数不变。
- [ ] **AC2** 浮层在时点击底部栏范围按钮：浮层消失且不打开范围 Sheet；浮层消失后再次点击范围按钮可正常打开。
- [ ] **AC3** 浮层在时点击工具栏「设置」按钮：浮层消失且不打开设置页；浮层消失后再次点击可正常打开。
- [ ] **AC4** 浮层在时直接左滑照片：浮层消失且待删除计数变为 1（现有用例保持通过）。
- [ ] **AC5** 浮层消失后原有 UI 测试全部通过（照片/视频手势、工具栏、底栏、标签、范围切换）。
- [ ] **AC6** 本机为 Windows，无法编译与运行；需在 Mac / Xcode 上按报告清单验证（含手工验证导航栏空白、标签栏、视频页首次点击）。

## Out of Scope

- 不改 `OnboardingFlags` 的存储、启动参数与单测。
- 不改 `CullBottomBar`、`TagView`、`ContentView`。
- 不改 `PhotoCleanupViewModel` / `VideoCleanupViewModel` / `CullDecision` / `CullSession`（另一子窗口在改）。
- 不改浮层的视觉、文案与无障碍标签。

## Notes

- 轻量任务，PRD-only。
- 本机无 Xcode，所有代码与测试均为静态自查，未编译、未运行。

## 实现记录

- 新增 `QuickCull/Shared/FirstTapCatcher.swift`：`View.catchingFirstTap(isActive:ignoring:onTap:)` 在浮层展示期间把一个 `UITapGestureRecognizer` 挂到窗口上（`cancelsTouchesInView = true`，delegate 为捕获器视图）。手指不动时它识别为点击并取消命中视图的触摸，所以底下的按钮不会响应；手指移动超过点击容差时它失败，拖拽不受影响（AC3）。浮层本身仍是 `allowsHitTesting(false)`。
- 捕获器通过 `ignoring` 参数跳过照片卡片 / 视频播放器的区域（两页分别用 `.onGeometryChange(for: CGRect.self)` 把卡片/播放器在 `.global` 下的 frame 存到 `@State`，挂在 `onSwipeGesture` 与 `.padding` 之前，保证测到的正是卡片手势覆盖的区域）。落在卡片上的触摸完全交给原有卡片手势：单击/双击守卫与滑动关闭逻辑与改动前逐字一致，既避免极快双击作为首次交互时第一下被捕获器关掉、第二下误触发收藏的竞争，也保证首次滑动不经过捕获器。
- SwiftUI 层再做一层与手势胜负无关的守卫，保证"首次交互只关浮层"：
  - 两页工具栏按钮的动作都用 `unlessHintShowing { ... }` 包起来；浮层展示时改为调用 `dismissGestureHint()`。
  - 两页底部栏（有内容状态）在浮层展示时加一层透明的 SwiftUI 点击捕获（`Color.clear` + `contentShape` + `onTapGesture` + `accessibilityHidden(true)`）：首次点击落在它上面只关闭浮层，底下的范围按钮与 `TagView` 的标签按钮不会收到这次点击；浮层消失后覆盖层移除，底栏恢复正常。`onScopeTap` 闭包同样包了 `unlessHintShowing`，覆盖 VoiceOver 直接激活的情况。空状态不会出现浮层，底栏保持原样不加覆盖层。
  - 卡片单击/双击/滑动原有的 `hasSeenGestureHint` 守卫与 `dismissGestureHint()` 调用保持不变。
- `unlessHintShowing` 统一以 `showsGestureHint`（而非 `hasSeenGestureHint`）为准，避免空状态下浮层不展示却拦截工具栏/底栏。
- `GestureHintOverlay.swift` 只更新文档注释说明新的关闭路径，视图本身未改。
- UI 测试：`GestureHintUITests` 新增 3 条——点进度条关闭、点底部栏范围按钮只关闭不打开 Sheet（且之后按钮恢复可用）、点工具栏设置按钮只关闭不打开设置页；原有首次滑动用例与卡片点击用例保持不变。底部栏用例用 `coordinate(withNormalizedOffset:).tap()` 发点击，因为浮层在时底栏上方有透明点击捕获层，按坐标点击更贴近真实手指位置。
- 未在真机验证的边界：视频页播放器区域是否一定把点击交给 SwiftUI 的 `.onTapGesture`（原有"点视频隐藏 UI"依赖同一路径）；若真机上 AVPlayerViewController 抢先处理点击，需按报告里的手工清单确认，必要时让视频页放宽 `ignoring`。
