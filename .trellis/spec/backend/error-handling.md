# Error Handling

> How failures are represented and surfaced in this project.

---

## Overview

There are no thrown error types crossing layer boundaries. Failures are modelled as values or
turned into user-facing strings at the edge:

- **Photo library operations return a result value.** `PhotoDeleting.delete` returns
  `DeletionResult(saved:deletedCount:)`; `PhotoFavoriting.setFavorite` returns `Bool`. A refused
  write is a normal outcome (e.g. user cancels the system prompt, or limited access), not an
  exception.
- **Persistence is best effort.** `CullProgressStoring.save` returns nothing and ignores write
  failures; `load()` returns `nil` for a missing, damaged or unknown file (PRD R10 / R17).
  Decoding never throws out of the store — see `CullProgressStore.swift`.
- **Share failures** are converted inside `ShareHelper` into a fixed user-facing message
  (`photoFailureMessage` / `videoFailureMessage`) passed to an `onFailure` callback; the share
  sheet is simply not shown.

---

## Patterns

### Return a result value, not a thrown error

```swift
// QuickCull/Services/PhotoDeleting.swift
struct DeletionResult: Equatable {
    let saved: Bool
    let deletedCount: Int
    static let failed = DeletionResult(saved: false, deletedCount: 0)
    static func succeeded(_ count: Int) -> DeletionResult { … }
}
```

Callers that charge quota must use `deletedCount`, never the requested count.

### Surface failures through view-model state

View models expose an optional failure value or message; the view shows it and clears it after
acknowledgement:

```swift
// PhotoCleanupViewModel
private(set) var favoriteFailure: FavoriteFailure?
// DeleteReviewViewModel / VideoCleanupView
var shareErrorMessage: String?
```

### Never force-unwrap I/O

File, `PHAsset` and image-request results are unwrapped with `guard let` / `if let`; the fallback
is a degraded mode (in-memory store, empty state, failure message), not a crash.

---

## Forbidden

- `try!` / force unwraps on file, URL or PhotoKit results.
- Throwing from `load()` / decoding for recoverable data: skip the bad record and keep the rest.
- Logging errors with `print` (see `logging-guidelines.md`).
