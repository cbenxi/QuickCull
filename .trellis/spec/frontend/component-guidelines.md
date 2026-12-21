# Component Guidelines

> How components are built in this project.

---

## Overview

SwiftUI views are small structs. A feature's screen view composes supporting views from the same
folder and owns its `@Observable` view model via `@State`. Dependencies (stores, services) are
passed in through initializers, never looked up globally.

---

## Component Structure

```swift
struct SomeView: View {
    @State private var viewModel: SomeViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack { … }
    }
}
```

- Sub-views that need their own state (image handles, animation flags) are separate `View`
  structs in the same feature folder (`PhotoCardView`, `LivePhotoView`, `VideoPlayerView`).
- UIKit is bridged only when SwiftUI cannot do the job, via `UIViewRepresentable` /
  `UIViewControllerRepresentable`.
- UI copy is Chinese, inline. Shared styling uses system colors (`.systemBackground`, `.tint`,
  `.secondary`) rather than a custom design system.

---

## Props Conventions

- Views take their dependencies and callbacks as `let` properties or closures
  (`onFailure: @escaping (String) -> Void`).
- Mutable child state is passed with `@Binding` (e.g. `LivePhotoView.isPlaying`).
- Pure policy logic lives in plain types (`ScopeSwitchPolicy`, `VideoChromePolicy`), not inside
  views, so it can be unit-tested.

---

## Styling Patterns

- System fonts and semantic colors; SF Symbols for icons.
- Accessibility identifiers are dot-separated (`photo.favoriteBadge`, `scope.row.<id>`) and are the
  only way UI tests locate elements — see below.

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
a test. `DisclosureGroup` counts too: putting the identifier on the group hides every row inside
it. Hang it on the group's `label:` instead.

```swift
// Right — the label carries the id, the rows stay reachable.
DisclosureGroup(isExpanded: $isExpanded) {
    ForEach(albums) { albumRow($0) }
} label: {
    Text("系统相册").accessibilityIdentifier("scope.systemAlbums.toggle")
}
```

### Don't: expect an identifier to reach a segmented `Picker`'s segments

A segmented `Picker` renders its own segment controls. An `accessibilityIdentifier` on the `Picker`
collapses them into one element, and one on the `Text` inside the `ForEach` never reaches the
rendered segment — the test then finds neither.

Query segments by their label, and say why at both the view and the test:

```swift
// ScopeSelectionSheet.sortPicker carries no identifiers, by necessity.
let oldestFirst = app.buttons["最旧优先"].firstMatch
```

This is the one sanctioned exception to "never locate by displayed text". Everywhere else, an
identifier works and is required.

---

## Common Mistakes

<!-- Component-related mistakes your team has made -->

### Common Mistake: scrolling to a row before the data that creates it exists

**Symptom**: `ScrollViewProxy.scrollTo` silently does nothing for most targets. The one row that
renders before data arrives appears to work, so a UI test covering only that row passes.

**Cause**: Two mistakes compound. A `load()` on a parent view runs *after* the child `List`'s
`onAppear`, and even when the order is right, the `@State` it assigns is applied in a later
transaction. Either way `scrollTo` runs against a view tree that holds only the rows present at
first render, finds nothing, and is never retried. A collapsed `DisclosureGroup` hides its rows
the same way.

**Fix / Required pattern**: load inside the same `onAppear` that owns the scroll, expand any
group holding the target *before* scrolling, and defer the scroll one run loop turn:

```swift
.onAppear {
    guard !hasLoaded else { return }
    hasLoaded = true
    load()                       // also sets isSystemAlbumsExpanded
    scrollToSelection(proxy)     // DispatchQueue.main.async inside
}
```

**Why it is easy to miss**: nothing fails. There is no error, no log, and a human scrolling by
hand finds the row immediately.

### Common Mistake: a view copies observable state, then never sees it change

**Symptom**: An `@Observable` store is invalidated, but a sheet that is already open keeps showing
the old values until it is dismissed and reopened.

**Cause**: Reading a store imperatively (`catalog = store.catalog(for:))`) copies a value into
`@State`. Nothing the view *renders* touches the store, so observation never registers it as a
dependency, and clearing the store's cache changes nothing on screen.

**Fix / Required pattern**: keep the copy — it is what stops rows from shifting under the user —
and give the view something observable to react to. A monotonic counter bumped on every
invalidation is enough:

```swift
// ScopeCatalogStore
private(set) var generation = 0
func invalidate() { photos = nil; videos = nil; generation += 1 }

// The sheet
.onChange(of: catalogStore.generation) { _, _ in load() }
```

This also closes the race where a view reads the cache after the library changed but before the
queued invalidation runs.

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
