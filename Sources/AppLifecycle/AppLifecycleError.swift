// -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-
//  Created by Sam Deane on 26/11/2026.
//  Copyright © 2026 Elegant Chaos Limited. All rights reserved.
// -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-

/// Reports a lifecycle operation that cannot proceed.
public enum AppLifecycleError: Error, Equatable {
  /// The app is in configuration mode, which has no runtime until it is started again.
  case configurationMode

  /// The runtime has stopped for process exit.
  case stopped

  /// The runtime factory tried to prepare for exit before it returned.
  case runtimeFactoryReentry
}
