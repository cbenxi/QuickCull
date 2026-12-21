# Quality Guidelines

> Code quality standards for models, services and persistence.

---

## Overview

Swift 5 language mode with `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` and
`SWIFT_APPROACHABLE_CONCURRENCY = YES`. Everything is main-actor isolated by default; pure value
types that need nonisolated conformances (e.g. for swift-testing `#expect`) are marked
`nonisolated` explicitly.

---

## Required Patterns

- **Wrap system dependencies behind protocols** before using them from a view model
  (`PhotoDeleting`, `PhotoFavoriting`, `CullProgressStoring`), so tests can pass fakes.
- **Keep PhotoKit calls off the main thread where the API allows**, and never call
  `PHPhotoLibrary.performChanges` from a `@MainActor` test (it deadlocks — use a fake instead).
- **Validate persistence changes against old files.** Any change to a persisted format must keep
  old records decodable (skip unknown enum values, default missing optional fields).
- **Check every same-kind code path when adding a guard.** E.g. `adoptRestored` (cold start) and
  `reconcile` (runtime) both prune marks; both need the same `prunes…` flag.

---

## Forbidden Patterns

- Third-party dependencies.
- Network access of any kind (the app is fully local).
- `UserDefaults.standard` or `FileManager` called directly inside a view.
- Force unwraps on external data (see `error-handling.md`).

---

## Testing Requirements

- Unit tests use Swift Testing (`import Testing`, `@Suite`, `@Test`, `#expect`) and live in
  `QuickCullTests/`.
- Every behaviour change needs a test that fails without the change; run the full suite with
  `Scripts/run-tests.sh`.
- Test code must compile with zero warnings under the project's concurrency settings: default
  parameter values are evaluated in a nonisolated context, so do not call `@MainActor` initializers
  or static methods from a default argument — take an optional and resolve it in the body.
- See `frontend/quality-guidelines.md` for simulator setup, UI-test conventions and review gates.
