import AppKit
import IdleScreenRenderer
import OSLog

private let aquarium3DLogger = Logger(subsystem: "com.idlescreen.screensaver", category: "View")

/// Hosts the planted-tank web scene inside a saver view when the hidden
/// `IdleScreenAquariumSaver3D` default is on. Read-only: it loads the saved
/// checkpoint if there is one, resumes the scene, and never edits.
@MainActor
final class IdleScreenSaverAquarium3DHost {
  static let defaultsKey = "IdleScreenAquariumSaver3D"
  static let checkpointFileName = "planted-tank-v1.json"
  private static let maximumCheckpointBytes = 4_194_304

  enum Phase: Equatable {
    case idle
    case loading
    case running
    case failed
  }

  private(set) var phase = Phase.idle
  private var surface: IdleScreenAquariumWebSurface?
  private var generation = 0

  /// True while the web scene owns the view, so the pixel render is skipped.
  var isPresenting: Bool { phase == .loading || phase == .running }

  /// The app group suite first (what `defaults write <group id>` targets), then the
  /// extension's own domain.
  static func isEnabled(defaults: UserDefaults? = nil) -> Bool {
    if let defaults { return defaults.bool(forKey: defaultsKey) }
    let bundle = Bundle(for: IdleScreenSaverView.self)
    if let group = bundle.object(forInfoDictionaryKey: "IdleScreenAppGroupIdentifier") as? String,
      let suite = UserDefaults(suiteName: group), suite.object(forKey: defaultsKey) != nil
    {
      return suite.bool(forKey: defaultsKey)
    }
    return UserDefaults.standard.bool(forKey: defaultsKey)
  }

  /// Starts loading once; later calls are no-ops until `teardown()` resets it.
  /// A failed load stays failed for this start/stop cycle, so the pixel tank keeps drawing.
  func engage(in host: NSView, checkpointURL: URL) {
    guard phase == .idle else { return }
    guard let sceneURL = IdleScreenAquariumRuntime.sceneURL else {
      phase = .failed
      aquarium3DLogger.error("3D aquarium unavailable: runtime resource missing")
      return
    }
    phase = .loading
    generation &+= 1
    let token = generation
    let surface = IdleScreenAquariumWebSurface()
    self.surface = surface
    let web = surface.view
    // The saver's remote window reports itself occluded, which WebKit treats as a
    // hidden page that never paints. Turn off its occlusion check for this view.
    if web.responds(to: NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")) {
      web.setValue(false, forKey: "windowOcclusionDetectionEnabled")
    }
    web.frame = host.bounds
    web.autoresizingMask = [.width, .height]
    web.alphaValue = 0
    host.addSubview(web)
    Task { [weak self, weak surface] in
      guard let surface else { return }
      do {
        try await surface.load(sceneURL: sceneURL)
        guard let self, self.generation == token else { return }
        aquarium3DLogger.info("3D aquarium WebGL initialized")
        await self.restoreCheckpoint(into: surface, from: checkpointURL)
        guard self.generation == token else { return }
        try await surface.resume()
        guard self.generation == token else { return }
        web.alphaValue = 1
        self.phase = .running
        aquarium3DLogger.info("3D aquarium running")
      } catch {
        guard let self, self.generation == token else { return }
        self.fail(error)
      }
    }
  }

  private func restoreCheckpoint(
    into surface: IdleScreenAquariumWebSurface, from url: URL
  ) async {
    guard let data = Self.readCheckpoint(at: url) else {
      aquarium3DLogger.info("3D aquarium using default preset (no saved checkpoint)")
      return
    }
    do {
      _ = try await surface.restoreTank(from: data)
      aquarium3DLogger.info(
        "3D aquarium restored saved checkpoint bytes=\(data.count, privacy: .public)")
    } catch {
      aquarium3DLogger.error(
        "3D aquarium checkpoint rejected, using default preset: \(error.localizedDescription, privacy: .public)"
      )
    }
  }

  static func readCheckpoint(at url: URL) -> Data? {
    guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
    defer { try? handle.close() }
    guard let data = try? handle.read(upToCount: maximumCheckpointBytes + 1),
      !data.isEmpty, data.count <= maximumCheckpointBytes
    else { return nil }
    return data
  }

  private func fail(_ error: any Error) {
    if case IdleScreenAquariumWebSurface.SurfaceError.runtimeUnavailable(let detail) = error {
      aquarium3DLogger.error(
        "3D aquarium runtimeUnavailable: \(detail, privacy: .public); falling back to pixel tank")
    } else {
      aquarium3DLogger.error(
        "3D aquarium failed: \(error.localizedDescription, privacy: .public); falling back to pixel tank"
      )
    }
    release()
    phase = .failed
  }

  /// Frees the WebGL context and web view. Idempotent and synchronous; safe from `stopAnimation`.
  func teardown() {
    generation &+= 1
    release()
    phase = .idle
  }

  private func release() {
    surface?.releaseResources()
    surface = nil
  }
}
