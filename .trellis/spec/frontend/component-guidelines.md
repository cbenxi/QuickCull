# Component Guidelines

> How components are built in this project.

---

## Overview

<!--
Document your project's component conventions here.

Questions to answer:
- What component patterns do you use?
- How are props defined?
- How do you handle composition?
- What accessibility standards apply?
-->

(To be filled by the team)

---

## Component Structure

<!-- Standard structure of a component file -->

(To be filled by the team)

---

## Props Conventions

<!-- How props should be defined and typed -->

(To be filled by the team)

---

## Styling Patterns

<!-- How styles are applied (CSS modules, styled-components, Tailwind, etc.) -->

(To be filled by the team)

---

## Accessibility

<!-- A11y requirements and patterns -->

### Convention: every interactive element carries an `accessibilityIdentifier`

**What**: Buttons, cards, and any element a UI test needs to find get an
`accessibilityIdentifier`. UI tests locate elements by identifier only — never by displayed text,
which is Chinese copy and changes freely.

**Naming**: dot-separated, `<screen>.<element>`, with a sub-path for nested UI.

| Identifier | Element |
|---|---|
| `toolbar.deleteReview` | Photo page toolbar entry |
| `video.toolbar.deleteReview` | Video page equivalent (`video.` prefix) |
| `deleteReview.confirm` / `deleteReview.done` | Sheet toolbar buttons |
| `deleteReview.thumbnail` | Grid thumbnail |
| `deleteReview.fullImage` | Full-size overlay |
| `deleteReview.fullImage.close` / `deleteReview.fullImage.unmark` | Buttons inside that overlay |

The video page mirrors the photo page's identifiers under a `video.` prefix, so the two screens
never collide.

### Don't: put an identifier on a container that holds interactive children

**Problem**:

```swift
// Don't do this — the buttons inside become unreachable.
ZStack {
    Color.black.ignoresSafeArea()
    Button("关闭") { onClose() }
        .accessibilityIdentifier("deleteReview.fullImage.close")
}
.accessibilityIdentifier("deleteReview.fullImage")
```

**Why it's bad**: Applying `accessibilityIdentifier` to a container makes SwiftUI treat the whole
subtree as a single accessibility element. The child buttons stop being separate elements, and
`app.buttons["deleteReview.fullImage.close"].tap()` fails with
`No matches found for ... Descendants matching type Button`. The view looks and behaves correctly
when tapped by a human, so this is only ever caught by a UI test.

**Instead**: hang the container's identifier on a non-interactive layer inside it — the backdrop —
and leave the interactive children as their own elements:

```swift
ZStack {
    Color.black
        .ignoresSafeArea()
        .accessibilityIdentifier("deleteReview.fullImage")   // backdrop carries the id
    Button("关闭") { onClose() }
        .accessibilityIdentifier("deleteReview.fullImage.close")
}
```

The same applies to any `VStack`/`HStack`/`ZStack` wrapper whose only purpose is to be findable by
a test.

---

## Common Mistakes

<!-- Component-related mistakes your team has made -->

### Common Mistake: Per-screen orientation flags that nothing reads

**Symptom**: A screen calls a custom `.supportedOrientations(.all)` modifier and sets a shared
`OrientationManager.supportedOrientations`, but the screen never rotates.

**Cause**: SwiftUI has no built-in hook to override `supportedInterfaceOrientations`. A flag only
takes effect when something UIKit actually asks reads it — an `AppDelegate` method or a
`UIViewController` override.

**Fix / Required pattern**: Control orientation through `UIApplicationDelegate` plus
`UIWindowScene.requestGeometryUpdate`:

- `OrientationManager` ([Shared/OrientationManager.swift](../../../QuickCull/Shared/OrientationManager.swift))
  holds the allowed mask. `AppDelegate` returns it from
  `application(_:supportedInterfaceOrientationsFor:)`, wired with
  `@UIApplicationDelegateAdaptor(AppDelegate.self)` in `QuickCullApp`.
- One view (`ContentView`) owns the rule via the pure function
  `OrientationManager.mask(hasAccess:isVideoTab:)` and writes it with
  `.onChange(of: orientationMask, initial: true)`.
- Changing the mask alone does not rotate the UI. Call
  `rootViewController.setNeedsUpdateOfSupportedInterfaceOrientations()` to re-evaluate, and
  `scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait))` to force portrait
  immediately when leaving a landscape-capable screen.
- Use `.allButUpsideDown`, not `.all`: iPhone's Info.plist mask has no upside-down portrait.
- Decide UI by size class (`verticalSizeClass == .compact`), not by reading a device orientation.

**Why**: Without both the delegate and the geometry request, a stale mask either does nothing or
leaves the app stuck in landscape after leaving the screen.
