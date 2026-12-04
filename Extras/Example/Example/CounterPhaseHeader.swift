// -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-
//  Created by Sam Deane on 26/11/2026.
//  Copyright © 2026 Elegant Chaos Limited. All rights reserved.
// -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-

import AppLifecycle
import Foundation
import SwiftUI

/// Names the current lifecycle phase and explains what is available in it.
struct CounterPhaseHeader: View {
  /// The phase being described.
  let phase: AppLifecycle<CounterRuntime>.Phase

  /// The phase title, its symbol, and an explanation of the services it offers.
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Counter Lifecycle")
        .font(.subheadline)
        .foregroundStyle(.secondary)
      Label(title, systemImage: symbol)
        .font(.largeTitle.weight(.semibold))
        .accessibilityAddTraits(.isHeader)
      Text(detail)
        .foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(16)
    .background(.tint.opacity(0.09), in: .rect(cornerRadius: 14))
  }

  /// The short name of the phase.
  private var title: LocalizedStringResource {
    switch phase {
      case .idle: "Launching"
      case .starting: "Starting"
      case .running: "Running"
      case .shuttingDown: "Shutting Down"
      case .configuration(.requested): "Configuration"
      case .configuration(.startupFailed): "Startup Failed"
      case .shutdownFailed: "Shutdown Failed"
      case .stopped: "Stopped"
    }
  }

  /// The symbol shown beside the phase name.
  private var symbol: String {
    switch phase {
      case .idle: "clock"
      case .starting: "arrow.clockwise"
      case .running: "checkmark.circle"
      case .shuttingDown: "stop.circle"
      case .stopped: "checkmark.circle"
      case .configuration(.requested): "slider.horizontal.3"
      case .configuration(.startupFailed), .shutdownFailed: "exclamationmark.triangle"
    }
  }

  /// What someone using the demo can do in this phase.
  private var detail: LocalizedStringResource {
    switch phase {
      case .idle:
        "The app has not launched yet."
      case .starting:
        "The display settings are ready while the counter loads its storage."
      case .running:
        "The counter is open and its services are ready."
      case .shuttingDown:
        "The current runtime is closing the counter and stopping observation."
      case .configuration(.requested):
        "The counter is offline. Choose or seed storage, then start a fresh runtime."
      case .configuration(.startupFailed):
        "Retry startup or change storage before trying again."
      case .shutdownFailed:
        "Shutdown must finish before you can change storage or start a new counter."
      case .stopped:
        "The counter is closed and the app can quit."
    }
  }
}

#Preview("Configuration") {
  CounterPhaseHeader(phase: .configuration(.requested))
    .padding()
}

#Preview("Shutdown failed") {
  CounterPhaseHeader(phase: .shutdownFailed(AppLifecycleShutdownFailure(error: CocoaError(.fileWriteUnknown))))
    .padding()
}
