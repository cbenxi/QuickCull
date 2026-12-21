# State Management

> How state is owned, shared and persisted in QuickCull.

---

## Overview

QuickCull uses SwiftUI's Observation framework (`@Observable`) with no third-party state library.

| Kind | Where | Example |
|---|---|---|
| App-wide stores | Created once in `QuickCullApp`, passed down via initializers | `CullSession`, `TagStore`, `DeletionQuota`, `CullProgressStoring`, `ScopeCatalogStore`, `OnboardingFlags` |
| Feature view model | `@State private var viewModel` owned by the feature view | `PhotoCleanupViewModel`, `VideoCleanupViewModel`, `DeleteReviewViewModel` |
| Local view state | `@State` inside a view | sheet flags, image/player handles, animation triggers |
| Persistent state | `UserDefaults` or JSON file in Application Support, behind a store type | progress, tags, quota, onboarding flags |

---

## Rules

- **One owner per shared store.** Both tabs share one `CullSession` (per kind) and one
  `ScopeCatalogStore`; never construct a second instance in a view or sheet.
- **View models are `@Observable final class`**, exposed to the view as
  `@State private var viewModel: …` (or created in `init`), not `@StateObject`.
- **Derived display state comes from the source of truth.** Example: favorite status is read from
  the photo library (`favoriter.isFavorite`), not stored as a session decision.
- **Persist through the store, never directly.** Views and view models call
  `CullProgressStoring` / `TagStore` / `DeletionQuota` / `OnboardingFlags`.
- **Test hooks are launch arguments.** `QuickCullApp` switches stores to in-memory or dedicated
  suites based on `-UITest…` arguments (`-UITestInMemoryTags`, `-UITestInMemoryProgress`,
  `-UITestInMemoryQuota`, `-UITestResetOnboarding`, `-UITestOnboardingSuite`,
  `-UITestEmptyLibrary`). Add a new one as a `static let` constant on `QuickCullApp` and mirror it
  in `UITestSupport.swift`.
- **Session state changes go through `CullSession`** (`decisions`, `applyScope`,
  `adoptRestored`, `reconcile`, undo); views never mutate its collections directly.
