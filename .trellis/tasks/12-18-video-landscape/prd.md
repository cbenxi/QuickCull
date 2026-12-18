# 视频页支持横屏并在离开后恢复竖屏

## Goal

修复 PRD 问题 3：视频页声明了支持横屏，但运行时没有生效。要让视频页真正支持横屏，横屏时合理适配视频展示区域，离开视频页后恢复竖屏，照片页锁定竖屏。

来源：PRODUCT_REQUIREMENTS.md 第 7.2 节第 5 条（支持横屏模式）、第 7.3 节（横屏时合理适配视频展示区域；隐藏 UI 后保留必要的播放和退出交互）、第 13 节 P1（视频横屏）。

## Background（已核实）

- [VideoCleanupView.swift](../../../QuickCull/Features/VideoCleanup/VideoCleanupView.swift) 末尾定义了 `SupportedOrientationsModifier` 和 `OrientationManager.shared`。视频页调用 `.supportedOrientations(.all)` 写入方向掩码，`onDisappear` 时改回 `.portrait`。
- 全仓库没有任何代码读取这个掩码。项目没有 `UIApplicationDelegate`，没有实现 `supportedInterfaceOrientations`，也没有调用 `requestGeometryUpdate`，所以这个设置不起作用。
- iPhone 的 Info 配置（`INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone`）已包含 Portrait、LandscapeLeft、LandscapeRight，不需要修改。由于掩码没人读取，App 实际上在所有页面都跟随设备旋转，照片页也会转成横屏。
- 照片和视频是同一个 `TabView` 下的两个 Tab（[ContentView.swift](../../../QuickCull/ContentView.swift)）。"离开视频页"就是切换到照片 Tab。
- `.all` 包含倒置竖屏，但 iPhone 的 Info 配置不支持倒置竖屏。
- 视频页的 `isFullscreen` 只隐藏导航栏、进度条和底部栏，不隐藏 Tab 栏。
- 部署目标 iOS 18.0，设备类型 iPhone 和 iPad（`TARGETED_DEVICE_FAMILY = "1,2"`）。

## Decisions（用户已确认，2026-12-18）

1. **照片页锁竖屏。** 只保证在 iPhone 上生效。iPad 开启多任务时，系统会忽略 App 的方向限制，这一点记录在案，本任务不处理。
2. **横屏默认沉浸，竖屏保持现状。**
   - 横屏时默认隐藏进度条、底部栏和 Tab 栏，保留导航栏（撤销、分享、待删除入口）。
   - 点击画面切换全屏，规则和竖屏一致：全屏时导航栏也隐藏。
   - 横屏时想加标签、切换范围或切换 Tab，需要转回竖屏。
3. 只使用 Apple 原生 API，不引入第三方库或 SDK。

## Requirements

### 方向

- R1：在视频 Tab 时，允许竖屏、向左横屏、向右横屏，不允许倒置竖屏。界面跟随设备方向，不主动强制横屏。
- R2：从视频 Tab 切到照片 Tab 时，如果当前是横屏，界面立即转回竖屏，不需要用户转动设备。
- R3：在照片 Tab 时，转动设备，界面保持竖屏（iPhone）。
- R4：App 启动时，以及在没有相册权限、显示权限页时，界面保持竖屏。
- R5：在视频页弹出 sheet（删除复核、范围选择、分享面板）或 alert 时，视频页的方向规则不变。

### 横屏布局（iPhone 横屏，即垂直尺寸类别为 compact 时）

- R6：非全屏状态只显示导航栏和视频区域；进度条、底部栏、Tab 栏都隐藏。视频区域占满剩余空间，按原比例完整显示，不裁剪、不拉伸。
- R7：全屏状态（点击画面）导航栏也隐藏，只剩视频。再次点击恢复。
- R8：横屏时，`AVPlayerViewController` 自带的播放控件可以正常使用，左右滑删除、上下滑保留的手势照常工作（PRD 7.3"保留必要的播放和退出交互"）。
- R9：当前范围没有视频（空状态）时，横屏也显示底部栏和 Tab 栏，保证用户可以切换范围或 Tab。

### 竖屏布局

- R10：竖屏的布局和交互与现状一致（进度条、底部栏、点击全屏）。唯一的新增：全屏时也隐藏 Tab 栏，让"点击画面隐藏控制"真正隐藏所有控制。

### 不变项

- R11：旋转和切换 Tab 不改变 `CullSession`：当前位置、标记、撤销记录都保持不变（PRD 7.3"不应因为播放视频而丢失当前清理状态"）。
- R12：不回退、不覆盖未提交的分享功能改动（任务 `12-18-share-original-resource`），只改横屏相关代码。

## Acceptance Criteria

本机是 Windows，无法编译。以下各项都需要在 Mac 的 Xcode 中，用 iPhone 真机或模拟器验证。

- [ ] AC1：在视频 Tab 横放设备，界面转为横屏；竖放后转回竖屏。倒置设备时界面不倒置。（R1）
- [ ] AC2：视频 Tab 横屏状态下切换到照片 Tab（有视频时横屏隐藏了 Tab 栏，可先进入横屏空状态再点照片 Tab），界面立即转为竖屏，照片页布局正常。（R2）
- [ ] AC3：在照片 Tab 横放设备，界面保持竖屏。（R3）
- [ ] AC4：设备横放时冷启动 App，首屏为竖屏照片页。（R4）
- [ ] AC5：横屏非全屏状态下，只显示导航栏和视频，视频按原比例完整显示；横屏视频基本占满屏幕，竖屏视频左右留黑边。（R6）
- [ ] AC6：横屏时点击画面，导航栏隐藏；再次点击，导航栏恢复。（R7）
- [ ] AC7：横屏时播放、暂停、拖动进度可用；左右滑删除、上下滑保留后，进入下一个视频并自动播放；撤销可用。（R8）
- [ ] AC8：横屏时转回竖屏，进度条、底部栏、Tab 栏恢复显示（非全屏状态下）。（R6、R10）
- [ ] AC9：竖屏时点击画面，导航栏、进度条、底部栏、Tab 栏都隐藏；再次点击全部恢复。（R10）
- [ ] AC10：横屏时打开删除复核或分享，关闭后仍为横屏视频页，状态不变。（R5、R11）
- [ ] AC11：旋转多次、来回切换 Tab 后，已审核数量、待删除数量、当前视频不变。（R11）
- [ ] AC12：`git diff` 中分享相关的改动（ShareHelper.swift、PhotoCleanupView.swift 的分享部分、VideoCleanupView.swift 的 `shareErrorMessage` 和分享 alert）与实施前一致。（R12）

## Out of Scope

- iPad 的方向锁定（多任务开启时系统忽略方向限制）。iPad 横屏时垂直尺寸类别仍为 regular，沿用竖屏布局。
- 横屏的右侧面板布局（视频在左，进度和标签在右）。
- 照片页横屏。
- 滑动动画的位移量（目前固定 500pt），横屏时屏幕更宽，卡片可能不会完全滑出屏幕。属于视觉细节，不在本任务处理。
- 现有问题：全屏状态在列表变空后仍然保留，导致空状态页隐藏导航栏。与横屏无关，不在本任务处理。
