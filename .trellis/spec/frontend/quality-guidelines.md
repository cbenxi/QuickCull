# Quality Guidelines

> Code quality standards for frontend development.

---

## Overview

<!--
Document your project's quality standards here.

Questions to answer:
- What patterns are forbidden?
- What linting rules do you enforce?
- What are your testing requirements?
- What code review standards apply?
-->

(To be filled by the team)

---

## Forbidden Patterns

<!-- Patterns that should never be used and why -->

(To be filled by the team)

---

## Required Patterns

<!-- Patterns that must always be used -->

(To be filled by the team)

---

## Testing Requirements

<!-- What level of testing is expected -->

### Convention: run the suite with `Scripts/run-tests.sh`

The script creates (or reuses) a dedicated simulator, erases it, seeds photos, and runs unit + UI
tests. Unit tests are Swift Testing (`@Test`); UI tests are XCTest and go through
`launchQuickCull()` in [UITestSupport.swift](../../../QuickCullUITests/UITestSupport.swift).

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
