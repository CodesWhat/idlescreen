import Foundation
import Testing
import os

/// Hosted macOS runners sometimes lose WebGL partway through a test process: after a number of good
/// surfaces every load is refused, the one retry fails too, and every later WebGL test fails the
/// same way no matter what the code does. This marks WebGL as lost for the rest of the process so
/// the remaining WebGL tests skip instead of fail.
///
/// It only ever skips on hosted CI (`GITHUB_ACTIONS=true`) with `IDLESCREEN_REQUIRE_WEBGL` unset.
/// Locally, or with the require flag, a refusal fails the test exactly as before.
///
/// This file has no renderer dependency so the app compile-gate bundle compiles it too.
enum WebGLProcessLoss {
  enum Verdict: Equatable {
    case fail
    case skip
  }

  struct Policy: Equatable {
    var isHostedCI: Bool
    var requireWebGL: Bool

    static var current: Policy {
      let environment = ProcessInfo.processInfo.environment
      return Policy(
        isHostedCI: environment["GITHUB_ACTIONS"] == "true",
        requireWebGL: environment["IDLESCREEN_REQUIRE_WEBGL"] == "1")
    }
  }

  /// A refused-twice load skips only where a hosted runner is the likely cause and nobody demanded
  /// WebGL. Anything else (a first refusal that a retry fixed, a local run, a required run) fails.
  static func verdict(refusedTwice: Bool, isHostedCI: Bool, requireWebGL: Bool) -> Verdict {
    refusedTwice && isHostedCI && !requireWebGL ? .skip : .fail
  }

  /// Thrown instead of the original failure when the process has lost WebGL and the policy says to
  /// skip. `skipTest` turns it into a Swift Testing cancellation.
  struct SkipSignal: Error, Equatable {
    var reason: String
  }

  /// Process-wide record of whether WebGL has been lost. The shared instance is what the tests use;
  /// unit tests build their own so they never poison the real one.
  final class Tracker: Sendable {
    static let shared = Tracker()

    private let lost = OSAllocatedUnfairLock(initialState: false)

    var isLost: Bool { lost.withLock { $0 } }

    /// Marks WebGL lost. Returns true only for the call that flipped it, so the log line prints once.
    @discardableResult
    func markLost() -> Bool {
      lost.withLock { value in
        let flipped = !value
        value = true
        return flipped
      }
    }
  }

  static let lostLogLine =
    "IdleScreen test: WebGL lost for this process on hosted CI; skipping remaining WebGL tests"

  /// Throws `SkipSignal` when the process already lost WebGL and the policy skips.
  static func throwIfLost(tracker: Tracker = .shared, policy: Policy = .current) throws {
    guard tracker.isLost,
      verdict(
        refusedTwice: true, isHostedCI: policy.isHostedCI, requireWebGL: policy.requireWebGL)
        == .skip
    else { return }
    throw SkipSignal(reason: "WebGL was lost earlier in this process on a hosted runner")
  }

  /// Records a double refusal. Returns the verdict for the test that hit it; on `.skip` it also
  /// marks the process lost and prints the one log line.
  static func recordDoubleRefusal(
    tracker: Tracker = .shared, policy: Policy = .current, log: (String) -> Void = { print($0) }
  ) -> Verdict {
    let result = verdict(
      refusedTwice: true, isHostedCI: policy.isHostedCI, requireWebGL: policy.requireWebGL)
    if result == .skip, tracker.markLost() { log(lostLogLine) }
    return result
  }

  /// Converts a `SkipSignal` into a Swift Testing cancellation, which reports the test as skipped.
  /// A no-op outside a running test (the capability probe runs at plan time).
  static func skipTest(_ signal: SkipSignal) throws {
    guard Test.current != nil else { return }
    try Test.cancel(Comment(rawValue: signal.reason))
  }

  /// Runs `body`; a `SkipSignal` from it becomes a skipped test.
  static func skippingOnLoss<T>(
    isolation: isolated (any Actor)? = #isolation, _ body: () async throws -> T
  ) async throws -> T {
    do {
      return try await body()
    } catch let signal as SkipSignal {
      try skipTest(signal)
      throw signal
    }
  }
}
