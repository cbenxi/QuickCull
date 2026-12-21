# Database Guidelines

> Data access patterns and conventions for this project.

---

## Overview

QuickCull has no database. Its data layer is **PhotoKit**, read through
[`PhotoLibraryService`](../../../QuickCull/Services/PhotoLibraryService.swift), plus two small
local stores for the app's own state:

| Store | Backing | Holds |
|---|---|---|
| `PhotoLibraryService` | PhotoKit (`PHAsset`, `PHAssetCollection`) | The photos themselves — never copied or cached |
| `CullProgressStore` | JSON file in Application Support | Clean-up marks, position, scope, sort order |
| `TagStore` | `UserDefaults` | Per-photo tags |
| `DeletionQuota` | `UserDefaults` | Lifetime deletion count against the free allowance |

**Pick a store by lifetime, not by convenience.** `CullProgressStore` is marked
`isExcludedFromBackup`, because its keys are `localIdentifier`s that are reassigned when a user
restores to a new phone — backing them up would restore marks that point at nothing. State that
*should* follow the user to a new device must not live in that file. `DeletionQuota` is the worked
example: it is a count of what the user has spent, it has to survive a new phone, and so it goes in
`UserDefaults` even though it is written on the same code path as the progress file.

**One store instance, owned at the top.** Stores that represent app-wide state (`TagStore`,
`CullProgressStore`, `ScopeCatalogStore`, `DeletionQuota`) are created once in `QuickCullApp` and
passed down. Do not let a view construct its own — two pages would then count separately, and a
sheet would reset the value every time it opened. If a convenience initializer exists that builds a
store inline, delete it: the next caller will reach for it and the split will be silent.

---

## Query Patterns

### One pass, not one query per group

Counting or grouping assets happens in a single `enumerateObjects` pass over a fetch result that
was already needed. Never issue one fetch per group.

```swift
// Right — one pass over assets already on hand.
var counts: [Int: Int] = [:]
assets.enumerateObjects { asset, _, _ in
    guard let date = asset.creationDate else { return }
    counts[calendar.component(.year, from: date), default: 0] += 1
}

// Wrong — one PhotoKit query per year, just to draw a list.
for year in years { _ = service.fetchAssets(inYear: year, ...) }
```

`ScopeCatalog.yearBuckets(of:)` is the reference implementation.

### Counting is cheap, loading is not

`PHFetchResult.count` does not read assets into memory, so counting an album per page is fine.
`estimatedAssetCount` is **not** a substitute: it is `NSNotFound` for most smart albums.

### Always pass a media type when a page asks

`fetchAssets(in:mediaType:)` with a nil media type counts an album's videos towards the photo page
and vice versa. Any caller that represents one page must pass `.image` or `.video`.

### Cache what a sheet needs, and invalidate on `PHChange`

Per-page catalogs are cached in `ScopeCatalogStore` and dropped wholesale when `PhotoLibraryObserver`
reports a library change. Do not re-fetch album lists on every sheet presentation.

---

## Persisted Format Changes

The progress file is versioned and decoded **section by section**, so one corrupt section does not
cost the other its data. When extending a persisted model:

- **Add optional fields only.** A new `var year: Int?` decodes to nil in files written before it
  existed, and no migration code is needed as long as no older value can be misread as the new
  case.
- **Check that old data cannot reach the new branch.** `CullScope.year` is safe because a file
  written earlier can never carry `kind == .year`.
- **Never let a decoder fail the whole restore over one unknown value.** `CullDecision` skips
  storage values it does not recognise, which is how `.favorited` left the enum (favorites now
  live in the system photo library, PRD 5.5) without a file migration: older files still load and
  that entry is skipped on restore.

---

## Common Mistakes

### Common Mistake: assuming a PhotoKit constant exists because the feature does

**Symptom**: `error: type 'PHAssetCollectionSubtype' has no member 'smartAlbumRecentlyDeleted'`.

**Cause**: 最近删除 is visible in the Photos app, so it is natural to assume PhotoKit names it. It
does not. The public SDK defines 21 `SmartAlbum` subtypes (200–220) and none of them is Recently
Deleted; PhotoKit does not return that album from `fetchAssetCollections` at all. The same holds
for the `.moment` collections, which were removed in iOS 13 — there is no year-based collection to
fetch, which is why a year scope has to be expressed as a `creationDate` predicate.

**Fix / Required pattern**: Before filtering or fetching a collection you have only seen in the
Photos app UI, confirm the constant exists:

```bash
grep -n "SmartAlbum" \
  "$(xcrun --sdk iphonesimulator --show-sdk-path)/System/Library/Frameworks/Photos.framework/Headers/PhotosTypes.h"
```

**Why it matters beyond the compile error**: a requirement to "filter out 最近删除" looks unmet
when there is no code filtering it. Leave a comment at the exclusion site saying the API already
guarantees it — otherwise the next reader adds a case for a constant that does not exist.

> **Do not try to verify PhotoKit behaviour from the unit-test target.** Its host has no photo
> authorization, and `xcrun simctl privacy grant` does not survive the reinstall that `xcodebuild
> test` performs, so every fetch returns empty — indistinguishable from "this collection does not
> exist". Check the SDK headers instead, or verify in the running app.

### Common Mistake: a store registers a library observer in its initializer

**Symptom**: the system photo-permission alert appears the instant the app launches, before the
in-app explanation screen gets to render. In UI tests the damage is worse and well disguised:
XCUITest's default interruption handler answers the unexpected alert by tapping **不允许**, the
simulator remembers that denial, and every subsequent test in the run skips with "Photo access is
denied on this simulator" — a wall of skips whose first cause is many tests earlier.

**Cause**: `PHPhotoLibrary.shared()` is not a passive accessor. Touching it on a library whose
status is `.notDetermined` raises the system prompt on its own — no `requestAuthorization` call
needed. `PhotoLibraryObserver.init` calls `PHPhotoLibrary.shared().register(self)`, so any object
that builds an observer in its own `init` asks for permission as a side effect. `ScopeCatalogStore`
is a `@State` on the `App`, i.e. constructed during launch, which is how one `init` defeated the
whole deliberate permission-timing design.

**Fix / Required pattern**: Stores built at launch must not reach for the photo library in `init`.
Split registration into an explicit idempotent call and make the access gate invoke it:

```swift
func startObservingLibrary() {
    guard observesLibrary, libraryObserver == nil else { return }
    libraryObserver = PhotoLibraryObserver { [weak self] _ in
        Task { @MainActor in self?.invalidate() }
    }
}

// ContentView
.onChange(of: permissionManager.hasAccess, initial: true) { _, hasAccess in
    guard hasAccess else { return }
    catalogStore.startObservingLibrary()
}
```

Observers owned by a cleanup page's view model are fine as they are: that page only exists after
access was granted.

**Guard it with a test**, because the symptom is far from the cause:

```swift
@Test func creatingTheStoreDoesNotRegisterALibraryObserver() {
    #expect(ScopeCatalogStore().isObservingLibrary == false)
}
```

**Reading the failure next time**: when a UI run shows many skips and only the last suite fails,
read the *first* skipped test's trace, not the failing one. The line `Default interruption handler
attempting to dismiss alert by tapping "不允许"` names the real culprit.


### Common Mistake: one path guards against limited access and its twin does not

**Symptom**: under `.limited` photo access, marks the user made vanish for good. Narrowing the
selection in the system picker drops the marks of the photos that went out of view, and widening
it again does not bring them back. Nothing crashes and no test fails.

**Cause**: `PHAsset` fetches under `.limited` return only the user's current selection, so
"not in the fetch result" means *either* "deleted" *or* "not selected" — and the two are
indistinguishable. Code that prunes saved state against a fetch result must therefore ask whether
the listing is complete before trusting it:

```swift
static func libraryListingIsComplete() -> Bool {
    PHPhotoLibrary.authorizationStatus(for: .readWrite) != .limited
}
```

The trap is that this reconciliation usually happens in **more than one place** — once at cold
start and once per `PHChange` while the app runs. Guarding only the cold-start path looks correct
in review and in tests, because the in-run path is only reachable by changing the selection
mid-session (`PHPhotoLibrary.shared().presentLimitedLibraryPicker(...)`, offered in `SettingsView`).
`CullSession.adoptRestored` was guarded; `CullSession.reconcile` was not, and silently wrote the
pruned set to disk.

**Fix / Required pattern**: when you add a completeness guard, grep for every other place that
filters persisted state against a fetch result and give each the same guard. Pruned-but-untrusted
entries go to a holding field (`withheldMarks`) that later writes carry back out unchanged, so a
run never erases state for a photo it was not allowed to see.

Pass the flag as a defaulted parameter rather than reading authorization inside the method:

```swift
func reconcile(previous: [String], current: [String],
               prunesMissingMarks: Bool = CullSession.libraryListingIsComplete()) { ... }
```

That doubles as the test seam — otherwise the test depends on the simulator's live permission
state, and silently changes meaning if the device is ever left in limited mode.

**Where the guard must *not* apply**: an action the user explicitly confirmed. A scope switch asks
"clear N marks?" first, so `reset()` clears the withheld marks too. Keeping them would both defy
that confirmation and re-parent an album's hidden marks onto whatever scope comes next, since the
writer files marks under the *current* scope.

**Prove the test earns its place**: temporarily revert the guard and confirm the new test fails,
then restore it. A test written after the fix can pass for the wrong reason.
