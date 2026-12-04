// -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-
//  Created by Sam Deane on 04/12/2026.
//  Copyright © 2026 Elegant Chaos Limited. All rights reserved.
// -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-

/// The errors available while shutdown is blocked and the old runtime may still own resources.
public nonisolated struct AppLifecycleShutdownFailure: Sendable {
  /// The error thrown by the runtime's shutdown hook.
  public let error: any Error

  /// The original startup error when shutdown was cleaning up a partial startup.
  public let startupError: (any Error)?

  /// Makes a shutdown failure with the original startup error when applicable.
  public init(error: any Error, startupError: (any Error)? = nil) {
    self.error = error
    self.startupError = startupError
  }
}
