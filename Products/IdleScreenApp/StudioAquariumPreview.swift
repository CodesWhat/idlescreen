import AppKit
import Foundation
import IdleScreenRenderer
import OSLog
import Observation
import SwiftUI

private let studioAquariumPreviewLogger = Logger(
  subsystem: "com.idlescreen.app", category: "StudioAquariumPreview")

/// The slice of the web surface the Studio preview drives. The real surface conforms below;
/// tests substitute a fake so the state machine runs without WebGL.
@MainActor
protocol IdleScreenStudioAquariumPreviewSurface: AnyObject {
  var hostView: NSView { get }
  var onProcessTerminated: (@MainActor () -> Void)? { get set }
  func load(sceneURL: URL) async throws
  func restoreCheckpoint(_ data: Data) async throws
  func present(_ presentation: IdleScreenAquariumWebSurface.Presentation) async throws
  func applyBudget(framesPerSecond: Double, rasterCeiling: Int) async throws
  func shrimpStock() async throws -> [IdleScreenAquariumWebSurface.StockAnimal]
  func resume() async throws
  func pause() async throws
  /// Draws one frame and leaves the scene stopped (Reduce Motion).
  func holdStill() async throws
  func releaseResources()
}

extension IdleScreenAquariumWebSurface: IdleScreenStudioAquariumPreviewSurface {
  var hostView: NSView { view }
  func restoreCheckpoint(_ data: Data) async throws { _ = try await restoreTank(from: data) }
  func holdStill() async throws { try await renderStillFrame() }
  func applyBudget(framesPerSecond: Double, rasterCeiling: Int) async throws {
    try await setRasterCeiling(rasterCeiling)
    try await setFrameRateCap(framesPerSecond)
  }
}

/// Calls `handler` on the main queue whenever the Reduce Motion setting changes.
/// Returns the function that stops observing.
@MainActor
func observeIdleScreenAppReduceMotionChanges(
  _ handler: @escaping @MainActor () -> Void
) -> () -> Void {
  let center = NSWorkspace.shared.notificationCenter
  let observer = center.addObserver(
    forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil,
    queue: .main
  ) { _ in MainActor.assumeIsolated { handler() } }
  return { center.removeObserver(observer) }
}

/// Shows the saver's 3D tank inside the Scene tab's preview when the Aquarium scene is selected.
/// Read-only: it loads the checkpoint the Aquarium tab saved, resumes the scene (or holds one
/// still frame when Reduce Motion is on), and never edits or writes. A load or web-process failure leaves the Metal pixel tank showing.
@MainActor
@Observable
final class IdleScreenStudioAquariumPreview {
  enum Phase: Equatable {
    case idle
    case loading
    case running
    case failed
  }

  static let framesPerSecond = 30.0
  static let rasterCeiling = 648

  private(set) var phase = Phase.idle
  private(set) var hostView: NSView?
  private(set) var shrimp: [IdleScreenAquariumWebSurface.StockAnimal] = []
  private var request = 0
  @ObservationIgnored private var requestedPresentation: IdleScreenAquariumWebSurface.Presentation?

  /// Only a matching surface can publish stock. Do not recreate the simulation when
  /// changing lenses, moving between displays or switching a saved look.
  func update(_ presentation: IdleScreenAquariumWebSurface.Presentation) async {
    guard phase == .running, let surface else { return }
    guard requestedPresentation != presentation else { return }
    requestedPresentation = presentation
    request &+= 1
    let current = request
    let token = generation
    do {
      try await surface.present(presentation)
      guard generation == token, request == current else { return }
      await refreshStock()
    } catch {
      guard generation == token, request == current else { return }
      fail(error)
    }
  }

  func refreshStock() async {
    guard phase == .running, let surface else { return }
    let token = generation
    let current = request
    guard let residents = try? await surface.shrimpStock(),
      token == generation, current == request, residents != shrimp
    else { return }
    shrimp = residents
  }

  @ObservationIgnored private var surface: (any IdleScreenStudioAquariumPreviewSurface)?
  @ObservationIgnored private var generation = 0
  @ObservationIgnored private let makeSurface: () -> any IdleScreenStudioAquariumPreviewSurface
  @ObservationIgnored private let sceneURL: () -> URL?
  @ObservationIgnored private let readCheckpoint: () async -> Data?
  @ObservationIgnored private let reduceMotion: () -> Bool
  @ObservationIgnored private let observeReduceMotion:
    (@escaping @MainActor () -> Void) -> () -> Void
  @ObservationIgnored private var stopObservingReduceMotion: (() -> Void)?
  @ObservationIgnored private var isHoldingStill = false

  init(
    makeSurface: @escaping () -> any IdleScreenStudioAquariumPreviewSurface = {
      IdleScreenAquariumWebSurface()
    },
    sceneURL: @escaping () -> URL? = { IdleScreenAquariumRuntime.sceneURL },
    readCheckpoint: @escaping () async -> Data? = IdleScreenStudioAquariumPreview
      .readEditorCheckpoint,
    reduceMotion: @escaping () -> Bool = {
      NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    },
    observeReduceMotion: @escaping (@escaping @MainActor () -> Void) -> () -> Void = {
      observeIdleScreenAppReduceMotionChanges($0)
    }
  ) {
    self.reduceMotion = reduceMotion
    self.observeReduceMotion = observeReduceMotion
    self.makeSurface = makeSurface
    self.sceneURL = sceneURL
    self.readCheckpoint = readCheckpoint
  }

  /// The checkpoint the Aquarium tab's editor saves. Nil when none is saved or it is unreadable.
  /// The compile gate has no store, the way `IdleScreenPlantedTankEditor.makeWorkspaceEditor` does.
  @Sendable
  static func readEditorCheckpoint() async -> Data? {
    #if IDLESCREEN_APP_COMPILE_GATE
      return nil
    #else
      let store = IdleScreenPlantedTankStore(
        fileURL: IdleScreenAquariumProduct.storeDirectory()
          .appendingPathComponent("planted-tank-v1.json"))
      return try? await store.read().data
    #endif
  }

  /// Whether the Scene preview shows the 3D tank instead of the Metal frame. The saver keeps
  /// the pixel tank on quiet displays. Reduce Motion still shows it, as one held frame.
  static func shouldPresent(
    patternRawValue: String, mode: IdleScreenRendererMode, isQuietDisplay: Bool
  ) -> Bool {
    patternRawValue == "aquarium" && mode != .camera && !isQuietDisplay
  }

  /// True while the 3D view is loading or showing, so the loupe has nothing to magnify.
  var isPresenting: Bool { phase == .loading || phase == .running }

  /// Starts loading. A no-op while loading or running, and after a failure until `stop()`.
  func start(
    presentation: @escaping @MainActor () -> IdleScreenAquariumWebSurface.Presentation? = { nil }
  ) {
    guard phase == .idle else { return }
    guard let sceneURL = sceneURL() else {
      phase = .failed
      studioAquariumPreviewLogger.error("3D aquarium preview unavailable: runtime resource missing")
      return
    }
    phase = .loading
    generation &+= 1
    let token = generation
    let surface = makeSurface()
    self.surface = surface
    hostView = surface.hostView
    surface.onProcessTerminated = { [weak self] in
      guard let self, self.generation == token else { return }
      self.fail(IdleScreenAquariumWebSurface.SurfaceError.runtimeUnavailable("web process ended"))
    }
    let readCheckpoint = readCheckpoint
    Task { [weak self] in
      do {
        try await surface.load(sceneURL: sceneURL)
        guard let self, self.generation == token else { return }
        let checkpoint = await readCheckpoint()
        guard self.generation == token else { return }
        if let checkpoint {
          do {
            try await surface.restoreCheckpoint(checkpoint)
          } catch {
            studioAquariumPreviewLogger.error(
              "3D aquarium preview checkpoint rejected, using default preset: \(error.localizedDescription, privacy: .public)"
            )
          }
          guard self.generation == token else { return }
        }
        // After the restore: a checkpoint sets its own raster height.
        try await surface.applyBudget(
          framesPerSecond: Self.framesPerSecond, rasterCeiling: Self.rasterCeiling)
        guard self.generation == token else { return }
        if let presentation = presentation() {
          try await surface.present(presentation)
          guard self.generation == token else { return }
          self.requestedPresentation = presentation
        }
        let still = self.reduceMotion()
        if still {
          try await surface.holdStill()
        } else {
          try await surface.resume()
        }
        guard self.generation == token else { return }
        // The initial render can span a quiet-hours boundary while the host is hidden.
        while let latest = presentation(), latest != self.requestedPresentation {
          try await surface.present(latest)
          guard self.generation == token else { return }
          if still {
            try await surface.holdStill()
            guard self.generation == token else { return }
          }
          self.requestedPresentation = latest
        }
        self.isHoldingStill = still
        self.phase = .running
        self.stopObservingReduceMotion = self.observeReduceMotion { [weak self] in
          self?.applyReduceMotion(generation: token)
        }
        // The setting may have changed while startup was awaiting, before the observer existed.
        self.applyReduceMotion(generation: token)
        await self.refreshStock()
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

  /// Frees the WebGL context and web view. Idempotent and synchronous, and clears a failure.
  func stop() {
    generation &+= 1
    release()
    phase = .idle
  }

  private func fail(_ error: any Error) {
    studioAquariumPreviewLogger.error(
      "3D aquarium preview failed: \(error.localizedDescription, privacy: .public); showing the pixel tank"
    )
    generation &+= 1
    release()
    phase = .failed
  }

  private func release() {
    stopObservingReduceMotion?()
    stopObservingReduceMotion = nil
    isHoldingStill = false
    surface?.onProcessTerminated = nil
    surface?.releaseResources()
    surface = nil
    requestedPresentation = nil
    hostView = nil
    shrimp = []
  }
}

/// Container that never claims a hit, so the read-only preview's web view gets no clicks,
/// context menu or scroll whatever SwiftUI does with `.allowsHitTesting`.
final class IdleScreenStudioAquariumPreviewContainer: NSView {
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Hosts the preview's web view. A container keeps SwiftUI's view stable if the web view is
/// replaced by a later start. `visible` drives the hosted view's alpha directly, the way the
/// saver does, so the web view's white background never flashes over the Metal frame.
struct IdleScreenStudioAquariumPreviewHost: NSViewRepresentable {
  let hostView: NSView
  let visible: Bool

  func makeNSView(context: Context) -> NSView {
    let container = IdleScreenStudioAquariumPreviewContainer()
    attach(hostView, to: container)
    return container
  }

  func updateNSView(_ container: NSView, context: Context) {
    attach(hostView, to: container)
  }

  private func attach(_ web: NSView, to container: NSView) {
    web.alphaValue = visible ? 1 : 0
    guard web.superview !== container else { return }
    container.subviews.forEach { $0.removeFromSuperview() }
    web.frame = container.bounds
    web.autoresizingMask = [.width, .height]
    container.addSubview(web)
  }
}
