import Foundation
import IdleScreenCore
import IdleScreenRenderer

/// Product-edge helpers shared by the app and the saver for the aquarium.
enum IdleScreenAquariumProduct {
  /// The directory both hosts keep the planted-tank checkpoint in. The app
  /// writes it and the saver reads it, so they must resolve the same place.
  static func storeDirectory(bundle: Bundle = .main) -> URL {
    #if DEBUG
      let arguments = ProcessInfo.processInfo.arguments
      if let index = arguments.firstIndex(of: "--aquarium-store-path"), index + 1 < arguments.count
      {
        return URL(fileURLWithPath: arguments[index + 1]).deletingLastPathComponent()
      }
      if bundle.bundleIdentifier?.hasPrefix("com.idlescreen.aquarium-qa.") == true,
        let path = bundle.object(forInfoDictionaryKey: "IdleScreenAquariumQAStorePath") as? String,
        path.hasPrefix("/")
      {
        return URL(fileURLWithPath: path).deletingLastPathComponent()
      }
    #endif
    let enabled = String(
      describing: bundle.object(forInfoDictionaryKey: "IdleScreenSharedContainerEnabled") ?? "NO"
    ).uppercased()
    if ["YES", "TRUE", "1"].contains(enabled),
      let identifier = bundle.object(forInfoDictionaryKey: "IdleScreenAppGroupIdentifier")
        as? String,
      let paths = IdleScreenSharedContainer.locate(appGroupIdentifier: identifier)
    {
      return paths.rootURL
    }
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[
      0]
    return support.appending(path: "IdleScreen Development", directoryHint: .isDirectory)
  }

  /// The pixel tank runs on the process-shared tick so panorama and
  /// multi-display views draw the same frame; every other pattern keeps its
  /// own session time.
  @MainActor
  static func sceneElapsed(
    configuration: IdleScreenRendererConfiguration, mode: IdleScreenRendererMode,
    sessionElapsed: TimeInterval, clock: IdleScreenAquariumSceneClock
  ) -> TimeInterval {
    guard mode == .generative, configuration.patternRawValue == "aquarium" else {
      return sessionElapsed
    }
    return clock.elapsed()
  }
}
