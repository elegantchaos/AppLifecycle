// -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-
//  Created by Sam Deane on 26/11/2026.
//  Copyright © 2026 Elegant Chaos Limited. All rights reserved.
// -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-

import SwiftUI

@MainActor public extension AppLifecycle {
  /// Presents the running view with default startup and shutdown presentations.
  ///
  /// Supply a configuration builder to offer repair after startup fails.
  /// It receives the reason configuration opened and an action to start a fresh runtime.
  func rootView<Running: View, Configuration: View>(
    @ViewBuilder running: (Runtime) -> Running,
    @ViewBuilder configuration: (AppLifecycleConfigurationReason, @escaping @MainActor () -> Void) -> Configuration = {
      reason, start in
      DefaultConfigurationView(reason: reason, start: start)
    }
  ) -> some View {
    rootView(
      running: running,
      startup: { _ in DefaultProgressView() },
      configuration: configuration
    )
  }

  /// Presents each phase with the environment available at that point.
  ///
  /// The startup builder receives early services. The running builder receives
  /// the full runtime and gets a fresh identity each run. The configuration builder
  /// receives the entry reason and can start a fresh runtime, including after
  /// startup has failed and cleanup has completed. The shutdown failure builder
  /// can retry cleanup on the same runtime. Omitted builders use text-free views.
  @ViewBuilder
  func rootView<Running: View, Startup: View, Configuration: View, Shutdown: View, ShutdownFailure: View>(
    @ViewBuilder running: (Runtime) -> Running,
    @ViewBuilder startup: (Runtime.StartupContext) -> Startup,
    @ViewBuilder configuration: (AppLifecycleConfigurationReason, @escaping @MainActor () -> Void) -> Configuration = {
      reason, start in
      DefaultConfigurationView(reason: reason, start: start)
    },
    @ViewBuilder shutdown: () -> Shutdown = { DefaultProgressView() },
    @ViewBuilder shutdownFailure: (
      AppLifecycleShutdownFailure,
      @escaping @MainActor () -> Void
    ) -> ShutdownFailure = { _, retry in DefaultFailureView(retry: retry) }
  ) -> some View {
    switch phase {
      case .idle:
        DefaultProgressView()
      case .starting(let context):
        startup(context)
      case .running(let runtime, let id):
        running(runtime).id(id)
      case .shuttingDown:
        shutdown()
      case .configuration(let reason):
        configuration(reason, startRunning)
      case .shutdownFailed(let failure):
        shutdownFailure(failure, retryShutdown)
      case .stopped:
        EmptyView()
    }
  }

  /// Presents run-scoped content in a secondary window or settings scene.
  /// The running content uses the same run identity as `rootView`. Outside the
  /// running phase this presents the fallback, which defaults to an empty view.
  @ViewBuilder
  func runningView<Running: View, Otherwise: View>(
    @ViewBuilder _ running: (Runtime) -> Running,
    @ViewBuilder otherwise: () -> Otherwise = { EmptyView() }
  ) -> some View {
    if case .running(let runtime, let id) = phase {
      running(runtime).id(id)
    } else {
      otherwise()
    }
  }
}
