# Prepare the Runtime for Orderly Exit

`prepareToExit()` withdraws the runtime and waits for the teardown result. Concurrent callers share the attempt. A request during startup waits for startup to settle, then goes directly to shutdown. A request during teardown replaces the pending configuration or restart destination. Successful cleanup reaches a terminal `.stopped` phase. A shutdown failure can be retried on the same runtime, and cancelling a waiter leaves teardown running.

The host owns process termination and waits for any work it owns. The [README](../../README.md#quitting-gracefully) shows the macOS quit handshake. Its [lifecycle diagram](../Documentation/lifecycle-phases.svg) distinguishes pre-launch and post-exit boundaries from runtime phases.

The red run confirmed that the runtime stayed available, a pending restart created a replacement, and the exit request failed to surface a teardown error before the implementation was added. The regression tests cover these paths, plus repeated requests, cancellation, and retry.

Targeted macOS validation passed all 33 package tests, and the Example scheme built for macOS. Swift formatting and lint passed. Interactive termination and other platforms were outside these checks.
