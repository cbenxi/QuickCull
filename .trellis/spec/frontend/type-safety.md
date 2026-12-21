# Type Safety

> Swift type-safety conventions in QuickCull.

---

## Overview

Swift 5 language mode, iOS 18 deployment target, `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`,
`SWIFT_APPROACHABLE_CONCURRENCY = YES`. Types are strong value types; no third-party validation
libraries.

---

## Conventions

### Enums for closed sets

Decisions, actions, scopes, sort orders and failure kinds are enums, not strings or booleans:

```swift
enum CullDecision: String, Codable { case keep, delete }
enum FavoriteFailure: Equatable { case favorite, unfavorite }
```

When an enum is persisted and a new case may be added later, decode leniently: an unknown value
is skipped (per-mark) or falls back to a default (e.g. `CullSortOrder`), never fails the whole
record.

### `nonisolated` for pure value types used in tests

Under default MainActor isolation, a value type's synthesized `Equatable` conformance is
main-actor isolated. Pure values compared with swift-testing `#expect` are marked `nonisolated`:

```swift
nonisolated enum FavoriteFailure: Equatable { … }
```

### Identifiers

Photo identifiers are `String` (`PHAsset.localIdentifier`). They are never user-visible and are
persisted as strings so unknown entries can be skipped individually.

### Optionals over sentinels

Absence is `nil` (no failure, no scope, no saved progress), not an empty string or `-1`.

### Avoid implicit conversions

No `Any`, no `[String: Any]` outside UIKit/PhotoKit callbacks. Persisted JSON is modelled with
`Codable` structs (`CullProgressFile`, `CullProgressRecord`).
