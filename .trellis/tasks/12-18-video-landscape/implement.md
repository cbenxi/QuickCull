# Implement：视频页横屏

先读 [prd.md](prd.md) 和 [design.md](design.md)。

## 约束

- 本机是 Windows，没有 Swift 工具链。只能做静态检查，不能编译，也不能运行测试。
- 工作区里有未提交的分享功能改动（任务 `12-18-share-original-resource`）：ShareHelper.swift、PhotoCleanupView.swift、VideoCleanupView.swift。**不回退、不覆盖、不提交。** VideoCleanupView.swift 只改横屏相关的行。
- 不改 PhotoCleanupView.swift、ShareHelper.swift、project.pbxproj。
- 项目使用 Xcode 文件系统同步目录（`PBXFileSystemSynchronizedRootGroup`），新建的 .swift 文件会自动加入 target，不需要改 pbxproj。

## 开始前快照

- [ ] 0.1 保存分享改动的基线，用于最后对比：
  `git diff -- QuickCull/Features/Share QuickCull/Features/PhotoCleanup/PhotoCleanupView.swift > /tmp/share-baseline.diff`
  `git diff -- QuickCull/Features/VideoCleanup/VideoCleanupView.swift > /tmp/video-baseline.diff`

## 步骤

- [ ] 1. 新建 `QuickCull/Shared/OrientationManager.swift`：`OrientationManager`，包含 `shared`、`private(set) supportedOrientations`（初始值 `.portrait`）、静态方法 `mask(hasAccess:isVideoTab:)`、实例方法 `update(to:)`（design 2.1）。
- [ ] 2. 新建 `QuickCull/AppDelegate.swift`：实现 `application(_:supportedInterfaceOrientationsFor:)`，返回 `OrientationManager.shared.supportedOrientations`（design 2.2）。
- [ ] 3. `QuickCullApp.swift`：新增 `@UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate`。
- [ ] 4. `ContentView.swift`：新增计算属性 `orientationMask`，在外层 `Group` 上加 `.onChange(of: orientationMask, initial: true) { OrientationManager.shared.update(to: $1) }`（design 2.3）。
- [ ] 5. 新建 `QuickCull/Features/VideoCleanup/VideoChromePolicy.swift`：`VideoChrome` 和 `resolve(isFullscreen:isCompactHeight:hasVideos:)`（design 2.4）。
- [ ] 6. `VideoCleanupView.swift`（只改横屏相关部分，design 2.5）：
  - 6.1 加 `@Environment(\.verticalSizeClass)` 和 `chrome` 计算属性。
  - 6.2 导航栏的 `.toolbar(...)` 和 `.navigationTitle(...)` 改为根据 `chrome.showsNavigationBar`。
  - 6.3 新增 `.toolbar(chrome.showsTabBar ? .automatic : .hidden, for: .tabBar)`。
  - 6.4 `videoContent` 中两处 `if !isFullscreen` 改为 `if chrome.showsProgressAndBottomBar`。
  - 6.5 删除 `.supportedOrientations(.all)`，删除文件末尾 `SupportedOrientationsModifier`、`extension View { supportedOrientations }`、旧 `OrientationManager`。
- [ ] 7. 新建 `QuickCullTests/OrientationRulesTests.swift`（Swift Testing，风格参照 ScopeSwitchTests.swift）：
  - `OrientationManager.mask`：有权限 + 视频 Tab → `.allButUpsideDown`；有权限 + 照片 Tab → `.portrait`；无权限 + 视频 Tab → `.portrait`。
  - `VideoChrome.resolve`：design 2.4 规则表的 4 种有视频状态，加上空状态（横屏、全屏各一例）。
  - 不测试 `update(to:)`：它依赖 `UIApplication` 和 window scene，需要在设备或模拟器上手动验证。

## 静态检查（本机可做）

- [ ] S1. `grep -rn "supportedOrientations(" QuickCull` 不再有视图修饰符调用；`grep -rn "SupportedOrientationsModifier" QuickCull` 无结果。
- [ ] S2. `grep -rn "class OrientationManager" QuickCull` 只有一处定义（Shared/OrientationManager.swift）。
- [ ] S3. `grep -rn "isFullscreen" QuickCull/Features/VideoCleanup/VideoCleanupView.swift`：除了状态声明、点击切换和传给 `chrome` 的参数，没有其他地方直接用来控制显示或隐藏。
- [ ] S4. 分享改动未受影响：
  `git diff -- QuickCull/Features/Share QuickCull/Features/PhotoCleanup/PhotoCleanupView.swift | diff - /tmp/share-baseline.diff` 无输出；
  `git diff -- QuickCull/Features/VideoCleanup/VideoCleanupView.swift` 中 `shareErrorMessage`、`ShareHelper.share(asset:) { message in`、"无法分享" alert 仍在。
- [ ] S5. 人工检查语法：括号配对、修饰符链没有断开、新文件有正确的 `import`（UIKit / SwiftUI / Testing）。
- [ ] S6. 派发 trellis-check 复查。

## Mac 上验证（交付后由用户执行）

1. `⌘B` 编译通过，无新增警告（特别留意 `requestGeometryUpdate` 和 `setNeedsUpdateOfSupportedInterfaceOrientations` 的签名）。
2. `⌘U` 运行单元测试，`OrientationRulesTests` 与现有测试全部通过。
3. iPhone 模拟器或真机，按 PRD AC1–AC11 逐项检查，重点：
   - 视频页竖屏与横屏切换是否生效；
   - 离开视频页回到照片页后是否恢复竖屏；
   - 横屏时视频、进度条、底部栏显示是否正常。
4. AC12：`git diff` 确认分享改动仍在。

## 回滚点

- 步骤 1–4 完成后（方向生效，布局未改）是一个可独立验证的中间状态：横屏时视频页沿用竖屏布局。
- 整体回滚：删除 3 个新源文件和 1 个测试文件；`QuickCullApp.swift`、`ContentView.swift` 用 `git checkout --` 还原（这两个文件没有其他未提交改动，实施前已确认）；VideoCleanupView.swift 用 `git checkout -p` 只还原横屏相关的块，或按 `/tmp/video-baseline.diff` 恢复。

## 交付报告必须包含

- 改动文件列表。
- 明确写出："**未编译，未在设备或模拟器中验证**"。
- 上面"Mac 上验证"清单。
