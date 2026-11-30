import Foundation
import Testing
import WebKit

@testable import IdleScreenRenderer

extension IdleScreenAquariumWebSurface {
  /// Hosted runners' GPU sometimes refuses a WebGL context on first try. Retries the load once, and
  /// only for that context-creation failure, so "scene did not initialize" and every other
  /// deterministic regression fails on the first attempt.
  /// `onAttempt` runs before each load so a test can count attempts even when the load throws.
  /// Every refusal logs the browser's own `webglcontextcreationerror` reason, so a hosted-runner
  /// failure names the cause instead of only the scene's generic "could not start" text.
  ///
  /// On a hosted runner that refuses twice, WebGL is marked lost for the rest of the process and
  /// this test, and every later one that gets here, is skipped instead of failed. Locally, or with
  /// `IDLESCREEN_REQUIRE_WEBGL=1`, the refusal still throws. See `WebGLProcessLoss`.
  func loadRetryingTransientWebGLFailure(
    sceneURL: URL, onAttempt: () -> Void = {}
  ) async throws {
    try await WebGLProcessLoss.skippingOnLoss {
      try await loadRetryingTransientWebGLFailure(
        sceneURL: sceneURL, tracker: .shared, policy: .current,
        hideWebGL: WebGLCapability.forcedUnavailable, onAttempt: onAttempt)
    }
  }

  /// The retry and process-loss logic with its inputs injected so tests can drive every branch.
  /// Throws `WebGLProcessLoss.SkipSignal` where the public overload skips the test.
  func loadRetryingTransientWebGLFailure(
    sceneURL: URL, tracker: WebGLProcessLoss.Tracker, policy: WebGLProcessLoss.Policy,
    hideWebGL: Bool, onAttempt: () -> Void = {}
  ) async throws {
    // The capability probe runs at plan time, outside any test: it must never flip the tracker.
    let tracksLoss = Test.current != nil
    if tracksLoss { try WebGLProcessLoss.throwIfLost(tracker: tracker, policy: policy) }
    let userContent = view.configuration.userContentController
    userContent.addUserScript(WebGLCapability.creationErrorScript)
    if hideWebGL {
      userContent.addUserScript(WebGLCapability.hideWebGLScript)
    }
    do {
      onAttempt()
      try await load(sceneURL: sceneURL)
    } catch SurfaceError.runtimeUnavailable(let detail) where detail.hasPrefix("WebGL unavailable")
    {
      let reason = await webGLCreationErrors()
      guard await resetFailedLoad() else { throw SurfaceError.runtimeUnavailable(detail) }
      print(
        "IdleScreen test: WebGL context refused (\(detail)); browser reason: \(reason); "
          + "retrying load once")
      try await Task.sleep(for: .milliseconds(500))
      onAttempt()
      do {
        try await load(sceneURL: sceneURL)
      } catch SurfaceError.runtimeUnavailable(let second)
        where second.hasPrefix("WebGL unavailable")
      {
        print(
          "IdleScreen test: WebGL context refused again (\(second)); "
            + "browser reason: \(await webGLCreationErrors())")
        if tracksLoss,
          WebGLProcessLoss.recordDoubleRefusal(tracker: tracker, policy: policy) == .skip
        {
          throw WebGLProcessLoss.SkipSignal(
            reason: "WebGL refused twice on a hosted runner: \(second)")
        }
        throw SurfaceError.runtimeUnavailable(second)
      }
    }
  }

  /// The `statusMessage` of each `webglcontextcreationerror` the page saw, or a note that none
  /// arrived (the page never asked, or the browser gave no reason).
  private func webGLCreationErrors() async -> String {
    let script = "JSON.stringify(window.__idleScreenWebGLCreationErrors || [])"
    let value = try? await view.evaluateJavaScript(script)
    guard let json = value as? String, json != "[]" else { return "none reported" }
    return json
  }
}
