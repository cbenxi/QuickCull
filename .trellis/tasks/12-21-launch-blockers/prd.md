# 补齐上线阻断项：App 图标、隐私清单与权限文案

## Goal

补齐 App Store 提审的代码侧阻断项：1024 应用图标、隐私清单 `PrivacyInfo.xcprivacy`、中文相册权限说明文案。

## Requirements

- R1 App 图标：`AppIcon.appiconset` 提供 1024×1024 PNG，无透明通道、无圆角（系统自动裁切），适配 iOS 单尺寸槽位；`Contents.json` 与图片文件名对应。
- R2 隐私清单：在 App target 内新增 `PrivacyInfo.xcprivacy`，声明 `NSPrivacyAccessedAPICategoryUserDefaults`，理由 `CA92.1`；`NSPrivacyTracking` 为 false，不收集数据。
- R3 权限文案：`INFOPLIST_KEY_NSPhotoLibraryUsageDescription` 改为中文，与 App 中文界面一致；Debug/Release 两处配置一致。

## Acceptance Criteria

- [x] AC1 `QuickCull/Assets.xcassets/AppIcon.appiconset/` 含 1024×1024 PNG，`Contents.json` 的 universal iOS 槽位引用该文件；图片为 RGB 不透明。
- [x] AC2 `QuickCull/PrivacyInfo.xcprivacy` 存在且为合法 plist，包含 UserDefaults / CA92.1 声明；构建产物中包含该文件。
- [x] AC3 `project.pbxproj` 两处 `INFOPLIST_KEY_NSPhotoLibraryUsageDescription` 均为中文。
- [x] AC4 `xcodebuild` 编译通过，现有单测不回归。

## Notes

- 签名、Bundle ID、隐私政策与商店物料属于外部准备项，不在本任务范围。
