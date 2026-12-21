# Logging Guidelines

> How diagnostics are emitted in this project.

---

## Overview

QuickCull ships **no logging framework** and no third-party dependencies. There is no `os.Logger`
usage and no structured log pipeline. Diagnostics are limited to a single `print` for an
orientation failure:

```swift
// QuickCull/Shared/OrientationManager.swift
print("Orientation update failed: \(error)")
```

---

## Rules

- **Do not add a logging dependency.** Keep the app dependency-free.
- **Do not log photo data or identifiers.** The app is local-only and privacy-first; asset
  `localIdentifier`s and file paths must not be written to logs.
- If a new failure needs to be visible, surface it to the user through view-model state (see
  `error-handling.md`) rather than logging it.
- `print` is acceptable only for non-user-facing diagnostics in system callback failures where no
  UI exists to show the failure (like the orientation example above).
- Tests assert behaviour through return values and UI state, never through log output.
