# Directory Structure

> How non-UI ("backend") code is organized in this project.

QuickCull is a pure iOS SwiftUI app. "Backend" here means the non-view layers: models, services,
persistence, permissions and shared helpers.

---

## Directory Layout

```
QuickCull/
├── QuickCullApp.swift        App entry, owns app-wide stores
├── ContentView.swift         Root navigation (TabView: Photos / Videos)
├── AppDelegate.swift
├── Models/                   Value types and session state (CullSession, CullDecision, CullScope, …)
├── Services/                 PhotoKit access, persistence, observers, deletion / favoriting protocols
├── Permissions/              PhotoPermissionManager
├── Features/                 One folder per feature
│   ├── PhotoCleanup/         View + ViewModel + card views
│   ├── VideoCleanup/         View + ViewModel + player
│   ├── DeleteReview/         Delete review sheet
│   ├── ScopeSelection/       Scope sheet, switch policy
│   ├── Settings/             Settings screen
│   ├── Share/                ShareHelper (original file export)
│   └── Tags/                 Tag editing view
├── Shared/                   Reusable UI/behaviour helpers (swipe gesture, bottom bar, orientation)
├── Views/                    App-level views (PermissionView)
└── Assets.xcassets/          AppIcon, AccentColor
```

Tests live outside the app target:

```
QuickCullTests/      Swift Testing unit tests (@Test)
QuickCullUITests/    XCTest UI tests, shared plumbing in UITestSupport.swift
```

---

## Module Organization

- **Models** hold pure state and value types. `CullSession` is `@Observable` and owns decisions,
  scope, position and persistence hand-off; everything else in `Models/` is a plain value type.
- **Services** wrap PhotoKit and the file system. Anything that touches the photo library or disk
  sits behind a small protocol (`PhotoDeleting`, `PhotoFavoriting`, `CullProgressStoring`) so
  tests can substitute a fake without touching PhotoKit.
- **Features** are self-contained folders. A feature that needs state gets a
  `<Feature>ViewModel.swift` (`@Observable final class`) next to its view.
- **Shared** holds code used by more than one feature. Do not put feature-specific logic here.
- App-wide stores are created once in `QuickCullApp` and passed down; views never construct them
  (see `backend/database-guidelines.md`).

---

## Naming Conventions

- File name matches the primary type it defines (`CullSession.swift`, `PhotoCleanupViewModel.swift`).
- Views: `<Name>View.swift`; view models: `<Name>ViewModel.swift`.
- Protocols describe the capability: `PhotoDeleting`, `PhotoFavoriting`, `CullProgressStoring`.
- Protocol implementations of system services are prefixed `System` (`SystemPhotoDeleter`).
- Test files mirror the type under test: `CullSessionTests.swift`, `TagStoreTests.swift`.
