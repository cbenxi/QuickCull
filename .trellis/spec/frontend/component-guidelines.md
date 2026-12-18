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

(To be filled by the team)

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
