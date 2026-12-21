# Directory Structure

> How SwiftUI UI code is organized in this project.

---

## Directory Layout

```
QuickCull/
├── ContentView.swift          Root TabView (Photos / Videos)
├── Features/<Feature>/        One folder per feature
│   ├── <Feature>View.swift
│   ├── <Feature>ViewModel.swift   when the feature has state
│   └── supporting views           (PhotoCardView, LivePhotoView, VideoPlayerView, …)
├── Shared/                    Cross-feature UI and helpers
│   ├── SwipeGestureModifier.swift   four-direction swipe
│   ├── CullBottomBar.swift
│   ├── GestureHintOverlay.swift
│   ├── FirstTapCatcher.swift        window-level tap catcher for the hint
│   └── OrientationManager.swift
├── Views/                     App-level views (PermissionView)
└── Assets.xcassets/           AppIcon, AccentColor
```

UIKit bridges are wrapped in `UIViewRepresentable` / `UIViewControllerRepresentable` inside the
feature that needs them (`LivePhotoView`, `VideoPlayerView`).

---

## Rules

- Views are thin: state and decisions live in the feature's `@Observable` view model or in
  `CullSession`.
- App-wide stores are injected from `QuickCullApp` through initializers; views do not create
  their own `TagStore`, `DeletionQuota`, `CullProgressStore` or `CullSession`.
- Reusable gesture/overlay behaviour goes in `Shared/`; feature-only components stay in the
  feature folder.
- Every interactive element a UI test needs gets a dot-separated `accessibilityIdentifier`
  (`<screen>.<element>`), see `component-guidelines.md`.
- UI copy is Chinese and lives inline; tests never locate elements by displayed text.
