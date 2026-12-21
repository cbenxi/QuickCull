# 手势提示浮层测试补齐

## Goal

补齐手势提示浮层（PRD 第 16 节第 1 条，已归档任务 `12-20-onboarding-gesture-permission`）的两处自动化测试缺口：

- **AC5**：冷启动后不再出现浮层。目前只有单测 `theFlagSurvivesARelaunch` 覆盖；UI 测试都带 `-UITestResetOnboarding`，标志位走内存存储，无法验证真正跨启动的持久化。
- **AC7**：空状态（范围内无照片）不出现浮层。目前靠 `PhotoCleanupView.showsGestureHint` 里的 `session.totalCount > 0` 保证，没有自动化测试。

## Background（已核实）

- `QuickCullApp` 的 `onboardingFlags` 只在两种存储间选择：`-UITestResetOnboarding` 时为 `nil`（仅内存），否则 `UserDefaults.standard`。UI 测试默认都传该参数，所以每次启动都是「首次运行」。
- `PhotoLibraryService.fetchAllPhotos` / `fetchAllVideos` 直接走 `PHAsset.fetchAssets`，UI 测试只能依赖模拟器里种入的真实照片，无法构造空库场景；而 `waitForCleanupScreen` 遇到空库会 `XCTSkip`。
- `PhotoCleanupView.showsGestureHint` 要求 `viewModel.isLoaded && !hasSeenGestureHint && session.totalCount > 0`，空库时不会展示浮层；`cleanup.empty` 是空状态的无障碍标识符。
- 本任务不修改 `PhotoCleanupView.swift` 等生产视图与清理逻辑。

## Requirements

- **R1** 为 AC5 增加 UI 级测试：同一测试内两次启动同一 App，第一次以「未看过」状态启动并关掉浮层，冷启动第二次后浮层不再出现。第一次启动要清理测试专用的标志位存储，避免上次运行残留；其它 UI 测试仍保持默认的内存标志位行为，互不影响。
- **R2** 为 AC5 提供最小的可测性启动参数：让 `OnboardingFlags` 可指向独立的 `UserDefaults` suite（跨启动持久化），并支持在首次启动时清理该 suite。
- **R3** 为 AC7 增加 UI 级测试：以空库状态启动 App（仍保持「未看过浮层」），断言 `cleanup.empty` 出现且 `gestureHint` 不存在。
- **R4** 为 AC7 提供最小的空库启动参数（如 `-UITestEmptyLibrary`）：`PhotoLibraryService` 的全部照片读取返回空结果，不删除、不修改模拟器里种入的照片，也不影响未传该参数的正常启动。
- **R5** 不改变生产逻辑语义；启动参数只在测试传入时生效。不修改 `PhotoCleanupView.swift`。
- **R6** 新增/修改的测试遵循现有风格：UI 测试用 XCTest，必要时用 `XCTSkip`；单测用 Swift Testing。
- **R7** 补充启动参数工厂的单元测试（`QuickCullApp.makeOnboardingFlags(arguments:)`），在无 UI 的情况下验证「首次清理、二次保留、仅重置时不落盘」。

## Acceptance Criteria

- [ ] **AC1** `GestureHintUITests` 中有冷启动用例：第一次启动浮层出现并被关掉，终止进程后以同一 suite 再次启动，清理页加载完成且浮层不存在。
- [ ] **AC2** 冷启动用例首次启动时清理了专用 suite，重复运行测试不依赖模拟器历史状态；未传新参数的 UI 测试启动参数与改动前完全一致。
- [ ] **AC3** `GestureHintUITests` 中有空库用例：带 `-UITestEmptyLibrary` 且保持首次运行状态启动，`cleanup.empty` 存在、`gestureHint` 不存在。
- [ ] **AC4** `-UITestEmptyLibrary` 未传入时 `PhotoLibraryService` 的行为与改动前一致；传入时 `fetchAllPhotos`、`fetchAllVideos`、两个 `fetchAssets` 重载返回空结果，`fetchAlbums` 得到空相册列表。
- [ ] **AC5** `OnboardingFlagsTests` 覆盖 `makeOnboardingFlags(arguments:)`：suite + 重置 → 干净起步且标记可被新实例读到；仅重置 → 仍为内存存储；suite 无重置 → 读到已写入的标记。
- [ ] **AC6** 本机为 Windows，无法编译/跑测试；需在 Mac/Xcode 上按报告中的验证清单运行 `GestureHintUITests`、`OnboardingFlagsTests` 与全量 `Scripts/run-tests.sh`。

## Out of Scope

- 不改 `PhotoCleanupView.swift`、`PhotoCleanupViewModel.swift`、`GestureHintOverlay.swift` 等生产视图或清理逻辑。
- 不新增视频页空状态浮层测试（本轮只要求照片页空状态）。
- 不改动 `PhotoPermissionUITests` 及其手动拼装的启动参数。
- 不做删除成功/失败路径 UI 测试（既有决定：系统授权框不稳定且会污染种子照片）。

## Notes

- 轻量任务，保持 PRD-only。
- 本机无 Xcode，所有代码与测试均为静态自查，未编译、未运行。

## 实现记录

- `QuickCullApp` 新增启动参数 `-UITestOnboardingSuite <name>` 与 `-UITestEmptyLibrary`，并把标志位构造抽成 `makeOnboardingFlags(arguments:)`：
  - 传 suite 时使用 `UserDefaults(suiteName:)`，可跨进程持久化；同时传 `-UITestResetOnboarding` 则先清理该 suite，作为冷启动测试的干净首启。
  - 只传 `-UITestResetOnboarding` 时保持原行为（内存存储），其它 UI 测试不受影响。
  - 未传任何新参数时与原来完全一致（`UserDefaults.standard`）。
- `PhotoLibraryService` 在 `-UITestEmptyLibrary` 下让所有读取返回空结果（`PHAsset.fetchAssets(withLocalIdentifiers: [], options: nil)`），不读写真实照片库。
- `UITestSupport.launchQuickCull` 新增 `onboardingSuite`、`resetsOnboarding`、`emptyLibrary` 三个带默认值的参数；默认调用产生的启动参数与改动前一致。
- `GestureHintUITests` 新增 `testTheHintStaysDismissedAfterAColdRelaunch`（AC5）与 `testTheHintDoesNotAppearWhenTheLibraryIsEmpty`（AC7），并把文件内重复的「等待浮层消失」轮询抽成私有方法 `waitForDisappearance(of:)`。
- `OnboardingFlagsTests` 新增两条单测覆盖 `makeOnboardingFlags(arguments:)` 的 suite 持久化、首次清理与纯重置内存路径。

