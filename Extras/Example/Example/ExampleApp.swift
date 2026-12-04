// -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-
//  Created by Sam Deane on 26/11/2026.
//  Copyright © 2026 Elegant Chaos Limited. All rights reserved.
// -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-

import AppLifecycle
import Foundation
import SwiftUI

#if os(macOS)
  import AppKit
#endif

/// Demonstrates startup, offline configuration, and replacing a complete service graph.
@main
struct ExampleApp: App {
  #if os(macOS)
    /// Coordinates AppKit termination with runtime cleanup.
    @NSApplicationDelegateAdaptor(ExampleAppDelegate.self) private var appDelegate
  #endif

  /// The demo's process-lifetime storage configuration.
  @State private var configuration: CounterConfiguration

  /// Places each window in the phase shared by the application.
  @State private var lifecycle: AppLifecycle<CounterRuntime>

  /// Chooses the launch path without constructing normal services.
  init() {
    let configuration = CounterConfiguration()
    let arguments = ProcessInfo.processInfo.arguments
    configuration.failsNextShutdown = arguments.contains("--fail-shutdown")
    let startupDelay: Duration? = arguments.contains("--slow-startup") ? .seconds(5) : nil
    var shouldFailStartup = arguments.contains("--fail-startup")
    let lifecycle = AppLifecycle {
      if shouldFailStartup {
        shouldFailStartup = false
        throw DemonstrationStartupError()
      }
      return configuration.makeRuntime(startupDelay: startupDelay)
    }
    _configuration = State(initialValue: configuration)
    _lifecycle = State(initialValue: lifecycle)
    #if os(macOS)
      appDelegate.observe(lifecycle)
    #endif
    lifecycle.launch(in: Self.launchMode(arguments: arguments))
  }

  /// Reads the launch argument or the macOS startup modifier.
  private static func launchMode(arguments: [String]) -> AppLifecycle<CounterRuntime>.LaunchMode {
    #if os(macOS)
      if NSEvent.modifierFlags.contains(.shift) {
        return .configuration
      }
    #endif
    return .requested(arguments: arguments)
  }

  /// Hosts the phase-specific demo environments and the macOS configuration command.
  var body: some Scene {
    WindowGroup("Counter Lifecycle") {
      CounterDemoView(configuration: configuration, lifecycle: lifecycle)
        .frame(minWidth: 300, minHeight: 300)
    }
    .defaultSize(width: 520, height: 480)
    #if os(macOS)
      .commands {
        CommandGroup(after: .appSettings) {
          Button("Configure Counter…", action: lifecycle.enterConfiguration)
          .disabled(lifecycle.phase.runtime == nil)
        }
      }
    #endif
  }

  /// Simulates a single startup failure so the repair flow can be tried from Xcode.
  private struct DemonstrationStartupError: LocalizedError {
    /// The message presented above the example’s repair controls.
    var errorDescription: String? { String(localized: "Startup failed for this demonstration.") }
  }
}
