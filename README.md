# AppLifecycle

`AppLifecycle` is a Swift package for coordinating the lifecycle of a SwiftUI app: launch, startup, configuration and in-process restart. For cancellable monitoring of Observation values, notifications and preferences, see [ChangeMonitoring](https://github.com/elegantchaos/ChangeMonitoring).

## Lifecycle

### Motivation

A SwiftUI app should show a responsive interface while it opens its database and starts its services. A shoebox app, for example, already knows which library to open at launch. AppLifecycle lets it show a startup view immediately and hands the main windows, Settings and commands a ready runtime once startup succeeds. If startup fails, the app opens configuration after cleanup so people can repair the problem or retry.

Some changes need exclusive access to the app’s data. To switch libraries or repair a database, the app can launch in configuration mode before opening its normal services, or enter configuration once those services have shut down. When the work is done, it starts a fresh runtime in the same process. It can also restart directly to apply a setting or reload.

AppLifecycle coordinates these transitions across the app. It supplies default views for startup, configuration and failure, and apps can provide their own.

### Phases and transitions

![Vertical lifecycle diagram from before launch to process exit, including startup, shutdown, repair and retry.](Extras/Documentation/lifecycle-phases.svg)

Configuration opens on request or after a startup failure once any runtime resources are released. A shutdown retry continues to the pending destination. An orderly exit leaves the lifecycle stopped once cleanup finishes. The process can also exit from any phase.

### Getting started

Keep one `AppLifecycle` at the app root. It coordinates launch and transitions. Its factory creates an `AppRuntime`, which owns the services and observable state for one run.

A small app can supply just the runtime and the running view:

```swift
import AppLifecycle
import SwiftUI

@MainActor
final class ExampleRuntime: AppRuntimeWithoutTeardown {}

@main
struct ExampleApp: App {
  @State private var lifecycle: AppLifecycle<ExampleRuntime>

  init() {
    let lifecycle = AppLifecycle { ExampleRuntime() }
    _lifecycle = State(initialValue: lifecycle)
    lifecycle.launch()
  }

  var body: some Scene {
    WindowGroup {
      lifecycle.rootView { _ in Text("Ready") }
    }
  }
}
```

Implement `startup()` if there is work to finish before showing the running view; it is optional. Every runtime declares its teardown. Implement `shutdown()` when the runtime starts tasks, observers or subscriptions, or opens stores, and conform to `AppRuntimeWithoutTeardown` only when dropping the runtime ends everything it started. Both hooks accept nonthrowing implementations. The package ships no user-facing text. Its default views are symbols only: `DefaultProgressView` before launch and while starting and shutting down, `DefaultConfigurationView` with a play button, and `DefaultFailureView` with a warning triangle and a retry button. They suit apps with nothing to say during those phases; an app with a real startup, configuration or failure story supplies its own views. After startup fails and cleanup succeeds, the default configuration presentation shows the warning and retry controls.

### Shutdown and ownership

Leaving the running phase removes the runtime from the view hierarchy. The running view gets a fresh identity for each run, so its `task` modifiers and other view-owned work end with it. That does not end work the runtime's services own, or work started outside the running view, such as a command, a menu item, a notification observer or an App Intent. `shutdown()` is where that work stops: stop accepting new work, cancel or drain outstanding tasks and await them, then release resources. It also runs after a partial startup, so it must cope with services that never opened.

For example, a runtime that follows another service's state and refreshes periodically owns both tasks, and cancels and awaits them during shutdown:

```swift
@MainActor
final class LibraryRuntime: AppRuntime {
  let store: LibraryStore
  private var refreshTask: Task<Void, Never>?
  private var syncTask: Task<Void, Never>?

  init(store: LibraryStore) { self.store = store }

  func startup() async throws {
    try await store.open()
    syncTask = Task { [weak self, store] in
      for await state in Observations({ store.syncState }) {
        self?.syncStateChanged(state)
      }
    }
    refreshTask = Task { [store] in await store.refreshPeriodically() }
  }

  func shutdown() async throws {
    for task in [syncTask, refreshTask] {
      task?.cancel()
      await task?.value
    }
    syncTask = nil
    refreshTask = nil
    try await store.close()
  }

  private func syncStateChanged(_ state: SyncState) {}
}
```

### Waiting for the runtime outside the view tree

App Intents, URL handlers and other entry points can run before startup finishes, or without any window appearing. Launch the lifecycle from the app's initializer so startup does not depend on a view, then await the runtime:

```swift
AppDependencyManager.shared.add {
  try await lifecycle.runningRuntime().store
}
```

`runningRuntime()` returns at once while running and otherwise waits through launch, startup and shutdown. Requested configuration throws `AppLifecycleError.configurationMode`. Pass `waitingThroughConfiguration: true` when the caller can wait for the host to start a fresh run, such as an App Intent arriving during a scheduled library switch. Both forms throw the underlying error on startup or shutdown failure, `AppLifecycleError.stopped` once the lifecycle has prepared for exit, and `CancellationError` when the caller is cancelled. Use the runtime for the work at hand because it can shut down later.

Phase observers can request transitions from inside their change notification, for example entering configuration as soon as a run starts. The request is checked against the phase being published and takes effect after the current notification finishes.

### Customising the lifecycle

- Call `launch()` for normal startup or `launch(in: .configuration)` to open configuration mode before the factory runs. `LaunchMode.requested(arguments:)` recognises `--configuration`. The app handles platform-specific input such as holding Shift on macOS.
- Keep the factory cheap and put resource loading in the runtime's asynchronous `startup()`. The factory runs synchronously when a run begins and must avoid calling back into the lifecycle. Return early services through `startupContext` for the startup view. The context defaults to `Void` and must be `Sendable`. A main-actor-isolated class works for mutable early services.
- Use `rootView(running:startup:configuration:shutdown:shutdownFailure:)` to supply the phase views. The configuration builder receives an `AppLifecycleConfigurationReason` and an action to start a fresh runtime. If the reason carries a startup error, explain it and offer retry alongside any repair controls. The shutdown failure builder receives the shutdown failure and an action to retry cleanup on the same runtime.
- Call `enterConfiguration()` to withdraw and shut down the runtime. Call `startRunning()` from configuration after changing settings or completing repair. Call `restart()` from a running app to apply a setting or reload without showing configuration. Shutdown always completes before the factory builds a replacement. If shutdown fails, `retryShutdown()` continues to the pending destination once cleanup succeeds.

### Quitting gracefully

Call `try await lifecycle.prepareToExit()` from the app host before allowing the process to quit. The lifecycle withdraws the runtime and waits for its shutdown hook. If startup is still in progress, it settles first and the runtime goes straight to shutdown. A quit request during teardown takes precedence over configuration or restart. When cleanup succeeds, the lifecycle stays in `.stopped`. Before launch or in configuration, it stops immediately because there is no active runtime. Finish any work owned by the host before allowing process exit.

If cleanup fails, the method throws the shutdown error and leaves the lifecycle in `.shutdownFailed`. The host can decline the active system quit request so the user can interact with the failure screen. The pending destination stays set to exit. Both `prepareToExit()` and the failure screen’s `retryShutdown()` action retry cleanup on the same runtime. If that action reaches `.stopped` outside an active system quit request, the host needs to request process termination again. Concurrent callers share the attempt, and cancelling an individual waiter leaves cleanup running.

On macOS, the [Example app delegate](Extras/Example/Example/ExampleAppDelegate.swift) defers Quit until cleanup completes. It also observes `.stopped` so a retry from the failure screen finishes quitting. The termination callback uses a flag to track whether AppKit is waiting for its reply.

```swift
func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
  guard lifecycle.phase.kind != .stopped else { return .terminateNow }
  guard !isTerminationPending else { return .terminateLater }

  isTerminationPending = true
  Task { @MainActor in
    defer { isTerminationPending = false }
    do {
      try await lifecycle.prepareToExit()
      sender.reply(toApplicationShouldTerminate: true)
    } catch {
      sender.reply(toApplicationShouldTerminate: lifecycle.phase.kind == .stopped)
    }
  }
  return .terminateLater
}
```

### Secondary scenes and commands

Use `runningView(_:otherwise:)` for Settings or an auxiliary window that needs the runtime. The running content uses the same per-run identity as `rootView`. Outside the running phase it shows the fallback, which defaults to `EmptyView`.

```swift
Settings {
  lifecycle.runningView { runtime in
    LibrarySettings(store: runtime.store)
  } otherwise: {
    Text("Settings are available once the library is running.")
  }
}
```

In `.commands`, use `if let runtime = lifecycle.phase.runtime` to include commands that need a running service. Read `phase.kind` for `onChange` or `.task(id:)` when only the phase category matters, or `phase.isConfiguration` to check whether the runtime's resources are available for repair.

### Host-owned configuration work

A configuration view's `.task` runs once per window appearance and never runs if no window opens. Put process-wide work such as repair in the app host. Start one observation task when the host launches the lifecycle. Observe the full phase directly with `Observations` and keep progress and errors in the host so every window can show the same result. Have the host control when startup can resume so it cannot reopen resources while repair is still using them.

If the factory reads settings from that same host, create the lifecycle lazily. The closure captures the fully initialised host and reads its current settings each time it makes a runtime. Use `[unowned self]` when the host outlives the lifecycle and any work that calls the factory.

```swift
import AppLifecycle
import Foundation
import Observation

@MainActor
final class LibraryHost {
  var storeURL: URL
  private let configure: @MainActor () async -> Void
  private var configurationTask: Task<Void, Never>?

  lazy var lifecycle = AppLifecycle { [unowned self] in
    LibraryRuntime(store: LibraryStore(url: storeURL))
  }

  init(storeURL: URL, configure: @escaping @MainActor () async -> Void) {
    self.storeURL = storeURL
    self.configure = configure
  }

  func launch(in mode: AppLifecycle<LibraryRuntime>.LaunchMode) {
    guard configurationTask == nil else { return }

    let lifecycle = self.lifecycle
    configurationTask = Task { [weak self, lifecycle] in
      for await phase in Observations({ lifecycle.phase }) {
        if phase.isConfiguration {
          await self?.configure()
        }
      }
    }
    lifecycle.launch(in: mode)
  }

  isolated deinit {
    configurationTask?.cancel()
  }
}
```

The [Example Xcode project](Extras/Example/Example.xcodeproj) demonstrates the flow with a counter. Launch with `--configuration` or hold Shift when launching on macOS. Use **Slow Down Transitions** to see the startup and shutdown screens as the phase header changes. From a running app, use **Configure Counter…** below the counter or in the macOS app menu. Pick **Temporary** or **Saved**, optionally use **Seed to 10**, then click **Start Counter**. The running view shows which backend opened and the observed count. The configuration screen shows which backend acknowledged shutdown. Add `--slow-startup` to allow time to change **Show Observed Count** on the startup screen and see the same display setting take effect after the counter opens.

Add `--fail-startup` to open the repair screen on the first startup attempt. The screen shows the error alongside the storage controls. Choose a different backend or retry with the current one using **Retry Startup**.

On macOS, enable `--fail-shutdown` in the Example scheme, launch Example, and choose **Quit** to exercise shutdown recovery. The first teardown attempt displays an error. Click **Retry Shutdown** and the app quits once cleanup succeeds.

### Migrating from Application 1.x

This package was previously called `Application`. Depend on `AppLifecycle` and replace `import Application` with `import AppLifecycle`.


1. Make the old engine's service graph an `AppRuntime`. Move cheap initialization into its initializer or factory, return early services from `startupContext`, and load the remaining services in `startup()`. Implement `shutdown()` so it can clean up a partially started runtime and retry after a teardown failure. A runtime that genuinely owns no work conforms to `AppRuntimeWithoutTeardown` instead; there is no silent default.
2. Keep one `AppLifecycle` at the app root and supply a factory that creates a fresh runtime. Replace `standardLoop()` with `launch()` and use `lifecycle.phase` in place of the old engine state and startup task.
3. Apply the old startup and running injectors inside the corresponding `rootView` builders. Use the same phase to gate other windows, settings, and commands that depend on the running services.
4. Handle startup errors in the configuration view. Its start action retries with a fresh runtime. The shutdown failure view offers `retryShutdown()` to finish cleanup on the same instance. Handle errors from ordinary running commands in the app's own error presentation.
5. The change-monitoring helpers, `onChange(of:perform:)`, `onNotification(named:object:perform:)`, `UserDefaults.onChange(initial:_:)` and their tokens, moved to [ChangeMonitoring](https://github.com/elegantchaos/ChangeMonitoring). Depend on that package where they are used, and store every `ObservationToken` that `onChange(of:perform:)` returns: in 1.x a discarded token kept observing, but it now stops as soon as it is released, and the compiler flags calls that ignore it.

### Updating from AppLifecycle 2.x

- Handle the new `.stopped` case in exhaustive switches over `Phase` or `Phase.Kind`. It indicates that the host can finish quitting.
- If you use a custom `StartupContext`, make it `Sendable`. Annotate a mutable context owned by the main actor with `@MainActor`.
- Match `.configuration(.startupFailed(let error))` for a startup failure. The same phase represents explicit configuration as `.configuration(.requested)`. `phase.isConfiguration` is true for both.
- Update configuration builders to accept `{ reason, start in … }`. Move startup failure presentation into this builder.
- Match `.shutdownFailed(let failure)` for a teardown failure, and supply `shutdownFailure: { failure, retry in … }` to customise its presentation. The builder receives an `AppLifecycleShutdownFailure`, which carries the shutdown error and any original startup error.

## Project records

- [Development journal](Extras/Journal/index.md)
- [Decision log](Extras/Decisions/index.md)

