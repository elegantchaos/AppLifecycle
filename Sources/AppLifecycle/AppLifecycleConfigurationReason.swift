// -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-
//  Created by Sam Deane on 04/12/2026.
//  Copyright © 2026 Elegant Chaos Limited. All rights reserved.
// -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-

/// Explains why the app is in configuration mode with no active runtime.
public nonisolated enum AppLifecycleConfigurationReason: Sendable {
  /// The host explicitly requested configuration at launch or during a run.
  case requested

  /// Startup failed and any resources acquired by the runtime have been released.
  case startupFailed(any Error)

  /// The startup error to show on the repair screen, if startup failed.
  public var startupError: (any Error)? {
    guard case .startupFailed(let error) = self else { return nil }
    return error
  }
}
