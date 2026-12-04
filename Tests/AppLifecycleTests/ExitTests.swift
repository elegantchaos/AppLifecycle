// -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-
//  Created by Sam Deane on 04/12/2026.
//  Copyright © 2026 Elegant Chaos Limited. All rights reserved.
// -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-

import Observation
import Testing

@testable import AppLifecycle

/// Checks that the host can wait for a single teardown before exiting.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ExitTests {
  /// A running runtime is withdrawn immediately and concurrent callers share its cleanup.
  @Test
  func concurrentRequestsAwaitTheSameShutdown() async throws {
    let (releases, release) = AsyncStream<Void>.makeStream()
    defer { release.finish() }
    var shutdowns = 0
    let lifecycle = AppLifecycle {
      LifecycleTestRuntime(
        configuration: 0,
        onShutdown: {
          shutdowns += 1
          for await _ in releases { break }
        })
    }
    lifecycle.launch()
    _ = try await lifecycle.runningRuntime()

    let first = Task.immediate { try await lifecycle.prepareToExit() }
    let second = Task.immediate { try await lifecycle.prepareToExit() }
    let cancelled = Task.immediate { try await lifecycle.prepareToExit() }
    #expect(lifecycle.phase.kind == .shuttingDown)
    #expect(lifecycle.phase.runtime == nil)

    cancelled.cancel()
    await #expect(throws: CancellationError.self) { try await cancelled.value }
    #expect(lifecycle.phase.kind == .shuttingDown)

    release.finish()
    try await first.value
    try await second.value
    #expect(shutdowns == 1)
    #expect(lifecycle.phase.kind == .stopped)
    await #expect(throws: AppLifecycleError.stopped) {
      try await lifecycle.runningRuntime(waitingThroughConfiguration: true)
    }
  }

  /// Preparing to exit without a runtime stops immediately and prevents a subsequent launch.
  @Test(arguments: [false, true])
  func stopsWithoutCreatingARuntime(inConfiguration: Bool) async throws {
    let lifecycle = AppLifecycle {
      Issue.record("Exit must not create a runtime")
      return LifecycleTestRuntime(configuration: 0)
    }
    if inConfiguration { lifecycle.launch(in: .configuration) }
    let runtimeRequest = Task.immediate { try await lifecycle.runningRuntime(waitingThroughConfiguration: true) }
    defer { runtimeRequest.cancel() }

    try await lifecycle.prepareToExit()
    lifecycle.launch()
    lifecycle.startRunning()
    try await lifecycle.prepareToExit()

    #expect(lifecycle.phase.kind == .stopped)
    await #expect(throws: AppLifecycleError.stopped) { try await runtimeRequest.value }
  }

  /// A quit during startup waits for startup to settle and cleans up without exposing the runtime.
  @Test(arguments: [false, true])
  func stopsAfterStartupSettles(startupFails: Bool) async throws {
    let (releases, release) = AsyncStream<Void>.makeStream()
    defer { release.finish() }
    var shutdowns = 0
    let lifecycle = AppLifecycle {
      LifecycleTestRuntime(
        configuration: 0,
        onStartup: {
          for await _ in releases { break }
          if startupFails { throw LifecycleTestRuntime.Failure.startup }
        },
        onShutdown: { shutdowns += 1 }
      )
    }

    lifecycle.launch()
    let startup = try #require(lifecycle.transitionTask)
    let quit = Task.immediate { try await lifecycle.prepareToExit() }
    #expect(lifecycle.phase.kind == .starting)
    withObservationTracking {
      _ = lifecycle.phase
    } onChange: {
      MainActor.assumeIsolated {
        #expect(lifecycle.phase.kind == .shuttingDown)
      }
    }

    release.finish()
    await startup.value
    try await quit.value
    #expect(shutdowns == 1)
    #expect(lifecycle.phase.kind == .stopped)
  }

  /// A quit during restart uses the teardown already in progress and skips the replacement run.
  @Test
  func exitSupersedesRestart() async throws {
    let (releases, release) = AsyncStream<Void>.makeStream()
    defer { release.finish() }
    var creations = 0
    let lifecycle = AppLifecycle {
      creations += 1
      return LifecycleTestRuntime(
        configuration: creations,
        onShutdown: { for await _ in releases { break } }
      )
    }
    lifecycle.launch()
    _ = try await lifecycle.runningRuntime()

    lifecycle.restart()
    let shutdown = try #require(lifecycle.transitionTask)
    let quit = Task.immediate { try await lifecycle.prepareToExit() }
    release.finish()
    await shutdown.value
    try await quit.value

    #expect(creations == 1)
    #expect(lifecycle.phase.kind == .stopped)
  }

  /// A failed exit retains its destination when the host or the failure screen retries.
  @Test(arguments: [false, true])
  func exitCanRetryFailedShutdown(fromFailureScreen: Bool) async throws {
    var creations = 0
    var shutdowns = 0
    let lifecycle = AppLifecycle {
      creations += 1
      return LifecycleTestRuntime(
        configuration: 0,
        onShutdown: {
          shutdowns += 1
          if shutdowns == 1 { throw LifecycleTestRuntime.Failure.shutdown }
        }
      )
    }
    lifecycle.launch()
    _ = try await lifecycle.runningRuntime()

    await #expect(throws: LifecycleTestRuntime.Failure.shutdown) {
      try await lifecycle.prepareToExit()
    }
    #expect(lifecycle.phase.kind == .shutdownFailed)

    if fromFailureScreen {
      lifecycle.retryShutdown()
      let retry = try #require(lifecycle.transitionTask)
      await retry.value
    } else {
      try await lifecycle.prepareToExit()
    }
    #expect(creations == 1)
    #expect(shutdowns == 2)
    #expect(lifecycle.phase.kind == .stopped)
  }

  /// A waiter receives its error even when a phase observer immediately retries teardown.
  @Test
  func exitReportsFailureBeforeAnImmediateRetry() async throws {
    var shutdowns = 0
    let lifecycle = AppLifecycle {
      LifecycleTestRuntime(
        configuration: 0,
        onShutdown: {
          shutdowns += 1
          if shutdowns == 1 { throw LifecycleTestRuntime.Failure.shutdown }
        }
      )
    }
    lifecycle.launch()
    _ = try await lifecycle.runningRuntime()

    let quit = Task.immediate { try await lifecycle.prepareToExit() }
    withObservationTracking {
      _ = lifecycle.phase
    } onChange: {
      MainActor.assumeIsolated {
        lifecycle.retryShutdown()
      }
    }

    await #expect(throws: LifecycleTestRuntime.Failure.shutdown) { try await quit.value }
    await lifecycle.transitionTask?.value
    #expect(shutdowns == 2)
    #expect(lifecycle.phase.kind == .stopped)
  }

  #if os(macOS) && DEBUG
    /// A quit requested synchronously during construction follows the existing factory re-entry rule.
    @Test
    func exitFromTheRuntimeFactoryIsAProgrammerError() async {
      await #expect(processExitsWith: .failure) {
        await MainActor.run {
          var lifecycle: AppLifecycle<LifecycleTestRuntime>?
          lifecycle = AppLifecycle {
            _ = Task.immediate { try await lifecycle?.prepareToExit() }
            return LifecycleTestRuntime(configuration: 0)
          }
          lifecycle?.launch()
        }
      }
    }
  #endif
}
