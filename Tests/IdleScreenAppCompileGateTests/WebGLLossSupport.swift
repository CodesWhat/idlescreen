import Foundation
import IdleScreenRenderer
import Testing

/// The editor and surface tests load the aquarium through WebKit, which a hosted runner can stop
/// serving WebGL to partway through the process. These wrappers record that as a process-wide loss
/// (see `WebGLProcessLoss`) and skip instead of fail, on hosted CI only. They make one attempt,
/// not the renderer suites' retry, so a refusal here counts as the double refusal.
extension IdleScreenPlantedTankEditor {
  func activateSkippingOnWebGLLoss() async throws {
    try skipIfWebGLLost()
    await activate()
    try skipIfWebGLRefused(errorMessage)
  }
}

extension IdleScreenAquariumWebSurface {
  func loadSkippingOnWebGLLoss(sceneURL: URL) async throws {
    try skipIfWebGLLost()
    do {
      try await load(sceneURL: sceneURL)
    } catch {
      try skipIfWebGLRefused(error.localizedDescription)
      throw error
    }
  }
}

private func skipIfWebGLLost() throws {
  do {
    try WebGLProcessLoss.throwIfLost()
  } catch let signal as WebGLProcessLoss.SkipSignal {
    try WebGLProcessLoss.skipTest(signal)
  }
}

private func skipIfWebGLRefused(_ message: String?) throws {
  guard let message, message.contains("WebGL unavailable") else { return }
  guard WebGLProcessLoss.recordDoubleRefusal() == .skip else { return }
  try WebGLProcessLoss.skipTest(
    WebGLProcessLoss.SkipSignal(reason: "WebGL refused on a hosted runner: \(message)"))
}
