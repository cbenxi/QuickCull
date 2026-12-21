# Quality Guidelines

> Code quality standards for frontend development.

---

## Overview

No linter is configured. Quality is enforced by the compiler (Swift 6 warnings are treated as
work to clear), the full test suite in `Scripts/run-tests.sh`, and code review against these
specs.

---

## Forbidden Patterns

- Locating UI elements by displayed Chinese text in tests — use `accessibilityIdentifier`.
- Constructing shared stores inside views or sheets.
- Adding third-party dependencies or network calls.
- Calling `PHPhotoLibrary.performChanges` from a `@MainActor` test (deadlocks; use a fake
  `PhotoFavoriting` / `PhotoDeleting`).
- Calling `@MainActor` initializers or static methods from Swift default argument values — default
  arguments are evaluated in a nonisolated context; take an optional and resolve it in the body.

---

## Required Patterns

- New UI flows get accessibility identifiers as they are built, not afterwards.
- New behaviour gets a unit test; user-visible flows that involve navigation, gestures or
  persistence get a UI test through `launchQuickCull()`.
- UI tests must not leak state between launches: rely on the in-memory launch arguments
  (`-UITestInMemoryTags`, `-UITestInMemoryProgress`, `-UITestInMemoryQuota`,
  `-UITestResetOnboarding`), and use `-UITestOnboardingSuite` only when the test is about
  persistence across launches.
- Keep Swift 6 concurrency warnings at zero; prefer `nonisolated` on pure value types over
  silencing warnings.

---

## Testing Requirements

<!-- What level of testing is expected -->

### Convention: run the suite with `Scripts/run-tests.sh`

The script creates (or reuses) a dedicated simulator, erases it, seeds photos, and runs unit + UI
tests. Unit tests are Swift Testing (`@Test`); UI tests are XCTest and go through
`launchQuickCull()` in [UITestSupport.swift](../../../QuickCullUITests/UITestSupport.swift).

It also prunes `build/TestResults-*.xcresult` before each run, keeping the newest `KEEP_RESULTS`
(default 5, `KEEP_RESULTS=0` to disable). These bundles are a few megabytes each and used to
accumulate forever — 149 of them once filled the disk and stopped the suite from running at all.
If you need to keep a bundle for longer, copy it out of `build/` or raise `KEEP_RESULTS`.

### Required: give each worktree its own simulator via `DEVICE_NAME`

**What**: when more than one worktree or session may run tests on this machine, pass a distinct
device name:

```bash
DEVICE_NAME="QuickCull-<WorktreeName>" Scripts/run-tests.sh
```

**Why**: the script defaults to `DEVICE_NAME="${DEVICE_NAME:-QuickCull-Tests}"` and calls
`xcrun simctl erase` on it. Two concurrent runs erase the same device out from under each other.

**Symptom when you forget** — and the reason this is worth knowing: the failures do not look like
contention at all. They look like a broken app or a broken device:

- UI tests crash before running a single assertion:
  `Test crashed with signal kill while preparing to run tests`, or
  `Early unexpected exit, operation never finished bootstrapping`.
- `xcrun simctl addmedia` fails with `LaunchdSimError, code=133`.
- The set of failing tests differs on every run, and tests unrelated to the change fail.
- Unit tests stay green throughout (they need no simulator UI).
- Running a single failing test on its own passes.

**Diagnosis trap**: because the crashes reproduce even with your changes stashed on a clean
baseline, it is tempting to conclude the simulator is corrupt and delete it. Deleting and
recreating *appears* to help — the new device has not been grabbed yet — but the contention
returns. Before blaming the device or the code, check whether another worktree is running tests,
and re-run with a distinct `DEVICE_NAME`.

### Gotcha: `simctl addmedia` races a freshly erased device

> **Warning**: `xcrun simctl bootstatus` returns before the simulator's photo services are ready,
> so `addmedia` immediately after `erase` + `boot` can fail with `LaunchdSimError code=133`.
>
> `Scripts/run-tests.sh` retries `addmedia` up to 10 times at 5-second intervals and only then
> fails the run. Keep the retry if you touch the seeding step.

### What to cover where

- **Swift Testing** for anything reachable without the UI. Inject the protocol dependency
  (`DeleteReviewViewModel(session:deleter:)` taking `PhotoDeleting` is the template) and assert on
  view-model state.
- **XCTest UI tests** only for behavior that genuinely needs the running app: element presence,
  enabled/disabled state, navigation between screens.
- **Do not UI-test flows that go through a system permission prompt.** The PhotoKit deletion
  prompt belongs to SpringBoard, is flaky in CI, and its success path really deletes the seeded
  photos — poisoning every later test in the same run. Cover those paths with unit tests against a
  fake deleter instead, and say so in the task's PRD.

### Required: answer the photo-permission alert with your own interruption monitor

The one permission prompt that must be UI-tested is the photo access gate itself, since the whole
point is that `PermissionView` is seen before it. Three rules make that reliable; skipping any one
costs a full test run to rediscover.

1. **Install `addUIInterruptionMonitor` before the tap that raises the alert.** XCUITest re-checks
   for interrupting elements *while synthesizing* a tap, so the alert raised by tapping
   `permission.allow` is seen mid-tap. With no monitor of your own, the default handler answers it
   by choosing **不允许**, and simulator privacy state outlives the app — every later test in the
   run then skips with "Photo access is denied on this simulator."
2. **Interact with the app once after the tap, or the monitor never runs.** Monitors fire only on
   interaction with the *app*; they do not poll. A test that launches and then only asserts never
   interacts, so its monitor sits unused. Poke the app with a coordinate tap on the top edge
   (`dx: 0.5, dy: 0.02`) — not `app.tap()`, which lands mid-screen and dismisses the first-run
   gesture hint that some tests need left up.
3. **Do not `app.activate()` eagerly after tapping SpringBoard.** Answering the alert through
   `XCUIApplication(bundleIdentifier: "com.apple.springboard")` normally works on its own, and
   activating the app right away *prevents* it from processing the authorization — the tab bar
   then never appears. Verified by experiment. Keep the ordering: tap SpringBoard, wait for the
   tab bar, and only call `app.activate()` as a last resort if that wait times out.

**Verify a first-launch change by running its test alone on an erased device.** In a full run the
permission test is reached after other suites have already granted access, so it skips itself and
the suite still reports TEST SUCCEEDED — green without having covered the thing under change:

```bash
DEVICE_NAME=QuickCull-Onboarding ./Scripts/run-tests.sh \
  -only-testing:QuickCullUITests/PhotoPermissionUITests
```

**Reading the logs**: `Invoking UI interruption monitors` present means a monitor ran; absent means
none fired at all (not that one fired and failed to match). `Default interruption handler
attempting to dismiss alert by tapping "不允许"` names the exact moment a run was poisoned.


---

## Code Review Checklist

<!-- What reviewers should check -->

- Every new interactive element has an `accessibilityIdentifier`, and no identifier sits on a
  container wrapping interactive children (see
  [component-guidelines.md](./component-guidelines.md#accessibility)).
- Comments are English; user-facing copy is Chinese.
- New dependencies are injected through a protocol rather than constructed inline, so tests can
  substitute a fake.
- Destructive-action copy distinguishes "the user backed out" from "the operation failed" — on
  iOS a cancelled system prompt surfaces as the same `false` as a real error.
- An operation whose result is counted, charged, or reported to the user returns **how many**, not
  just **whether**. A `Bool` cannot answer "how many did it actually do", and "succeeded" often
  covers "succeeded, having done nothing" — `SystemPhotoDeleter` returns success when none of the
  identifiers still resolve. Anything that bills the user or prints a number off that result needs
  a count from the operation itself, never the size of the request. See `DeletionResult`.
