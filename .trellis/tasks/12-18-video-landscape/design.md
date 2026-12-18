# Design：视频页横屏

需求和验收标准见 [prd.md](prd.md)。本文只写技术方案。

## 1. 方案选择

| 方案 | iOS 18 适用性 | 对 SwiftUI 的影响 | 离开视频页时恢复竖屏 |
|---|---|---|---|
| A. 只用 AppDelegate 的 `application(_:supportedInterfaceOrientationsFor:)`，通过 `@UIApplicationDelegateAdaptor` 接入 | 可用 | `QuickCullApp` 加一行 adaptor | 掩码变化后系统不会马上转回竖屏，要等设备转动或下一次方向评估 |
| B. 只用 `UIWindowScene.requestGeometryUpdate` | iOS 16+ 可用 | 需要拿到 window scene | 请求的方向必须在允许范围内，而 SwiftUI App 生命周期没有地方设置这个允许范围，单独使用不够 |
| **C. A + B，并调用 `setNeedsUpdateOfSupportedInterfaceOrientations()`（采用）** | 全部是 iOS 16+ 的原生 API | 新增两个小文件，`QuickCullApp` 加一行 adaptor | 立即生效 |

只使用 UIKit 和 SwiftUI 原生 API，不引入第三方库。

## 2. 组件与边界

### 2.1 `OrientationManager`（新文件 `QuickCull/Shared/OrientationManager.swift`）

保存当前允许的方向掩码，并负责通知系统。替换掉 VideoCleanupView.swift 末尾原来的 `OrientationManager`。

```swift
import UIKit

/// Holds the interface orientations the app currently allows and asks UIKit to re-evaluate when
/// they change. AppDelegate reads `supportedOrientations`; ContentView writes it via `update(to:)`.
final class OrientationManager {
    static let shared = OrientationManager()
    private(set) var supportedOrientations: UIInterfaceOrientationMask = .portrait

    /// Orientation rule for the app: the video tab may rotate, everything else stays portrait.
    static func mask(hasAccess: Bool, isVideoTab: Bool) -> UIInterfaceOrientationMask {
        hasAccess && isVideoTab ? .allButUpsideDown : .portrait
    }

    func update(to mask: UIInterfaceOrientationMask) {
        guard mask != supportedOrientations else { return }
        supportedOrientations = mask
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            scene.keyWindow?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            // Leaving the video tab while in landscape: rotate back right away instead of
            // waiting for the user to turn the device. Harmless when already portrait.
            if mask == .portrait {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { error in
                    #if DEBUG
                    print("Orientation update failed: \(error)")
                    #endif
                }
            }
        }
    }
}
```

说明：
- 项目设置了 `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`，这些类型默认在主线程上，不需要额外标注。
- 不再标记 `@Observable`：没有视图需要观察这个掩码。
- 掩码变为 `.portrait` 时，不判断当前方向，直接调用 `requestGeometryUpdate(.portrait)`。已经是竖屏时，这个调用没有副作用。这样不需要读取当前界面方向：`scene.interfaceOrientation` 在新系统上已弃用，替代属性 `effectiveGeometry` 又不支持 iOS 18。
- 进入视频 Tab（掩码变宽）时只调用 `setNeedsUpdateOfSupportedInterfaceOrientations()`，系统按设备当前方向旋转，不主动强制横屏（PRD R1）。
- `requestGeometryUpdate` 的 errorHandler 只在 DEBUG 下打印日志，不提示用户。

### 2.2 `AppDelegate`（新文件 `QuickCull/AppDelegate.swift`）

```swift
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        OrientationManager.shared.supportedOrientations
    }
}
```

`QuickCullApp` 新增 `@UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate`。
系统取 AppDelegate 返回值和 Info.plist 的交集。初始值 `.portrait` 保证冷启动时为竖屏（PRD R4）。

### 2.3 方向的唯一控制点：`ContentView`

不再依靠视频页的 `onAppear` / `onDisappear` 设置方向，改由 `ContentView` 根据 `selectedTab` 和 `permissionManager.hasAccess` 计算：

```swift
.onChange(of: orientationMask, initial: true) { _, mask in
    OrientationManager.shared.update(to: mask)
}

private var orientationMask: UIInterfaceOrientationMask {
    OrientationManager.mask(hasAccess: permissionManager.hasAccess, isVideoTab: selectedTab == .videos)
}
```

`UIInterfaceOrientationMask` 是 `OptionSet`，满足 `Equatable`，可以用于 `onChange`。

理由：
- 弹出 sheet、alert 或分享面板时，`selectedTab` 不变，方向规则也不变（PRD R5）。用 `onDisappear` 的话，在 TabView 内的触发时机不可控。
- 方向规则集中在一个纯函数 `OrientationManager.mask(...)` 中，可以写单元测试。
- 失去相册权限、回到权限页时，掩码自动变回竖屏。

因此要从 VideoCleanupView.swift 删除：`.supportedOrientations(.all)` 这一行，以及文件末尾的 `SupportedOrientationsModifier`、`extension View { supportedOrientations }` 和旧的 `OrientationManager`。全仓库没有其他调用方（已用 grep 确认）。

### 2.4 视频页控件显示规则：`VideoChromePolicy`（新文件 `QuickCull/Features/VideoCleanup/VideoChromePolicy.swift`）

```swift
/// Which controls the video page shows. Landscape (compact height) is immersive by default:
/// only the navigation bar and the video remain. Tapping the video (fullscreen) hides the
/// navigation bar too. The empty state always keeps the bottom bar and tab bar so the user can
/// switch scope or tab.
struct VideoChrome: Equatable {
    let showsNavigationBar: Bool
    let showsProgressAndBottomBar: Bool
    let showsTabBar: Bool

    static func resolve(isFullscreen: Bool, isCompactHeight: Bool, hasVideos: Bool) -> VideoChrome {
        guard hasVideos else {
            return VideoChrome(showsNavigationBar: !isFullscreen,
                               showsProgressAndBottomBar: true,
                               showsTabBar: true)
        }
        let showsControls = !isFullscreen && !isCompactHeight
        return VideoChrome(showsNavigationBar: !isFullscreen,
                           showsProgressAndBottomBar: showsControls,
                           showsTabBar: showsControls)
    }
}
```

规则表（有视频时）：

| 状态 | 导航栏 | 进度条 + 底部栏 | Tab 栏 |
|---|---|---|---|
| 竖屏 | 显示 | 显示 | 显示 |
| 竖屏 + 全屏 | 隐藏 | 隐藏 | 隐藏（新增） |
| 横屏 | 显示 | 隐藏 | 隐藏 |
| 横屏 + 全屏 | 隐藏 | 隐藏 | 隐藏 |

空状态（没有视频）：底部栏和 Tab 栏始终显示。导航栏仍然跟随 `isFullscreen`，保持现有行为（PRD Out of Scope 中记录的已知问题）。

### 2.5 `VideoCleanupView` 的改动（只动横屏相关部分）

- 新增 `@Environment(\.verticalSizeClass) private var verticalSizeClass`。
- 新增计算属性 `chrome: VideoChrome`，参数为 `isFullscreen`、`verticalSizeClass == .compact`、`viewModel?.isLoaded == true && session.totalCount > 0`。
- `.toolbar(isFullscreen ? .hidden : .automatic, for: .navigationBar)` → 改为根据 `chrome.showsNavigationBar`。`navigationTitle` 同理。
- 新增 `.toolbar(chrome.showsTabBar ? .automatic : .hidden, for: .tabBar)`。视频页在 Tab 内的 `NavigationStack` 根部，iOS 18 支持这样隐藏 Tab 栏。
- `videoContent` 中两处 `if !isFullscreen` → `if chrome.showsProgressAndBottomBar`。
- `emptyContent` 不变（始终显示底部栏）。
- 删除 `.supportedOrientations(.all)` 和文件末尾三段旧定义（见 2.3）。
- 不动：`shareErrorMessage`、分享按钮、分享 alert、`.task`、手势、`isPlaying` 逻辑。

视频区域：`VideoPlayerView` 包装的是 `AVPlayerViewController`，默认按原比例完整显示视频（resizeAspect），控件隐藏后它会占满 VStack 剩余空间，不需要计算尺寸（PRD R6）。黑色背景已经 `ignoresSafeArea()`。视频区域本身留在安全区内，避免刘海和灵动岛遮挡画面；如果 Mac 上验证后想让画面延伸到刘海区域，再单独调整。

`isFullscreen` 在旋转时保持不变：横屏时进入全屏，转回竖屏后仍为全屏，再点击一次恢复。行为一致，可以接受。

## 3. 数据流

```
用户切换 Tab / 权限变化
  → ContentView.selectedTab / hasAccess 变化
  → orientationMask 变化（纯函数）
  → OrientationManager.update(to:)
       ├─ 保存掩码
       ├─ rootViewController.setNeedsUpdateOfSupportedInterfaceOrientations()
       │    → 系统调用 AppDelegate.application(_:supportedInterfaceOrientationsFor:) 读取掩码
       └─ 掩码为 .portrait 时 requestGeometryUpdate(.portrait) → 立即转回竖屏

设备旋转
  → 系统读取 AppDelegate 返回的掩码 → 允许则旋转
  → SwiftUI verticalSizeClass 变化 → VideoChrome.resolve(...) → 控件显示或隐藏
```

`CullSession` 不参与以上任何流程（PRD R11）。

## 4. 兼容性与风险

- **iPad**：多任务开启时系统忽略 App 的方向限制，照片页可能横屏；iPad 横屏时垂直尺寸类别为 regular，视频页沿用竖屏布局。已在 PRD Out of Scope 中记录。
- **`setNeedsUpdateOfSupportedInterfaceOrientations` 的调用对象**：SwiftUI 的根视图控制器是系统内部的 hosting controller。在根视图控制器上调用是 Apple 文档推荐的做法。如果 Mac 上验证发现进入视频 Tab 后不随设备旋转，备选方案是同时对 `rootViewController` 的 `presentedViewController` 链上的控制器调用。
- **AVPlayerViewController 自带的全屏按钮**：`showsPlaybackControls = true` 时，AVKit 可能显示自己的全屏按钮。它会以模态方式弹出全屏播放器，并自行处理方向。不在本任务修改，验证时留意即可。
- **弃用 API**：方案没有使用 `UIDevice.setValue(_:forKey: "orientation")` 这种私有写法，也没有用 `scene.interfaceOrientation`。
- **API 细节未经编译验证**：本机没有 Swift 工具链，上面的签名凭文档记忆写成，以 Xcode 编译结果为准。

## 5. 回滚

改动集中在 2 个新文件 + 1 个新测试文件 + `QuickCullApp`、`ContentView`、`VideoCleanupView` 的少量行。回滚方法：删除新文件，并只还原这三个文件中横屏相关的 hunk（VideoCleanupView.swift 用 `git checkout -p` 逐块选择，避免影响分享改动）。
