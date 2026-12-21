# 技术设计：收藏写回系统照片库

## 1. 数据流

```
用户双击照片
  → PhotoCleanupView.onTapGesture(count: 2)
  → PhotoCleanupViewModel.toggleFavorite()  (async)
      1. 读取当前照片的收藏状态：favoriter.isFavorite(identifier:)
      2. 取反得到目标值
      3. favoriter.setFavorite(target, forIdentifier:)  (协议，生产为 SystemPhotoFavoriter)
           → PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest(for: asset).isFavorite = target }
      4. 成功：更新 isCurrentPhotoFavorite；若目标是收藏则 favoriteAnimationTrigger += 1
      5. 失败：favoriteFailure = .favorite / .unfavorite（不改显示状态）
  → PhotoCardView 观察 isCurrentPhotoFavorite（角标）与 favoriteAnimationTrigger（心形动画）
  → PhotoCleanupView 观察 favoriteFailure 并弹 alert

照片切换（load / swipe / undo / scope / sort / PHChange）
  → syncDisplayedPhoto()
      → refreshFavoriteState()：favoriter.isFavorite(identifier:) 重新读取系统库状态
      → updateCacheWindow()
```

收藏路径完全不触碰 `CullSession`，因此不会影响保留/待删除标记、计数、撤销历史与范围切换确认。

## 2. 模型层

### CullDecision

- 删除 `.favorited` case 与其 `storageValue` / `init?(storageValue:)` 分支。
- `init?(storageValue: "favorited")` 落入 `default: return nil`，由 `CullSession.restore` 的
  `guard let decision = CullDecision(storageValue: raw) else { continue }` 安全跳过，不影响同页其它标记。
- 进度文件版本不变（`currentVersion = 1`）。

### CullSession

- `keepCount` 改为只统计 `.keep`。
- `markCount = keepCount + deleteCount`（公式不变，口径随 `keepCount` 收窄）。
- 更新 `setDecision` 里「Keep and favorite changes are permanent」注释为仅 keep。
- 其它逻辑（撤销、reconcile、withheldMarks）不变。

## 3. 服务抽象

新增 `QuickCull/Services/PhotoFavoriting.swift`，对照 `PhotoDeleting.swift`：

```swift
@MainActor
protocol PhotoFavoriting {
    /// 读取系统照片库中该照片的 isFavorite。
    func isFavorite(identifier: String) -> Bool
    /// 写入 isFavorite，返回系统库是否保存成功。
    func setFavorite(_ isFavorite: Bool, forIdentifier identifier: String) async -> Bool
}

struct SystemPhotoFavoriter: PhotoFavoriting {
    // isFavorite: PHAsset.fetchAssets(withLocalIdentifiers:).firstObject?.isFavorite ?? false
    // setFavorite: PHAssetChangeRequest(for: asset).isFavorite = isFavorite
    //              + PHPhotoLibrary.shared().performChanges + withCheckedContinuation
}
```

- 返回 `Bool` 而非计数：收藏是单张布尔状态，没有「做了几件」的口径。
- 失败语义与 `DeletionResult.saved == false` 一致：系统只回答成功/失败，不解释原因；文案同时覆盖有限访问与系统未保存。
- 单测只注入 fake，绝不调用 `SystemPhotoFavoriter`，避免 `@MainActor` 套件里 `performChanges` 死锁（journal 教训）。

## 4. ViewModel

`PhotoCleanupViewModel` 新增：

- 注入：`favoriter: PhotoFavoriting`（显式参数，由 `PhotoCleanupView` 传入 `SystemPhotoFavoriter()`，与 `DeleteReviewView` 传 `SystemPhotoDeleter()` 一致）。
- 可观察状态：
  - `private(set) var isCurrentPhotoFavorite: Bool`：当前照片是否已收藏，唯一来源是对 `favoriter.isFavorite` 的读取与成功写入的结果。
  - `private(set) var favoriteAnimationTrigger: Int`：只有收藏方向成功时递增；用计数器而非 Bool，避免照片切换、外部库刷新时误播动画。
  - `private(set) var favoriteFailure: FavoriteFailure?`：写入失败，交视图弹 alert。
  - `private(set) var isUpdatingFavorite: Bool`：写入进行中守卫，避免连点并发写入。
- `init` 在已有 `currentIdentifier` 时（测试固定标识符、再次进入页面）立即从 `favoriter` 播种 `isCurrentPhotoFavorite`。
- `syncDisplayedPhoto()` 替换原 `updateCacheWindow()` 调用点：先 `refreshFavoriteState()` 再更新图片缓存窗口，覆盖 `loadPhotos`、`handleSwipe`、`undo`、`applyScope`、`applySortOrder` 与库变化回调。
- `toggleFavorite()` 改为 `async`：
  - 无当前照片或正在写入时直接返回。
  - 写入前重新读系统库状态再取反，保证「系统里原本已收藏 → 第一次双击是取消收藏」。
  - 写入成功后才改 `isCurrentPhotoFavorite`（显示跟系统库结果一致，不做乐观闪烁）；失败时若仍停在同一张照片则回读原值，并设置 `favoriteFailure`。
  - `await` 期间用户可能已滑到别的照片：完成回调只在自己仍是当前照片时改显示状态。
- `FavoriteFailure` 枚举：`.favorite` / `.unfavorite`，为 `Equatable`，方便单测断言；文案放在 View（与 `DeleteReviewView` 的 `DeleteOutcome` 分工一致）。

## 5. View 层

### PhotoCleanupView

- `.task` 构造 ViewModel 时传 `favoriter: SystemPhotoFavoriter()`。
- 双击手势在现有 `hasSeenGestureHint` 守卫之后改为 `Task { await vm.toggleFavorite() }`，保持「浮层未看过时双击只关闭浮层」。
- `PhotoCardView(asset:decision:isFavorite:favoriteAnimationTrigger:)`。
- 新增收藏失败 alert：绑定 `viewModel?.favoriteFailure`，标题「无法收藏」/「无法取消收藏」，正文说明系统未保存并提示有限访问模式下先授权访问该照片；按钮「好」调用 `clearFavoriteFailure()`。alert 挂在 ZStack 层级，与 NavigationStack 上的分享 alert 分离，避免多个 alert 互相覆盖。

### PhotoCardView

- 新增 `isFavorite: Bool`、`favoriteAnimationTrigger: Int` 两个入参。
- 决策角标与收藏角标并存：右上角 `VStack(alignment: .trailing)`，收藏角标在前、决策角标在后；两者互不替换（待删除 + 已收藏可同时出现）。
  - 决策角标：`photo.decisionBadge`（「已保留」/「待删除」）。
  - 收藏角标：`photo.favoriteBadge`（「已收藏」）。
  - 标识符分别挂在单个非交互 `Image`（`.accessibilityElement()`）上，容器不加标识符。
- `.onChange(of: favoriteAnimationTrigger) { triggerFavoriteAnimation() }` 接通心形动画；心形动画图片加 `.accessibilityHidden(true)`，不干扰 UI 测试查询。
- 角标容器与 photo.card 的 `.accessibilityElement(children: .contain)` 关系不变，两个角标仍可作为后代元素被查询。

## 6. 兼容性与回滚

- 旧进度文件：无需迁移。`"favorited"` 值被跳过；完整列表下下次写回会自然清除该条目；有限访问下 `withheldMarks` 原样保留，不破坏既有数据。
- 回滚：删除 `PhotoFavoriting.swift` 并还原 5 个源文件与测试即可；进度文件格式未变，新旧版本互读安全（旧版本会把 `"favorited"` 当合法值，但新版本不会再写出它）。
- 系统照片库：收藏是用户长期状态，回滚代码不会撤销已写入的系统收藏。

## 7. 测试策略

- 单测（Swift Testing，`@Suite @MainActor`）：
  - 新增 `FakePhotoFavoriter`（内存 `Set<String>` 模拟系统库状态、可切换 `succeeds`、记录写入请求）。
  - `PhotoCleanupViewModelTests` 覆盖：写入成功/取消收藏/系统库已收藏、失败与 alert 状态、清除失败、动画触发器、与 session 标记/计数/撤销/范围切换确认互不影响、切换照片/撤销后刷新收藏状态、无照片忽略。
  - 清理 `.favorited`：`CullSessionTests`、`CullProgressStoreTests`、`CullSessionRestoreTests`、`DeletedIdentifiersTests`、`ScopeSwitchTests`、`SortOrderTests`。
- UI 测试（XCTest）：
  - `QuickCullUITests.testDoubleTapFavoritesCurrentPhoto`：改用 `photo.favoriteBadge`；开始时若已有收藏先清掉（模拟器照片库状态跨测试保留），收藏后断言角标出现、label 为「已收藏」、不产生决策角标、保留/待删除计数仍为 0，最后再次双击取消收藏恢复原状。
  - `GestureUITests.testFavoriteDoesNotEnterUndoHistory`：同样改用新标识并做状态归一；断言收藏后没有 `toolbar.undo`；结束恢复取消收藏。
- 不新增走系统授权框的 UI 测试（遵循质量规范）；有限访问失败路径仅用 fake 单测覆盖。
