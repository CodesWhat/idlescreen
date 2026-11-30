import Foundation
import Testing

@testable import IdleScreenRenderer

@Suite("WebGL process loss decision")
struct WebGLProcessLossDecisionTests {
  @Test(
    arguments: [
      (
        refusedTwice: true, isHostedCI: true, requireWebGL: false,
        expected: WebGLProcessLoss.Verdict.skip
      ),
      (true, true, true, .fail),
      (true, false, false, .fail),
      (true, false, true, .fail),
      (false, true, false, .fail),
      (false, true, true, .fail),
      (false, false, false, .fail),
      (false, false, true, .fail),
    ])
  func onlyADoubleRefusalOnHostedCIWithoutRequireSkips(
    refusedTwice: Bool, isHostedCI: Bool, requireWebGL: Bool, expected: WebGLProcessLoss.Verdict
  ) {
    #expect(
      WebGLProcessLoss.verdict(
        refusedTwice: refusedTwice, isHostedCI: isHostedCI, requireWebGL: requireWebGL) == expected)
  }

  @Test func theTrackerFlipsOnceAndTheLogLinePrintsOnce() {
    let tracker = WebGLProcessLoss.Tracker()
    let hosted = WebGLProcessLoss.Policy(isHostedCI: true, requireWebGL: false)
    var lines: [String] = []
    #expect(!tracker.isLost)
    #expect(
      WebGLProcessLoss.recordDoubleRefusal(tracker: tracker, policy: hosted) { lines.append($0) }
        == .skip)
    #expect(
      WebGLProcessLoss.recordDoubleRefusal(tracker: tracker, policy: hosted) { lines.append($0) }
        == .skip)
    #expect(tracker.isLost)
    #expect(lines == [WebGLProcessLoss.lostLogLine])
  }

  @Test func aFailingVerdictNeverMarksTheProcessLost() {
    let tracker = WebGLProcessLoss.Tracker()
    var lines: [String] = []
    for policy in [
      WebGLProcessLoss.Policy(isHostedCI: false, requireWebGL: false),
      WebGLProcessLoss.Policy(isHostedCI: true, requireWebGL: true),
    ] {
      #expect(
        WebGLProcessLoss.recordDoubleRefusal(tracker: tracker, policy: policy) { lines.append($0) }
          == .fail)
    }
    #expect(!tracker.isLost && lines.isEmpty)
  }

  @Test func aLostTrackerSkipsOnlyUnderTheHostedPolicy() throws {
    let tracker = WebGLProcessLoss.Tracker()
    tracker.markLost()
    #expect(throws: WebGLProcessLoss.SkipSignal.self) {
      try WebGLProcessLoss.throwIfLost(
        tracker: tracker, policy: .init(isHostedCI: true, requireWebGL: false))
    }
    try WebGLProcessLoss.throwIfLost(
      tracker: tracker, policy: .init(isHostedCI: false, requireWebGL: false))
    try WebGLProcessLoss.throwIfLost(
      tracker: tracker, policy: .init(isHostedCI: true, requireWebGL: true))
    try WebGLProcessLoss.throwIfLost(
      tracker: WebGLProcessLoss.Tracker(), policy: .init(isHostedCI: true, requireWebGL: false))
  }

  @Test func theTrackerIsSafeToFlipFromManyTasks() async {
    let tracker = WebGLProcessLoss.Tracker()
    let flips = await withTaskGroup(of: Bool.self, returning: Int.self) { group in
      for _ in 0..<64 { group.addTask { tracker.markLost() } }
      return await group.reduce(0) { $0 + ($1 ? 1 : 0) }
    }
    #expect(flips == 1 && tracker.isLost)
  }
}

/// Drives the real load helper against a page whose WebGL is hidden, the same hook
/// `IDLESCREEN_FORCE_NO_WEBGL=1` uses, so the double-refusal path runs on any host.
extension WebGLSurfaceSuites {
  @Suite("WebGL process loss after a double refusal", .timeLimit(.minutes(2)))
  @MainActor
  struct WebGLProcessLossRefusalTests {
    private func refuse(
      tracker: WebGLProcessLoss.Tracker, policy: WebGLProcessLoss.Policy
    ) async throws -> (error: any Error, attempts: Int, surface: IdleScreenAquariumWebSurface) {
      let surface = IdleScreenAquariumWebSurface()
      let scene = try #require(IdleScreenAquariumRuntime.sceneURL)
      var attempts = 0
      do {
        try await surface.loadRetryingTransientWebGLFailure(
          sceneURL: scene, tracker: tracker, policy: policy, hideWebGL: true,
          onAttempt: { attempts += 1 })
      } catch {
        return (error, attempts, surface)
      }
      Issue.record("load succeeded with WebGL hidden")
      throw CancellationError()
    }

    @Test func hostedCIMarksTheProcessLostAndSkipsLaterLoadsWithoutLoading() async throws {
      let tracker = WebGLProcessLoss.Tracker()
      let hosted = WebGLProcessLoss.Policy(isHostedCI: true, requireWebGL: false)
      let first = try await refuse(tracker: tracker, policy: hosted)
      defer { first.surface.releaseResources() }
      #expect(first.error is WebGLProcessLoss.SkipSignal)
      #expect(first.attempts == 2)
      #expect(tracker.isLost)

      let later = try await refuse(tracker: tracker, policy: hosted)
      defer { later.surface.releaseResources() }
      #expect(later.error is WebGLProcessLoss.SkipSignal)
      #expect(later.attempts == 0)
      #expect(later.surface.view.url == nil)
    }

    @Test(arguments: [
      WebGLProcessLoss.Policy(isHostedCI: false, requireWebGL: false),
      WebGLProcessLoss.Policy(isHostedCI: true, requireWebGL: true),
    ])
    func localOrRequiredRunsStillFailTheRefusal(policy: WebGLProcessLoss.Policy) async throws {
      let tracker = WebGLProcessLoss.Tracker()
      let result = try await refuse(tracker: tracker, policy: policy)
      defer { result.surface.releaseResources() }
      #expect(WebGLCapability.isWebGLUnavailable(result.error))
      #expect(result.attempts == 2)
      #expect(!tracker.isLost)
    }
  }
}
