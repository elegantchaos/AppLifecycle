// -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-
//  Created by Sam Deane on 26/11/2026.
//  Copyright © 2026 Elegant Chaos Limited. All rights reserved.
// -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-

import Foundation
import Observation

/// Coordinates launch, configuration, successive runs, and cleanup before process exit.
///
/// Keep one lifecycle for the application. Supply a factory that builds a fresh
/// runtime from the app's current configuration. Startup exposes the runtime's
/// early context while the rest of the runtime loads. The full runtime becomes
/// available after startup succeeds. Configuration mode begins once the previous
/// runtime has acknowledged shutdown.
///
/// Observers of `phase` can request transitions while they are being notified.
/// Such a request sees the phase being published and is checked against it, and
/// any phase it moves to is published once the current notification finishes.
@MainActor
@Observable
public final class AppLifecycle<Runtime: AppRuntime> {
  /// The authoritative phase, committed before observers are notified.
  ///
  /// Observation notifies observers before a stored property changes, so a
  /// transition guarded by an observed stored phase would let an observer
  /// start the same transition again.
  @ObservationIgnored private var committedPhase: Phase = .idle

  /// Whether observers are being notified of a phase change.
  @ObservationIgnored private var isPublishing = false

  /// Whether an observer committed a further phase during the current notification.
  @ObservationIgnored private var hasUnpublishedPhase = false

  /// Creates a fresh runtime without starting it.
  private let makeRuntime: @MainActor () throws -> Runtime

  /// Whether shutdown should stop the lifecycle, including when startup or teardown was already in progress.
  @ObservationIgnored private var exitRequested = false

  /// Holds a partially stopped runtime and its destination for another shutdown attempt.
  @ObservationIgnored private var pendingShutdown: (runtime: Runtime, destination: ShutdownDestination)?

  /// Whether the runtime factory is running.
  ///
  /// The factory runs synchronously inside a request, while the published
  /// phase still describes the state before it, so phase checks alone cannot
  /// catch a request made from inside the factory.
  @ObservationIgnored private var isConstructing = false

  /// Suspended callers waiting for a phase change or the result of an exit attempt.
  @ObservationIgnored private var phaseWaiters: [UUID: PhaseWaiter] = [:]

  /// Work owned by the lifecycle, independent of the requesting view or command.
  @ObservationIgnored private(set) var transitionTask: Task<Void, Never>?

  /// Creates a lifecycle without constructing a runtime.
  ///
  /// The factory runs synchronously inside `launch()` and `startRunning()`, and
  /// the first frame of each run waits for it. Keep it cheap: construct services
  /// and return early dependencies, and defer opening resources and other slow
  /// or asynchronous work to `AppRuntime.startup()`. The factory must not call
  /// back into the lifecycle: debug builds stop at such a call, and release
  /// builds ignore it. If the factory throws, it must clean up anything
  /// it acquired before throwing.
  public init(makeRuntime: @escaping @MainActor () throws -> Runtime) {
    self.makeRuntime = makeRuntime
  }

  /// The phase presented by the host, including the runtime only while running.
  public var phase: Phase {
    access(keyPath: \.phase)
    return committedPhase
  }

  /// Returns the running runtime, waiting through launch, startup and shutdown if needed.
  ///
  /// Use this from code outside the view tree, such as App Intents or URL
  /// handlers, that may run before startup finishes. A request made before
  /// launch waits for the host to launch. It throws the error that stopped the
  /// runtime if startup or shutdown fails, `AppLifecycleError.configurationMode`
  /// in requested configuration mode, `AppLifecycleError.stopped` after exit preparation,
  /// and `CancellationError` if the caller is cancelled.
  /// The runtime can later shut down, so use it for the work at hand rather
  /// than keeping it.
  public func runningRuntime() async throws -> Runtime {
    try await runningRuntime(waitingThroughConfiguration: false)
  }

  /// Returns the running runtime, optionally remaining suspended during requested configuration.
  ///
  /// With `waitingThroughConfiguration` enabled, a caller may wait until the host starts
  /// another run. Startup and shutdown failures still throw the underlying error.
  /// Cancelling the caller ends its wait without affecting the lifecycle.
  public func runningRuntime(waitingThroughConfiguration: Bool) async throws -> Runtime {
    while true {
      try Task.checkCancellation()
      switch committedPhase {
        case .running(let runtime, _):
          return runtime
        case .shutdownFailed(let failure):
          throw failure.error
        case .stopped:
          throw AppLifecycleError.stopped
        case .configuration(.startupFailed(let error)):
          throw error
        case .configuration where !waitingThroughConfiguration:
          throw AppLifecycleError.configurationMode
        case .idle, .starting, .shuttingDown, .configuration:
          try await nextPublication()
      }
    }
  }

  /// Launches once. Choosing configuration mode leaves the runtime factory untouched.
  ///
  /// Does nothing once the lifecycle has launched, so repeated calls are safe.
  public func launch(in mode: LaunchMode = .normal) {
    guard !isReentryFromFactory(), case .idle = committedPhase else { return }

    switch mode {
      case .normal:
        beginStartup()
      case .configuration:
        publish(.configuration(.requested))
    }
  }

  /// Starts a fresh runtime from configuration mode or retries a failed startup.
  ///
  /// Does nothing in any other phase, so a repeated or late request, such as a
  /// second click on a start button, is safe.
  public func startRunning() {
    guard !isReentryFromFactory(), case .configuration = committedPhase else { return }

    beginStartup()
  }

  /// Releases the runtime so the host can terminate the process.
  ///
  /// Call this from the host, outside work that runtime shutdown needs to drain.
  /// Startup already in progress settles before cleanup begins. If shutdown is
  /// underway, exit takes precedence over its previous destination.
  ///
  /// Concurrent callers share the shutdown attempt. A failure leaves the runtime
  /// available for another attempt via this method or `retryShutdown()`. Cancelling
  /// a caller ends its wait while the lifecycle continues cleanup. After success,
  /// the lifecycle stays stopped and repeat calls return immediately.
  public func prepareToExit() async throws {
    try Task.checkCancellation()
    guard !isReentryFromFactory() else { throw AppLifecycleError.runtimeFactoryReentry }

    exitRequested = true
    switch committedPhase {
      case .idle, .configuration:
        publish(.stopped)
        return
      case .running(let runtime, _):
        beginShutdown(of: runtime, destination: .exit)
      case .shutdownFailed:
        retryShutdown()
      case .starting, .shuttingDown:
        break
      case .stopped:
        return
    }

    try await nextPublication(waitingFor: .exit)
  }

  /// Requests configuration mode from a running app.
  ///
  /// From a running app, this withdraws the runtime immediately and schedules
  /// shutdown. A command handled by the old runtime can submit the request and
  /// return, allowing shutdown to drain the runtime's outstanding work.
  ///
  /// Does nothing in any other phase, so a request made while a transition is
  /// already under way, such as a menu command during shutdown, is safe.
  public func enterConfiguration() {
    guard !isReentryFromFactory(), case .running(let runtime, _) = committedPhase else { return }

    beginShutdown(of: runtime, destination: .configuration(.requested))
  }

  /// Withdraws the current runtime and starts a fresh run once shutdown succeeds.
  ///
  /// Request this from a running app. Repeated or late requests during a transition
  /// do nothing. If shutdown fails, retry it to finish the restart.
  public func restart() {
    guard !isReentryFromFactory(), case .running(let runtime, _) = committedPhase else { return }

    beginShutdown(of: runtime, destination: .restart)
  }

  /// Retries shutdown on the same runtime and continues to the pending destination.
  ///
  /// Does nothing unless shutdown has failed, so repeated requests are safe.
  public func retryShutdown() {
    guard !isReentryFromFactory(), case .shutdownFailed = committedPhase, let pendingShutdown else { return }

    beginShutdown(of: pendingShutdown.runtime, destination: pendingShutdown.destination)
  }

  /// Reports a lifecycle request made from inside the runtime factory.
  ///
  /// The factory must not call back into the lifecycle. Debug builds stop at
  /// the faulty call; release builds ignore the request, which would otherwise
  /// construct runtimes recursively.
  private func isReentryFromFactory() -> Bool {
    guard isConstructing else { return false }

    assertionFailure("The runtime factory must not call back into the lifecycle.")
    return true
  }

  /// Constructs a runtime, publishes its early context, then schedules its asynchronous startup.
  ///
  /// The factory runs before this returns, so the startup view, with the
  /// runtime's early services, is the first view an app shows for each run.
  private func beginStartup() {
    let runtime: Runtime
    do {
      isConstructing = true
      defer { isConstructing = false }
      runtime = try makeRuntime()
    } catch {
      publish(.configuration(.startupFailed(error)))
      return
    }

    publish(.starting(runtime.startupContext))
    transitionTask = Task {
      let destination: ShutdownDestination
      do {
        try await runtime.startup()
        guard exitRequested else {
          completeTransition(in: .running(runtime, id: UUID()))
          return
        }
        destination = .exit
      } catch {
        destination = .configuration(.startupFailed(error))
      }

      publish(.shuttingDown)
      await finishShutdown(of: runtime, destination: destination)
    }
  }

  /// Withdraws the running environment and schedules shutdown.
  private func beginShutdown(of runtime: Runtime, destination: ShutdownDestination) {
    publish(.shuttingDown)
    transitionTask = Task {
      await finishShutdown(of: runtime, destination: destination)
    }
  }

  /// Continues to the destination after shutdown, or keeps the work available for retry.
  private func finishShutdown(of runtime: Runtime, destination: ShutdownDestination) async {
    do {
      try await runtime.shutdown()
    } catch {
      pendingShutdown = (runtime, destination)
      let startupError: (any Error)? = if case .configuration(let reason) = destination { reason.startupError } else { nil }
      completeTransition(in: .shutdownFailed(AppLifecycleShutdownFailure(error: error, startupError: startupError)))
      return
    }

    pendingShutdown = nil
    switch exitRequested ? .exit : destination {
      case .exit:
        completeTransition(in: .stopped)
      case .configuration(let reason):
        completeTransition(in: .configuration(reason))
      case .restart:
        transitionTask = nil
        beginStartup()
    }
  }

  /// Clears completed work before exposing a phase that accepts another transition.
  private func completeTransition(in nextPhase: Phase) {
    transitionTask = nil
    publish(nextPhase)
  }

  /// Commits a phase, then notifies observers unless a notification is already in progress.
  ///
  /// Observation does not support mutating a property from inside its own
  /// change notification, so a phase committed by an observer is published by
  /// the outer call after the current notification returns.
  private func publish(_ nextPhase: Phase) {
    committedPhase = nextPhase

    // Deliver the result before an observer can request another attempt.
    switch nextPhase {
      case .stopped:
        resumeWaiters(for: .exit, with: .success(()))
      case .shutdownFailed(let failure):
        resumeWaiters(for: .exit, with: .failure(failure.error))
      default:
        break
    }

    guard !isPublishing else {
      hasUnpublishedPhase = true
      return
    }

    isPublishing = true
    defer { isPublishing = false }
    repeat {
      hasUnpublishedPhase = false
      withMutation(keyPath: \.phase) {}
    } while hasUnpublishedPhase

    resumeWaiters(for: .phaseChange, with: .success(()))
  }

  /// Suspends for a phase change or a completed exit attempt, unless the caller cancels.
  private func nextPublication(waitingFor condition: WaitCondition = .phaseChange) async throws {
    let id = UUID()
    try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
        if Task.isCancelled {
          continuation.resume(throwing: CancellationError())
        } else {
          self.phaseWaiters[id] = PhaseWaiter(condition: condition, continuation: continuation)
        }
      }
    } onCancel: { [weak self] in
      // The handler can run on any executor, so the waiter is removed on the
      // main actor, after the continuation above has been stored.
      Task { @MainActor in
        self?.cancelWaiter(id)
      }
    }
  }

  /// Completes only the callers waiting for this kind of transition.
  private func resumeWaiters(for condition: WaitCondition, with result: Result<Void, any Error>) {
    for (id, waiter) in phaseWaiters where waiter.condition == condition {
      phaseWaiters.removeValue(forKey: id)
      waiter.continuation.resume(with: result)
    }
  }

  /// Ends one waiting request with a cancellation error if it is still waiting.
  private func cancelWaiter(_ id: UUID) {
    phaseWaiters.removeValue(forKey: id)?.continuation.resume(throwing: CancellationError())
  }

  /// The publication that completes a suspended request.
  private enum WaitCondition {
    /// Any phase change can make the requested runtime available.
    case phaseChange

    /// Only the result of cleanup completes a request to exit.
    case exit
  }

  /// A continuation paired with the event it is waiting for.
  private struct PhaseWaiter {
    /// The publication that can resume the continuation.
    let condition: WaitCondition

    /// The suspended caller to resume exactly once.
    let continuation: CheckedContinuation<Void, any Error>
  }

  /// What should happen once the runtime releases its resources.
  private enum ShutdownDestination {
    /// Allow the host to configure or repair resources.
    case configuration(AppLifecycleConfigurationReason)

    /// Start a fresh run immediately.
    case restart

    /// Leave the lifecycle stopped for the host to exit.
    case exit
  }

  /// Selects the application's initial destination.
  public nonisolated enum LaunchMode: Sendable, Equatable {
    /// Construct and start the normal runtime.
    case normal

    /// Open configuration mode before constructing any normal services.
    case configuration

    /// Reads the `--configuration` flag from the arguments supplied by the host.
    public static func requested(arguments: [String]) -> Self {
      arguments.contains("--configuration") ? .configuration : .normal
    }
  }

  /// Determines which environment the application can present.
  public nonisolated enum Phase: Sendable {
    /// The host has yet to launch; launching constructs the runtime before returning.
    case idle

    /// Early dependencies are ready while the remainder of the runtime starts.
    case starting(Runtime.StartupContext)

    /// A started runtime and the identity of this run.
    case running(Runtime, id: UUID)

    /// The previous runtime is releasing its resources.
    case shuttingDown

    /// The app can configure or repair resources independently of any normal runtime.
    case configuration(AppLifecycleConfigurationReason)

    /// Shutdown failed and the previous runtime may still own resources.
    case shutdownFailed(AppLifecycleShutdownFailure)

    /// Cleanup is complete and the host can exit.
    case stopped

    /// The runtime available to commands and secondary scenes while running.
    public var runtime: Runtime? {
      guard case .running(let runtime, _) = self else { return nil }
      return runtime
    }

    /// Whether the host can configure or repair resources.
    public var isConfiguration: Bool { kind == .configuration }

    /// The phase category for comparisons in `onChange` or `task(id:)`.
    public var kind: Kind {
      switch self {
        case .idle: .idle
        case .starting: .starting
        case .running: .running
        case .shuttingDown: .shuttingDown
        case .configuration: .configuration
        case .shutdownFailed: .shutdownFailed
        case .stopped: .stopped
      }
    }

    /// The phase category without its runtime, run identity or failure details.
    public enum Kind: Sendable, Equatable {
      /// The host has yet to launch.
      case idle

      /// A runtime is starting.
      case starting

      /// A started runtime is available.
      case running

      /// The runtime is releasing its resources.
      case shuttingDown

      /// The host can configure or repair resources.
      case configuration

      /// Shutdown failed and the previous runtime may still own resources.
      case shutdownFailed

      /// Cleanup is complete and the host can exit.
      case stopped
    }
  }
}
