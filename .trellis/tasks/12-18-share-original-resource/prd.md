# 照片分享改为原始资源并在失败时提示

## Goal

修复 PRD 问题 2。照片和视频的分享入口目前可能静默失败，并且照片分享调用了一个没有实际作用的三元表达式。改为请求原始照片或视频资源，任何失败都给用户可见的提示。

来源：PRODUCT_REQUIREMENTS.md 第 8 节（分享功能）。

## Background

[ShareHelper.swift](QuickCull/Features/Share/ShareHelper.swift) 当前有三处问题：

1. 第 14 行 `input?.fullSizeImageURL ?? (asset.mediaType == .video ? nil : nil)` 中，三元表达式两个分支都是 `nil`，没有实际作用。
2. 图片分支拿不到 URL 时直接 `return`，用户看不到任何反应。
3. 视频分支 `requestAVAsset` 没有拿到 `AVURLAsset` 时也直接 `return`。`PHImageManager.requestAVAsset` 的错误参数被忽略。

调用方是 [PhotoCleanupView.swift](QuickCull/Features/PhotoCleanup/PhotoCleanupView.swift) 第 67 行和 [VideoCleanupView.swift](QuickCull/Features/VideoCleanup/VideoCleanupView.swift) 第 48 行，两处都只传入当前 `PHAsset`。

## Requirements

- 图片分享使用原始照片数据，不使用缩略图或预览图。
- 视频分享使用原始视频文件，不使用低质量版本。
- 原始资源请求失败、拿不到文件或文件不可用时，向用户显示提示。
- 分享过程不得修改 `CullSession`，不得改变当前位置、标记或撤销记录。
- 允许从 iCloud 下载原始资源（网络访问允许），与现有 `isNetworkAccessAllowed = true` 一致。
- 不引入第三方 SDK。使用 Apple 原生 API（PhotoKit、UIActivityViewController）。

## Acceptance Criteria

- [ ] 照片分享的 `ShareHelper` 中不再包含 `asset.mediaType == .video ? nil : nil` 或任何等效的无效三元表达式。
- [ ] 照片分享使用原始资源，不使用缩略图或预览图。
- [ ] 视频分享使用原始视频文件。
- [ ] 任一分享路径失败时，界面显示提示，提示文字包含失败原因的简短说明。
- [ ] 失败不会静默返回，不会影响当前清理状态。
- [ ] 成功时仍弹出 `UIActivityViewController`，行为与之前一致。
- [ ] 通过 Mac 上 Xcode 编译（`Scripts/run-tests.sh` 或等效命令）。
- [ ] 在模拟器中分别验证照片分享、视频分享、以及失败时的提示。

## Decisions

- 失败提示形式：SwiftUI `alert`。（用户确认）
- 失败提示文案：照片"无法获取原始照片，请稍后重试"，视频"无法获取原始视频，请稍后重试"。（用户确认实施时一并接受）
- iCloud 下载失败与资源不可用统一使用同一文案，不再区分。

## Out of Scope

- 视频横屏（PRD 问题 3）。
- 分享前的确认或分享后的清理状态变化。
- 修改 `PhotoCleanupView` 或 `VideoCleanupView` 的布局。

## Notes

- 这是小改动，只涉及 `ShareHelper.swift` 和两处调用方的提示展示，PRD-only 即可。
- Windows 上无法编译，验证需在 Mac 上完成。
