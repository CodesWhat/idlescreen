import Foundation
import WebKit

@testable import IdleScreenRenderer

extension IdleScreenAquariumWebSurface {
  /// Hosted runners' GPU sometimes refuses a WebGL context on first try. Retries the load once, and
  /// only for that context-creation failure, so "scene did not initialize" and every other
  /// deterministic regression fails on the first attempt.
  /// `onAttempt` runs before each load so a test can count attempts even when the load throws.
  /// Every refusal logs the browser's own `webglcontextcreationerror` reason, so a hosted-runner
  /// failure names the cause instead of only the scene's generic "could not start" text.
  func loadRetryingTransientWebGLFailure(
    sceneURL: URL, onAttempt: () -> Void = {}
  ) async throws {
    let userContent = view.configuration.userContentController
    userContent.addUserScript(WebGLCapability.creationErrorScript)
    if WebGLCapability.forcedUnavailable {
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
