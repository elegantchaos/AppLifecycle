// -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-
//  Created by Sam Deane on 04/12/2026.
//  Copyright © 2026 Elegant Chaos Limited. All rights reserved.
// -=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-=-

#if os(macOS)
  import AppKit
  import AppLifecycle
  import Observation

  /// Lets AppKit quit after the runtime finishes teardown, including after a retry.
  final class ExampleAppDelegate: NSObject, NSApplicationDelegate {
    /// The lifecycle whose runtime must be released before termination.
    private var lifecycle: AppLifecycle<CounterRuntime>?

    /// Watches for a successful retry after an earlier quit request was declined.
    private var exitObservation: Task<Void, Never>?

    /// Whether AppKit is currently waiting for a termination reply.
    private var isTerminationPending = false

    /// Ends phase observation if the delegate is released.
    isolated deinit {
      exitObservation?.cancel()
    }

    /// Gives termination handling the same lifecycle used by every window.
    func observe(_ lifecycle: AppLifecycle<CounterRuntime>) {
      self.lifecycle = lifecycle
      exitObservation?.cancel()
      exitObservation = Task { [weak self] in
        for await kind in Observations({ lifecycle.phase.kind }) where kind == .stopped {
          if self?.isTerminationPending == false {
            NSApp.terminate(nil)
          }
          return
        }
      }
    }

    /// Delays AppKit's quit until cleanup succeeds or the user can retry in the app.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
      guard let lifecycle, lifecycle.phase.kind != .stopped else { return .terminateNow }
      guard !isTerminationPending else { return .terminateLater }

      isTerminationPending = true
      Task {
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
  }
#endif
