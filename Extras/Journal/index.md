# Development journal

## 2026-12-04

- [Unify Startup Failure and Repair](2026-12-04-startup-recovery.md) routes failed startup into configuration after cleanup and renames the counter app to Example.
- [Prepare the Runtime for Orderly Exit](2026-12-04-orderly-exit.md) adds a host-awaited stop and documents the process exit boundary.

## 2026-11-27

- [Bookish Adoption Improvements](2026-11-27-bookish-adoption.md) adds sendable phases, secondary-scene and recovery helpers, direct restart and opt-in configuration waiting.

## 2026-11-26

- [Full Review of Application](2026-11-26-full-review-application.md) reviews the lifecycle and monitoring APIs and records the reproduced ownership defects.
- [Proposed Maintenance Lifecycle](2026-11-26-maintenance-lifecycle.md) records the lifecycle investigation, the per-run runtime API, and the standalone counter demo.
- [Full Review Fixes and Stack Adoption](2026-11-26-review-fixes.md) fixes the review's findings, including an Observation re-entry crash, and lists the library gaps that stop Stack adopting the lifecycle.
- [Stack Adoption Support](2026-11-26-stack-adoption-support.md) closes those gaps with an async runtime accessor and watchOS support, makes runtime construction synchronous so the startup view is each run's first screen, and removes the package's user-facing text.
- [Split Change Monitoring Into Its Own Package](2026-11-26-split-change-monitoring.md) moves the monitoring helpers to ChangeMonitoring and renames this package AppLifecycle.

## 2026-10-27

- [Planned: alternative startup and in-process restart](2026-10-27-startup-modes-and-restart.md):
  what Bookish's repair startup needs from `AppEngine`, and the questions an
  investigation should settle first.

## 2026-10-15

- [PR #1 review](2026-10-15-pr-1-review.md): original correctness, standards, and
  design review before fixes, including reproduced startup and observation defects.
- [PR #1 fixes and cleanup](2026-10-15-pr-1-fixes.md): ownership fixes,
  deterministic tests, compatible API cleanup, and validation results.
