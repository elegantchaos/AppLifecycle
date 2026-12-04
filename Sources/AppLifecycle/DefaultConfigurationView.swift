// -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-
//  Created by Sam Deane on 26/11/2026.
//  Copyright © 2026 Elegant Chaos Limited. All rights reserved.
// -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-

import SwiftUI

/// Offers a text-free start control or a warning with retry after a failed startup.
///
/// Apps can supply a custom configuration view to explain the error and offer repair.
public struct DefaultConfigurationView: View {
  /// Why the app is in configuration mode.
  private let reason: AppLifecycleConfigurationReason

  /// Starts a fresh runtime.
  private let start: @MainActor () -> Void

  /// Creates the standard presentation for the reason configuration opened.
  public init(reason: AppLifecycleConfigurationReason = .requested, start: @escaping @MainActor () -> Void) {
    self.reason = reason
    self.start = start
  }

  /// Shows either a play button or the standard failure presentation.
  public var body: some View {
    switch reason {
      case .requested:
        Button(action: start) {
          Image(systemName: "play.circle")
            .font(.largeTitle)
        }
        .buttonStyle(.borderless)
      case .startupFailed:
        DefaultFailureView(retry: start)
    }
  }
}

#Preview { DefaultConfigurationView {} }
