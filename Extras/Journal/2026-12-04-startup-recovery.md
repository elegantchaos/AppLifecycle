# Unify Startup Failure and Repair

A failed startup now opens configuration automatically after cleanup. The configuration reason carries the original error and the configuration builder gives the app one place to explain the failure, offer repair and start a fresh runtime. The default presentation offers a warning and retry. A shutdown failure keeps the old runtime available for another shutdown attempt and blocks configuration until cleanup succeeds. Runtime requests still receive the underlying failure, including callers that opt to wait through requested configuration.

The [Example Xcode project](../Example/Example.xcodeproj) follows the Example naming used by Commands. Its existing bundle identifier and saved counter key preserve stored data. The `--fail-startup` launch argument triggers one failure so the configuration screen can demonstrate repair and retry. The public phase and view builder changes make this a 3.0 release. The [README](../../README.md#updating-from-applifecycle-2x) describes migration from 2.x.

The red run reproduced the missing transition after factory failure and after asynchronous startup failure, including the cleanup retry. Targeted macOS validation passed for the package and Example, and Swift formatting and lint passed. Interactive UI and other platforms were outside these checks.
