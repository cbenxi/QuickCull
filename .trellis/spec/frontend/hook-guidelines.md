# Hook Guidelines

> SwiftUI has no hooks; this file covers the equivalents used in QuickCull: reusable view
> modifiers, helper components and async work started from views.

---

## Overview

Reusable UI behaviour is packaged as `ViewModifier`s or small `View` helpers in `QuickCull/Shared/`
or inside the owning feature, not as free functions sprinkled through views.

---

## Patterns

### View modifiers for reusable gestures/behaviour

```swift
// QuickCull/Shared/SwipeGestureModifier.swift — four-direction swipe, used by photo and video pages
content.applySwipeGesture { direction in … }
```

### Async work from a view

- Long-running loads (photo library scan, image requests, favorite writes) are started from the
  view model, guarded so they run once (`isLoaded`, `isUpdatingFavorite`), and update observable
  state on the main actor.
- Cancellation-sensitive work (image loading) keeps the `PHImageRequestID` and cancels the
  previous request in `onDisappear` / on reuse (`PhotoCardView`).
- PhotoKit callbacks that need to hop to the main actor use `Task { @MainActor in … }`.

### UIKit bridges

Wrap in `UIViewRepresentable` / `UIViewControllerRepresentable` with a `Coordinator` when
delegates are needed. Keep the representable inside the feature folder that uses it.

---

## Naming

- Modifier types end in `Modifier` (`SwipeGestureModifier`, `ScopeSwitchModifier`).
- Policy helpers are plain enums/structs with pure functions (`ScopeSwitchPolicy`,
  `VideoChromePolicy`) so they can be unit-tested without a view.
