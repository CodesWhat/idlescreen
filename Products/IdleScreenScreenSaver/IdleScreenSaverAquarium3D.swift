import AppKit
import IOKit.ps
import IdleScreenRenderer
import OSLog

private let aquarium3DLogger = Logger(subsystem: "com.idlescreen.screensaver", category: "View")

/// The slice of the web surface the host drives. The real surface conforms below; tests
/// substitute a fake so the state machine runs without WebGL.
@MainActor
protocol IdleScreenSaverAquarium3DSurface: AnyObject {
  var hostView: NSView { get }
  var onProcessTerminated: (@MainActor () -> Void)? { get set }
  func load(sceneURL: URL) async throws
  func restoreCheckpoint(_ data: Data) async throws
  func present(_ presentation: IdleScreenAquariumWebSurface.Presentation) async throws
  func applyPerformance(_ performance: IdleScreenSaverAquarium3DPerformance) async throws
  func resume() async throws
  func pause() async throws
  /// Draws one frame and leaves the scene stopped (Reduce Motion).
  func holdStill() async throws
  func releaseResources()
}

extension IdleScreenAquariumWebSurface: IdleScreenSaverAquarium3DSurface {
  var hostView: NSView { view }
  func restoreCheckpoint(_ data: Data) async throws { _ = try await restoreTank(from: data) }
  func holdStill() async throws { try await renderStillFrame() }
  func applyPerformance(_ performance: IdleScreenSaverAquarium3DPerformance) async throws {
    try await setRasterCeiling(performance.rasterCeiling)
    try await setFrameRateCap(performance.framesPerSecond)
  }
}

/// Render budget for the saver's 3D tank. The scene is pixel-art style, so a lower render
/// height costs little; the frame cap is the bigger saving.
struct IdleScreenSaverAquarium3DPerformance: Equatable {
  var framesPerSecond: Double
  var rasterCeiling: Int

  static let plugged = Self(framesPerSecond: 30, rasterCeiling: 864)
  static let conserving = Self(framesPerSecond: 20, rasterCeiling: 648)

  /// Battery power or Low Power Mode gets the conserving budget.
  static func current() -> Self {
    if ProcessInfo.processInfo.isLowPowerModeEnabled { return .conserving }
    let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue()
    let type = info.flatMap { IOPSGetProvidingPowerSourceType($0)?.takeUnretainedValue() }
    return (type as String?) == kIOPSBatteryPowerValue ? .conserving : .plugged
  }
}

/// Calls `handler` on the main run loop whenever the power source or Low Power Mode changes.
/// Returns the function that stops observing.
@MainActor
func observeIdleScreenSaverPowerChanges(
  _ handler: @escaping @MainActor () -> Void
) -> () -> Void {
  final class Box {
    let handler: @MainActor () -> Void
    init(_ h: @escaping @MainActor () -> Void) { handler = h }
  }
  let observer = NotificationCenter.default.addObserver(
    forName: NSNotification.Name.NSProcessInfoPowerStateDidChange, object: nil, queue: .main
  ) { _ in MainActor.assumeIsolated { handler() } }
  let box = Unmanaged.passRetained(Box(handler))
  let source = IOPSNotificationCreateRunLoopSource(
    { context in
      guard let context else { return }
      let box = Unmanaged<Box>.fromOpaque(context).takeUnretainedValue()
      MainActor.assumeIsolated { box.handler() }
    }, box.toOpaque()
  )?.takeRetainedValue()
  if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
  return {
    NotificationCenter.default.removeObserver(observer)
    if let source {
      CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
      CFRunLoopSourceInvalidate(source)
    }
    box.release()
  }
}

/// Calls `handler` on the main queue whenever the Reduce Motion setting changes.
/// Returns the function that stops observing.
@MainActor
func observeIdleScreenSaverReduceMotionChanges(
  _ handler: @escaping @MainActor () -> Void
) -> () -> Void {
  let center = NSWorkspace.shared.notificationCenter
  let observer = center.addObserver(
    forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil,
    queue: .main
  ) { _ in MainActor.assumeIsolated { handler() } }
  return { center.removeObserver(observer) }
}

/// Hosts the planted-tank web scene inside a saver view. Read-only: it loads the saved
/// checkpoint if there is one, resumes the scene (or holds a still frame when Reduce Motion
/// is on), and never edits. Any load or process
/// failure leaves the pixel tank drawing for the rest of the start/stop cycle.
@MainActor
final class IdleScreenSaverAquarium3DHost {
  static let checkpointFileName = "planted-tank-v1.json"
  private static let maximumCheckpointBytes = 4_194_304

  enum Phase: Equatable {
    case idle
    case loading
    case running
    case failed
  }

  private(set) var phase = Phase.idle
  private var surface: (any IdleScreenSaverAquarium3DSurface)?
  private var generation = 0
  private var desired = IdleScreenAquariumWebSurface.Presentation()
  private let makeSurface: () -> any IdleScreenSaverAquarium3DSurface
  private let sceneURL: () -> URL?
  private let performance: () -> IdleScreenSaverAquarium3DPerformance
  private let observePower: (@escaping @MainActor () -> Void) -> () -> Void
  private var stopObservingPower: (() -> Void)?
  private let reduceMotion: () -> Bool
  private let observeReduceMotion: (@escaping @MainActor () -> Void) -> () -> Void
  private var stopObservingReduceMotion: (() -> Void)?
  private var isHoldingStill = false

  init(
    makeSurface: @escaping () -> any IdleScreenSaverAquarium3DSurface = {
      IdleScreenAquariumWebSurface()
    },
    sceneURL: @escaping () -> URL? = { IdleScreenAquariumRuntime.sceneURL },
    performance: @escaping () -> IdleScreenSaverAquarium3DPerformance = {
      IdleScreenSaverAquarium3DPerformance.current()
    },
    observePower: @escaping (@escaping @MainActor () -> Void) -> () -> Void = {
      observeIdleScreenSaverPowerChanges($0)
    },
    reduceMotion: @escaping () -> Bool = {
      NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    },
    observeReduceMotion: @escaping (@escaping @MainActor () -> Void) -> () -> Void = {
      observeIdleScreenSaverReduceMotionChanges($0)
    }
  ) {
    self.observePower = observePower
    self.reduceMotion = reduceMotion
    self.observeReduceMotion = observeReduceMotion
    self.makeSurface = makeSurface
    self.sceneURL = sceneURL
    self.performance = performance
  }

  /// True while the web scene owns the view, so the pixel render is skipped.
  var isPresenting: Bool { phase == .loading || phase == .running }

  /// Loads once and updates the view in place until `teardown()` resets it.
  /// A failed load stays failed for this start/stop cycle, so the pixel tank keeps drawing.
  func engage(
    in host: NSView, checkpointURL: URL,
    presentation: IdleScreenAquariumWebSurface.Presentation = .init()
  ) {
    if desired != presentation {
      desired = presentation
      if phase == .running, let surface {
        let token = generation
        Task { [weak self] in
          guard let self, self.generation == token, self.desired == presentation else { return }
          do {
            try await surface.present(presentation)
          } catch {
            guard self.generation == token, self.desired == presentation else { return }
            self.fail(error)
          }
        }
      }
    }
    guard phase == .idle else { return }
    guard let sceneURL = sceneURL() else {
      phase = .failed
      aquarium3DLogger.error("3D aquarium unavailable: runtime resource missing")
      return
    }
    phase = .loading
    generation &+= 1
    let token = generation
    let surface = makeSurface()
    self.surface = surface
    surface.onProcessTerminated = { [weak self] in
      guard let self, self.generation == token else { return }
      self.fail(IdleScreenAquariumWebSurface.SurfaceError.runtimeUnavailable("web process ended"))
    }
    let web = surface.hostView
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
        // After the restore: a checkpoint sets its own raster height.
        let budget = self.performance()
        try await surface.applyPerformance(budget)
        guard self.generation == token else { return }
        let still = self.reduceMotion()
        if still {
          try await surface.holdStill()
        } else {
          try await surface.resume()
        }
        guard self.generation == token else { return }
        // A display can change roles while the surface loads. Reconcile before revealing it.
        var applied: IdleScreenAquariumWebSurface.Presentation?
        while applied != self.desired {
          let requested = self.desired
          try await surface.present(requested)
          applied = requested
          guard self.generation == token else { return }
        }
        self.isHoldingStill = still
        web.alphaValue = 1
        self.phase = .running
        self.stopObservingPower = self.observePower { [weak self] in
          self?.reapplyPerformance(generation: token)
        }
        self.stopObservingReduceMotion = self.observeReduceMotion { [weak self] in
          self?.applyReduceMotion(generation: token)
        }
        // The setting may have changed while startup was awaiting, before the observer existed.
        self.applyReduceMotion(generation: token)
        aquarium3DLogger.info(
          "3D aquarium running fps=\(budget.framesPerSecond, privacy: .public) rasterCeiling=\(budget.rasterCeiling, privacy: .public) still=\(still, privacy: .public)"
        )
      } catch {
        guard let self, self.generation == token else { return }
        self.fail(error)
      }
    }
  }

  /// Power source or Low Power Mode changed while running: re-apply the frame and raster budget.
  private func reapplyPerformance(generation token: Int) {
    guard phase == .running, generation == token, let surface else { return }
    let budget = performance()
    Task { [weak self] in
      do {
        try await surface.applyPerformance(budget)
        // A raster ceiling change resizes and clears the canvas, so redraw the held frame.
        if self?.generation == token, self?.isHoldingStill == true {
          try await surface.holdStill()
        }
      } catch {
        guard let self, self.generation == token else { return }
        self.fail(error)
      }
    }
  }

  /// Reduce Motion changed while running: hold a still frame, or start animating again.
  private func applyReduceMotion(generation token: Int) {
    guard phase == .running, generation == token, let surface else { return }
    let still = reduceMotion()
    guard still != isHoldingStill else { return }
    isHoldingStill = still
    Task { [weak self] in
      do {
        if still {
          try await surface.pause()
        } else {
          try await surface.resume()
        }
      } catch {
        guard let self, self.generation == token else { return }
        self.fail(error)
      }
    }
  }

  private func restoreCheckpoint(
    into surface: any IdleScreenSaverAquarium3DSurface, from url: URL
  ) async {
    guard let data = Self.readCheckpoint(at: url) else {
      aquarium3DLogger.info("3D aquarium using default preset (no saved checkpoint)")
      return
    }
    do {
      try await surface.restoreCheckpoint(data)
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
    stopObservingPower?()
    stopObservingPower = nil
    stopObservingReduceMotion?()
    stopObservingReduceMotion = nil
    isHoldingStill = false
    surface?.onProcessTerminated = nil
    surface?.releaseResources()
    surface = nil
  }
}
