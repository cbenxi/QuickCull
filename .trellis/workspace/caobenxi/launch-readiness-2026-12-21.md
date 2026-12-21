# QuickCull 待开发清单与上线评估

**日期**：2026-12-21
**分支**：`feature/library-change-refresh`（最新提交 `a93f851`，已推送）
**代码规模**：QuickCull 42 个 Swift 文件、约 4,773 行；自动测试约 292 项（单测约 249、UI 测试 43）
**注意**：当前开发机为 Windows，无 Xcode，以下「待验证」项均需在 Mac 上完成。

---

## 1. 当前状态：四项 12-21 任务代码已完成，待 Mac 验证后归档

| Trellis 任务 | 内容 | 验证重点 / 已知风险 |
|---|---|---|
| `12-21-favorites-system-library` | 收藏写回系统照片库（`PHAsset.isFavorite`），不再作为清理会话决策；角标 + 心形动画；写入失败提示 | 单测 `PhotoCleanupViewModelTests` 新增约 18 条；UI 测试改用 `photo.favoriteBadge` 并用 `clearFavoriteOnCurrentPhoto` 清残留；收藏失败 alert 与分享失败 alert 是否共存正常 |
| `12-21-gesture-hint-tap-anywhere` | 手势提示浮层：任意位置首个点击只关闭浮层、不触发底层控件；第一次滑动仍既关浮层又生效 | window 级 `UITapGestureRecognizer` 与 `UITabBar` 的仲裁；`AVPlayerViewController` 是否抢走视频区点击；工具栏/底栏点击后不打开 Sheet 的 UI 用例 |
| `12-21-gesture-hint-test-coverage` | 补齐浮层 AC5（冷启动不再出现，新 `-UITestOnboardingSuite`）与 AC7（空状态不出现，新 `-UITestEmptyLibrary`） | `GestureHintUITests` 共 10 条；冷启动用例依赖 `UserDefaults` suite 落盘时序；`QuickCullApp.makeOnboardingFlags(arguments:)` 的解析逻辑 |
| `12-21-test-hygiene-swift6-warnings` | `adoptRestored` 全部显式传 `prunesSavedMarks`；清理 36 条 Swift 6 警告 | `nonisolated enum CullDecision` / `FavoriteFailure` 的写法是否被你的 Xcode 接受（备选：`nonisolated extension` 声明一致性）；`reconcile` 显式传 `prunesMissingMarks` 的调用点 |

## 2. Mac 验证收尾清单

- [ ] 编译通过（重点：`nonisolated enum` 语法）
- [ ] 独占跑一次全量：`./Scripts/run-tests.sh`（231 单测 + 38 UI 是 12-19 的基线，本次有新增；模拟器需独占，避免并发不稳定）
- [ ] 手测浮层：点进度条 / 底部栏 / 工具栏 / 照片外空白均只关浮层；视频页同样生效
- [ ] 手测收藏：双击写回系统「个人收藏」；有限访问下写入失败有提示；取消收藏正常
- [ ] 归档任务遗留的人工验证 AC17 / AC18（归档任务 `12-20-scope-sheet-redesign`）：
  - AC17：连开两次清理范围 Sheet，第二次无可感知延迟（缓存命中）
  - AC18：系统照片 App 删一张后重开 Sheet，张数已更新（缓存失效）
- [ ] 收尾 `00-bootstrap-guidelines`（仍 `in_progress`，`.trellis/spec/` 文档补全后归档）

## 3. 仍待开发项（均为产品暂缓/决策阻塞，非缺陷）

- **StoreKit 内购**：PRD 第 16 节第 8 条。额度显示（150 张免费）已实现；首个版本不启用收费闸门；一次性解锁（18 元）的购买/恢复购买未实现，待有用户量后评估启用。`DeletionQuota` 只做本地计数。
- **标签筛选 / 浏览**：PRD 第 16 节第 5 条明确暂缓。标签当前「只进不出」；重新考虑时应与日期、相册、视频类型筛选一并设计。
- **P2 后续迭代**：尚未确定具体功能，待真实用户反馈与竞品研究后再定。

PRD 第 16 节其余条目均已标注「已解决 / 已实现」，无其他已知功能缺口。

## 4. 上线评估

**结论：功能已达上线质量，但离 App Store 提审还差几项必补项，现在还不能直接提交。**

### 4.1 已达标的方面

- **P0 / P1 功能全部落地**（PRD 第 13 节共 10 项 P0 + 10 项 P1），收藏与手势提示两处缺口已在 `a93f851` 补上。
- **回归网完备**：约 290 项自动测试；安全删除走系统授权、撤销历史、进度持久化、有限访问不丢标记等边界均有专门用例。
- **隐私方向干净**：纯本地、无网络请求、无第三方 SDK、无广告；`PermissionView` 先解释后请求。

### 4.2 提交前必须补齐（阻断项，仓库中目前缺失）

1. **App 图标缺失**：`QuickCull/Assets.xcassets/AppIcon.appiconset/Contents.json` 只有槽位定义，没有任何图片文件（全仓库无 png/jpg）。App Store Connect 要求 1024×1024 图标；不补则无法提交，安装后也是空白图标。
2. **隐私清单缺失**：全仓库没有 `PrivacyInfo.xcprivacy`。`TagStore`、`DeletionQuota`、`OnboardingFlags` 使用 `UserDefaults`，属于 Apple Required Reason API，需声明 `NSPrivacyAccessedAPICategoryUserDefaults`，理由 `CA92.1`。其余用到的 API（FileManager 建目录、Photos 框架）不在清单内。
3. **权限说明文案语言错位**：`project.pbxproj` 中 `INFOPLIST_KEY_NSPhotoLibraryUsageDescription` 为英文，而 App UI 全为中文；中文用户会看到英文授权弹窗。应改为中文（多语言再用 `InfoPlist.strings` 本地化）。
4. **签名与 Bundle ID 未配置**：pbxproj 无 `DEVELOPMENT_TEAM`，Bundle ID 为 `com.quickcull.QuickCull`。归档前需在 Xcode 配 Team 并注册自有 Bundle ID。
5. **隐私政策与商店物料缺失**：仓库内无隐私政策 URL、截图、商店描述、README。App Store Connect 必填隐私政策链接与隐私标签。

### 4.3 上线前建议验证（非阻断）

- **四项新改动尚未编译**：本机不能跑 Xcode，需 Mac 上编译 + 全量测试（见第 2 节）。
- **真机大规模照片库 + iCloud 占位图**：自动化只在模拟器塞了 8 张 HEIC；PRD 14.1 的流畅性要求需真机几千张实测。
- **iPad 声明了支持但未验证**：`TARGETED_DEVICE_FAMILY = "1,2"`，UI 测试只在 iPhone 模拟器跑。要么补 iPad 验证，要么首发只声明 iPhone。
- **最低系统 iOS 18.0**：覆盖不到更老机型，确认是有意的取舍。
- **额度文案**：首版按 PRD 不启用收费闸门，但待删除页显示「免费额度剩余 X 张」且用完不拦截；提审前过一遍文案，避免被误解为坏掉的付费墙。
- **无 CI**：发布前手动跑一次 `Scripts/run-tests.sh` 全量即可。

### 4.4 建议下一步顺序

1. Mac 上编译 + 跑全量测试 + 手测，归档四项 12-21 任务与 `00-bootstrap-guidelines`。
2. 建任务补齐 4.2 的阻断项（图标、隐私清单、权限文案为代码侧可做项；签名、隐私政策、截图需你在 Apple / 外部准备）。
3. TestFlight 或真机大库 smoke，确认无阻断面问题。
4. 提交 App Store 审核。
