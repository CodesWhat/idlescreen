import AppKit
import IdleScreenCore
import IdleScreenDisplay
import IdleScreenRenderer
import MetalKit
import OSLog
import QuartzCore
import ScreenSaver

private let viewLogger = Logger(subsystem: "com.idlescreen.screensaver", category: "View")

/// Read-only, process-global state from Tahoe's screen-saver controller. This
/// remains diagnostic because Tahoe reports active hosted saver views as
/// inactive in some real full-screen sessions.
enum IdleScreenSaverGlobalHostActivity: String, CaseIterable, Sendable {
  case unavailable
  case inactive
  case runningForeground = "running-foreground"
  case runningBackground = "running-background"
  case inconsistent

  static func classify(
    controllerAvailable: Bool,
    isRunning: Bool?,
    isRunningInBackground: Bool?
  ) -> Self {
    guard controllerAvailable,
      let isRunning,
      let isRunningInBackground
    else {
      return .unavailable
    }
    switch (isRunning, isRunningInBackground) {
    case (false, false): return .inactive
    case (true, false): return .runningForeground
    case (true, true): return .runningBackground
    case (false, true): return .inconsistent
    }
  }
}

enum IdleScreenSaverGlobalHostActivityReader {
  static func read() -> IdleScreenSaverGlobalHostActivity {
    switch IdleScreenReadGlobalHostActivity() {
    case 1: .inactive
    case 2: .runningForeground
    case 3: .runningBackground
    case 4: .inconsistent
    default: .unavailable
    }
  }
}

struct IdleScreenDisplayGeometry: Equatable {
  let identifier: CGDirectDisplayID
  let bounds: CGRect
}

enum IdleScreenDisplayResolver {
  static func resolve(
    windowFrame: CGRect,
    displays: [IdleScreenDisplayGeometry]
  ) -> CGDirectDisplayID? {
    let origin = windowFrame.origin
    if let exact = displays.first(where: {
      abs($0.bounds.origin.x - origin.x) < 0.5
        && abs($0.bounds.origin.y - origin.y) < 0.5
    }) {
      return exact.identifier
    }

    let midpoint = CGPoint(x: windowFrame.midX, y: windowFrame.midY)
    return displays.first(where: { $0.bounds.contains(midpoint) })?.identifier
  }

  static func liveDisplays() -> [IdleScreenDisplayGeometry] {
    NSScreen.screens.compactMap { screen in
      guard
        let number = screen.deviceDescription[
          NSDeviceDescriptionKey("NSScreenNumber")
        ] as? NSNumber
      else {
        return nil
      }
      let identifier = number.uint32Value
      return IdleScreenDisplayGeometry(
        identifier: identifier,
        bounds: CGDisplayBounds(identifier)
      )
    }
  }
}

/// The Tahoe App Extension host does not expose a documented, trustworthy way
/// to distinguish its chooser surface from a full-screen saver session. In
/// particular, the chooser can supply full-display bounds while `isPreview` is
/// `false`. Camera demand therefore requires positive provenance supplied by a
/// future activation boundary; the shipping host currently remains unverified.
#if IDLESCREEN_SYNTHETIC_HOSTED_GATE
  enum IdleScreenSaverCameraHostContext: Equatable, Sendable {
    case unverifiedHostedSurface
    case explicitlyVerifiedFullScreen
  }

  enum IdleScreenSaverCameraDemandPolicy {
    static func permitsCamera(
      source: IdleScreenSource,
      hostContext: IdleScreenSaverCameraHostContext,
      isPreviewHint: Bool
    ) -> Bool {
      guard !isPreviewHint,
        hostContext == .explicitlyVerifiedFullScreen
      else {
        return false
      }

      return source == .camera
    }
  }
#endif

enum IdleScreenSaverShippingCameraDemand {
  static func permitsCamera(
    source: IdleScreenSource,
    hostActivity: IdleScreenSaverGlobalHostActivity,
    isPreviewHint: Bool,
    producerAlreadyWarm: Bool = false,
    decision: IdleScreenSaverActivationDecisionInput =
      IdleScreenC7GeneratedActivationDecision.input
  ) -> Bool {
    let directive = IdleScreenShippingSaverCameraDemandPolicy(
      decision: decision
    ).directive(
      source: source,
      activation: hostActivity.activationObservation,
      isPreviewHint: isPreviewHint,
      producerAlreadyWarm: producerAlreadyWarm
    )
    return directive != .disabled
  }
}

extension IdleScreenSaverGlobalHostActivity {
  fileprivate var activationObservation: IdleScreenSaverActivationObservation {
    switch self {
    case .unavailable: .unavailable
    case .inactive: .inactive
    case .runningForeground: .runningForeground
    case .runningBackground: .runningBackground
    case .inconsistent: .inconsistent
    }
  }
}

struct IdleScreenSaverDiagnosticState: Equatable {
  let lifecycle: IdleScreenLifecyclePhase
  let isPreview: Bool
  let instanceIdentifier: String
  let displayIdentifier: UInt32?
  let persistentDisplayIdentifier: String?
  let topologyGeneration: UInt64?
  let sceneRole: String?
  let sceneSeed: UInt64
  let sceneBrightness: Double
  let globalHostActivity: IdleScreenSaverGlobalHostActivity
  let renderedGlyphField: String
  let cameraProducerStreamEpoch: UInt64?
  let cameraFrameSequence: UInt64?
  let cameraFrameChecksum: UInt64?
  let cameraSampledPixelCount: Int?
}

/// Where and how big the optional clock is drawn. Everything is a function of
/// the view's bounds and the wall-clock minute, so displays agree.
enum IdleScreenSaverClock {
  /// Departure Mono's pixel grid, which its sizes are whole multiples of.
  private static let fontStep: CGFloat = 11
  /// As fractions of the free space, origin at the bottom left. Consecutive
  /// entries are far apart, so no pixel stays lit for two minutes running.
  static let positions: [CGPoint] = [
    CGPoint(x: 0, y: 1), CGPoint(x: 1, y: 0), CGPoint(x: 0.5, y: 1), CGPoint(x: 0, y: 0),
    CGPoint(x: 1, y: 1), CGPoint(x: 0.5, y: 0), CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5),
  ]

  static func agentStatusFrame(in bounds: CGRect) -> CGRect {
    CGRect(x: 24, y: 48, width: max(0, bounds.width - 48), height: 28)
  }

  /// About 6% of the height, held back on tall narrow displays. Never under
  /// two steps, so it still reads in a small preview.
  static func fontSize(in bounds: CGRect) -> CGFloat {
    let target = min(bounds.height * 0.06, bounds.width * 0.08)
    return min(max((target / fontStep).rounded(), 2), 13) * fontStep
  }

  static func font(size: CGFloat) -> NSFont {
    IdleScreenDisplayFont.departureMono(size: size).map { $0 as NSFont }
      ?? NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
  }

  /// The box every time fits in, so a position never depends on the digits.
  static func textSize(font: NSFont) -> CGSize {
    let size = ("00:00" as NSString).size(withAttributes: [.font: font])
    return CGSize(width: size.width.rounded(.up), height: size.height.rounded(.up))
  }

  static func frame(at date: Date, textSize: CGSize, bounds: CGRect) -> CGRect {
    let minute = Int((date.timeIntervalSinceReferenceDate / 60).rounded(.down))
    let count = positions.count
    let position = positions[(minute % count + count) % count]
    let marginX = bounds.width * 0.06
    let marginY = bounds.height * 0.08
    let maxX = max(0, bounds.width - marginX - textSize.width)
    let minX = min(marginX, maxX)
    let maxY = max(0, bounds.height - marginY - textSize.height)
    let minY = min(max(marginY, agentStatusFrame(in: bounds).maxY + 8), maxY)
    return CGRect(
      x: (minX + (maxX - minX) * position.x).rounded(),
      y: (minY + (maxY - minY) * position.y).rounded(),
      width: textSize.width,
      height: textSize.height)
  }
}

private struct IdleScreenSaverClockPresentation: Equatable {
  let text: String
  let frame: CGRect
  let fontName: String
  let fontSize: CGFloat
}

final class IdleScreenSaverView: ScreenSaverView {
  typealias CameraDiagnosticClock = () -> TimeInterval
  typealias CameraDiagnosticSink = (
    _ instanceIdentifier: String,
    _ displayIdentifier: UInt32?,
    _ event: IdleScreenSaverCameraDiagnosticEvent
  ) -> Void
  typealias HostActivityReader = () -> IdleScreenSaverGlobalHostActivity
  typealias HostActivityClock = () -> CFTimeInterval
  typealias AgentClock = () -> Date
  typealias WallClock = () -> TimeInterval
  typealias BackingScaleProvider = (NSWindow?) -> CGFloat

  private static let hostActivityObservationInterval: CFTimeInterval = 0.5
  private static let fallbackGlyphRamp = Array(" .:-=+*#%@")

  private var lifecycle = IdleScreenLifecycleMachine()
  private var animationStartedAt: CFTimeInterval?
  /// The wall time animation started at. Added to the elapsed time it gives the
  /// wall clock, so Auto Cycle follows the time of day and displays agree.
  private var autoCycleOffset: TimeInterval = 0 {
    didSet { renderer?.autoCycleOffset = autoCycleOffset }
  }
  private let rendererView = MTKView(frame: .zero)
  private var renderer: IdleScreenRenderer?
  private var hasSubmittedRendererFrame = false
  private var renderAttemptGeneration: UInt64 = 0
  #if IDLESCREEN_SYNTHETIC_HOSTED_GATE
    private(set) var rendererFrameConfigurationResolutionCount = 0
  #endif
  private var hasScheduledInitialLayoutRecoveryDraw = false
  private let gradientLayer = CAGradientLayer()
  private let glyphLayer = CATextLayer()
  private let agentFallbackLayer = CATextLayer()
  private let isPreviewMode: Bool
  #if IDLESCREEN_SYNTHETIC_HOSTED_GATE
    private let syntheticCameraHostContext: IdleScreenSaverCameraHostContext
  #endif
  private let instanceIdentifier = UUID().uuidString.lowercased()
  private var cameraConsumer: IdleScreenSaverCameraConsumer?
  private var lastCameraSample: IdleScreenCameraGlyphSample?
  private var cameraFrameChecksum: UInt64?
  private var cameraDiagnosticPolicy = IdleScreenSaverCameraDiagnosticPolicy()
  private let cameraDiagnosticClock: CameraDiagnosticClock
  private let cameraDiagnosticSink: CameraDiagnosticSink
  private let hostActivityReader: HostActivityReader
  private let hostActivityClock: HostActivityClock
  private let agentClock: AgentClock
  private let wallClock: WallClock
  private let backingScaleProvider: BackingScaleProvider
  private var globalHostActivity: IdleScreenSaverGlobalHostActivity
  private var lastHostActivityObservationAt: CFTimeInterval?
  private var displayIdentifier: UInt32?
  private var persistentDisplayIdentifier: DisplayTopology.PersistentDisplayIdentifier?
  private let displayCoordinator: DisplaySceneCoordinator?
  private let pixelMaterialsCoordinator: IdleScreenPixelMaterialsSceneCoordinator
  private var displayHostToken: DisplaySceneHostToken?
  private let injectedDisplayHostFrame: DisplayTopology.Rect?
  private var displayResolutionWorkItem: DispatchWorkItem?
  var sharedPaths: IdleScreenSharedPaths?
  /// Test seam. Production resolves the tank file from the extension's own bundle and
  /// app-group container, never `Bundle.main`, which is the saver host process.
  var aquariumStoreDirectory: (() -> URL)?
  /// Shared by every saver view in the process so displays sample one instant.
  var aquariumSceneClock = IdleScreenAquariumSceneClock.shared
  private var aquariumClockToken: UUID?
  var aquarium3D = IdleScreenSaverAquarium3DHost()
  var configurationMonitor: IdleScreenConfigurationMonitor?
  private var agentSignalMonitor: IdleScreenAgentSignalMonitor?
  private var activeAgentSignal: IdleScreenAgentSignal?
  private var activeAgentSignals: [IdleScreenAgentSignal] = []
  /// One presentation per live agent, after every policy gate. The renderer
  /// draws them as sprites in the scene.
  private var agentSpritePresentations: [IdleScreenAgentOverlayPresentation] = []
  private var configuration: IdleScreenConfiguration

  /// The black layer over everything the view shows while the Dim at night window is on.
  let dimLayer = CALayer()
  private var isDimmed = false
  private var wasInDimWindow = false
  /// Test seam for the fade, which Reduce Motion turns into a switch.
  var reduceMotionProvider: () -> Bool = {
    NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
  }
  private static let dimOpacity: Float = 0.6
  static let dimFadeKey = "dim-fade"

  /// The optional clock, under `dimLayer` so Dim at night darkens it too.
  let clockLayer = CATextLayer()
  private var clockPresentation: IdleScreenSaverClockPresentation?
  private var clockMetrics: (font: NSFont, fontSize: CGFloat, textSize: CGSize)?
  /// Test seams for the hour cycle and for comparing typefaces.
  var clockLocale = Locale.autoupdatingCurrent
  var clockFontProvider: (CGFloat) -> NSFont = IdleScreenSaverClock.font(size:) {
    didSet { clockMetrics = nil }
  }

  private(set) var agentOverlayPresentation: IdleScreenAgentOverlayPresentation?
  private(set) var agentOverlayApplicationCount = 0

  override func isAccessibilityElement() -> Bool {
    agentOverlayPresentation != nil
  }

  override func accessibilityLabel() -> String? {
    IdleScreenAgentPresentationPolicy.accessibilityLabel(for: agentSpritePresentations)
  }

  /// Plain status line shown only while the layer fallback is on screen,
  /// because the Metal sprites are not presented then.
  var agentFallbackText: String? {
    agentFallbackLayer.isHidden ? nil : agentFallbackLayer.string as? String
  }

  var diagnosticState: IdleScreenSaverDiagnosticState {
    IdleScreenSaverDiagnosticState(
      lifecycle: lifecycle.phase,
      isPreview: isPreviewMode,
      instanceIdentifier: instanceIdentifier,
      displayIdentifier: displayIdentifier,
      persistentDisplayIdentifier: persistentDisplayIdentifier?.rawValue,
      topologyGeneration: displayCoordinator?.latestPlan?.topologyGeneration,
      sceneRole: displayAssignment.map(Self.sceneRoleLabel),
      sceneSeed: rendererConfiguration.sceneSeed,
      sceneBrightness: rendererConfiguration.sceneBrightness,
      globalHostActivity: globalHostActivity,
      renderedGlyphField: glyphLayer.string as? String ?? "",
      cameraProducerStreamEpoch: lastCameraSample?.producerStreamEpoch,
      cameraFrameSequence: lastCameraSample?.sequence,
      cameraFrameChecksum: cameraFrameChecksum,
      cameraSampledPixelCount: lastCameraSample?.sampledPixelCount
    )
  }

  override init?(frame: NSRect, isPreview: Bool) {
    isPreviewMode = isPreview
    displayCoordinator = .shared
    pixelMaterialsCoordinator = .shared
    injectedDisplayHostFrame = nil
    #if IDLESCREEN_SYNTHETIC_HOSTED_GATE
      syntheticCameraHostContext = .unverifiedHostedSurface
    #endif
    configuration = .default
    cameraDiagnosticClock = { CACurrentMediaTime() }
    cameraDiagnosticSink = Self.logCameraDiagnostic
    hostActivityReader = IdleScreenSaverGlobalHostActivityReader.read
    hostActivityClock = { CACurrentMediaTime() }
    agentClock = Date.init
    wallClock = { Date.timeIntervalSinceReferenceDate }
    backingScaleProvider = { $0?.backingScaleFactor ?? 2 }
    globalHostActivity = hostActivityReader()
    let cameraClient = IdleScreenSaverCameraProcess.shared.client
    super.init(frame: frame, isPreview: isPreview)
    cameraConsumer = cameraClient.map {
      IdleScreenSaverCameraConsumer(
        client: $0,
        identifier: instanceIdentifier
      )
    }
    animationTimeInterval = 1 / 30
    wantsLayer = true
    configureLayers()
    connectSharedState()
    refreshAgentSignal(at: agentClock())
    attachDisplayCoordinationIfNeeded()
    lifecycle.apply(.attach)
    publishHealth()
    updateDimming(fading: false)
    updateClock()
    renderFrame(elapsed: 0)
    logGlobalHostActivity(source: "initialize", changed: false)
  }

  #if IDLESCREEN_SYNTHETIC_HOSTED_GATE
    init?(
      frame: NSRect,
      isPreview: Bool,
      cameraClient: IdleScreenSaverCameraClient?,
      configuration: IdleScreenConfiguration = .default,
      cameraHostContext: IdleScreenSaverCameraHostContext =
        .unverifiedHostedSurface,
      displayCoordinator: DisplaySceneCoordinator? = nil,
      displayHostFrame: DisplayTopology.Rect? = nil,
      pixelMaterialsCoordinator: IdleScreenPixelMaterialsSceneCoordinator = .shared,
      agentSignalStore: IdleScreenAgentSignalStore? = nil,
      agentClock: @escaping AgentClock = Date.init,
      wallClock: @escaping WallClock = { Date.timeIntervalSinceReferenceDate },
      backingScaleProvider: @escaping BackingScaleProvider = {
        $0?.backingScaleFactor ?? 2
      },
      hostActivityReader: @escaping HostActivityReader =
        IdleScreenSaverGlobalHostActivityReader.read,
      hostActivityClock: @escaping HostActivityClock = {
        CACurrentMediaTime()
      },
      cameraDiagnosticClock: @escaping CameraDiagnosticClock = {
        CACurrentMediaTime()
      },
      cameraDiagnosticSink: @escaping CameraDiagnosticSink =
        IdleScreenSaverView.logCameraDiagnostic
    ) {
      isPreviewMode = isPreview
      syntheticCameraHostContext = cameraHostContext
      self.displayCoordinator = displayCoordinator
      self.pixelMaterialsCoordinator = pixelMaterialsCoordinator
      injectedDisplayHostFrame = displayHostFrame
      self.configuration = configuration
      self.hostActivityReader = hostActivityReader
      self.hostActivityClock = hostActivityClock
      self.agentClock = agentClock
      self.wallClock = wallClock
      self.backingScaleProvider = backingScaleProvider
      agentSignalMonitor = agentSignalStore.map {
        IdleScreenAgentSignalMonitor(store: $0)
      }
      globalHostActivity = hostActivityReader()
      self.cameraDiagnosticClock = cameraDiagnosticClock
      self.cameraDiagnosticSink = cameraDiagnosticSink
      super.init(frame: frame, isPreview: isPreview)
      cameraConsumer = cameraClient.map {
        IdleScreenSaverCameraConsumer(
          client: $0,
          identifier: instanceIdentifier
        )
      }
      animationTimeInterval = 1 / 30
      wantsLayer = true
      configureLayers()
      connectSharedState()
      refreshAgentSignal(at: agentClock())
      attachDisplayCoordinationIfNeeded()
      lifecycle.apply(.attach)
      publishHealth()
      updateDimming(fading: false)
      updateClock()
      renderFrame(elapsed: 0)
      logGlobalHostActivity(source: "initialize", changed: false)
    }
  #endif

  required init?(coder: NSCoder) {
    isPreviewMode = false
    displayCoordinator = .shared
    pixelMaterialsCoordinator = .shared
    injectedDisplayHostFrame = nil
    #if IDLESCREEN_SYNTHETIC_HOSTED_GATE
      syntheticCameraHostContext = .unverifiedHostedSurface
    #endif
    configuration = .default
    cameraDiagnosticClock = { CACurrentMediaTime() }
    cameraDiagnosticSink = Self.logCameraDiagnostic
    hostActivityReader = IdleScreenSaverGlobalHostActivityReader.read
    hostActivityClock = { CACurrentMediaTime() }
    agentClock = Date.init
    wallClock = { Date.timeIntervalSinceReferenceDate }
    backingScaleProvider = { $0?.backingScaleFactor ?? 2 }
    globalHostActivity = hostActivityReader()
    let cameraClient = IdleScreenSaverCameraProcess.shared.client
    super.init(coder: coder)
    cameraConsumer = cameraClient.map {
      IdleScreenSaverCameraConsumer(
        client: $0,
        identifier: instanceIdentifier
      )
    }
    animationTimeInterval = 1 / 30
    wantsLayer = true
    configureLayers()
    connectSharedState()
    refreshAgentSignal(at: agentClock())
    attachDisplayCoordinationIfNeeded()
    lifecycle.apply(.attach)
    publishHealth()
    updateDimming(fading: false)
    updateClock()
    renderFrame(elapsed: 0)
    logGlobalHostActivity(source: "initialize", changed: false)
  }

  deinit {
    guard let displayCoordinator, let displayHostToken else { return }
    MainActor.assumeIsolated {
      displayCoordinator.detach(displayHostToken)
    }
  }

  override func makeBackingLayer() -> CALayer {
    let layer = CALayer()
    layer.backgroundColor = NSColor.black.cgColor
    layer.isOpaque = true
    return layer
  }

  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    refreshLayerContentsScale()
    CATransaction.commit()
  }

  override func startAnimation() {
    guard lifecycle.phase != .animating else { return }
    super.startAnimation()
    attachDisplayCoordinationIfNeeded()
    ensureRenderer()
    if lifecycle.phase == .detached {
      lifecycle.apply(.attach)
    }
    aquariumClockToken = aquariumClockToken ?? aquariumSceneClock.register()
    refreshConfiguration(at: CACurrentMediaTime())
    refreshAgentSignal(at: agentClock())
    refreshGlobalHostActivity(
      source: "start-animation",
      observedAt: hostActivityClock()
    )
    lifecycle.apply(.startAnimating)
    updateDimming(fading: false)
    updateClock()
    reconcileCameraDemand()
    animationStartedAt = CACurrentMediaTime()
    autoCycleOffset = wallClock()
    publishHealth()
    viewLogger.info(
      "Animation started preview=\(self.isPreviewMode, privacy: .public) instance=\(self.instanceIdentifier, privacy: .public) display=\(self.displayLogValue, privacy: .public)"
    )
  }

  override func stopAnimation() {
    guard lifecycle.phase == .animating else { return }
    lifecycle.apply(.stopAnimating)
    detachCameraIfNeeded()
    shutdownRenderer()
    aquarium3D.teardown()
    rendererView.isHidden = false
    if let token = aquariumClockToken {
      aquariumSceneClock.unregister(token)
      aquariumClockToken = nil
    }
    animationStartedAt = nil
    publishHealth()
    super.stopAnimation()
    viewLogger.info(
      "Animation stopped preview=\(self.isPreviewMode, privacy: .public) instance=\(self.instanceIdentifier, privacy: .public) display=\(self.displayLogValue, privacy: .public)"
    )
  }

  override func animateOneFrame() {
    guard lifecycle.phase == .animating, let animationStartedAt else { return }
    let now = CACurrentMediaTime()
    refreshConfiguration(at: now)
    refreshAgentSignal(at: agentClock())
    resolvePersistentDisplayIdentity(
      frame: injectedDisplayHostFrame
        ?? window.map { Self.topologyFrame($0.screen?.frame ?? $0.frame) }
    )
    refreshGlobalHostActivityIfDue(at: hostActivityClock())
    reconcileCameraDemand()
    // Sampled before the 3D reconcile so frames that start or stop arriving flip the scene
    // even while the web tank owns the view.
    pollCamera()
    // Ahead of the web tank's early return, so it dims too and keeps its clock.
    updateDimming(fading: true)
    updateClock()
    if reconcileAquarium3D() { return }
    renderFrame(
      elapsed: now - animationStartedAt,
      cameraSample: lastCameraSample
    )
    applyFramePacing(elapsed: now - animationStartedAt)
  }

  private func pollCamera() {
    if cameraDemandEnabled {
      let cameraRead =
        cameraConsumer?.sample(
          columns: isPreviewMode ? 24 : 54,
          rows: isPreviewMode ? 9 : 18
        ) ?? .unavailable
      switch cameraRead {
      case .frame(let sample):
        lastCameraSample = sample
      case .noNewFrame:
        break
      case .unavailable:
        // CameraFrameSource already applies the bounded freshness
        // threshold. Once it reports unavailable, the retained sample
        // is confirmed stale and must not survive another render.
        lastCameraSample = nil
        renderer?.clearCameraFrame()
      }
      emitCameraDiagnosticIfDue()
    }
  }

  /// The 3D planted tank is the aquarium in the saver. macOS 26 gives the System Settings
  /// preview a full-size frame, so `isPreview` is false there and it shows the 3D tank too.
  /// Quiet displays stay blank or subdued, the latter with the pixel tank, which is also the
  /// fallback. Each panorama display shows its own tank.
  /// Returns true while the web scene owns the view.
  private func reconcileAquarium3D() -> Bool {
    let wants = Self.shouldPresentAquarium3D(
      isPreview: isPreviewMode, configuration: configuration, showsAquarium3D: showsAquarium3D,
      hasCameraFrame: lastCameraSample != nil)
    guard wants else {
      if aquarium3D.phase != .idle {
        aquarium3D.teardown()
        rendererView.isHidden = false
      }
      return false
    }
    aquarium3D.engage(
      in: self, checkpointURL: aquariumCheckpointURL(),
      presentation: configuration.creative.aquarium.presentation(
        isPrimary: currentAgentDisplay?.isPrimary ?? true, isFocus: agentDisplayContext.isFocus,
        agents: configuration.agentIntegration, activity: agentSpritePresentations, at: agentClock()
      ))
    guard aquarium3D.isPresenting else {
      rendererView.isHidden = false
      return false
    }
    rendererView.isHidden = true
    refreshAgentStatusOverWebScene()
    if abs(animationTimeInterval - 0.25) > 0.0005 { animationTimeInterval = 0.25 }
    return true
  }

  /// The 3D scene has no camera path, so a camera source with live frames keeps the camera
  /// renderer. With no frame the saver falls back to the generative scene (see
  /// `rendererMode`), and when that is the aquarium it is the 3D tank.
  static func shouldPresentAquarium3D(
    isPreview: Bool, configuration: IdleScreenConfiguration, showsAquarium3D: Bool,
    hasCameraFrame: Bool
  ) -> Bool {
    !isPreview && configuration.creative.pattern == .aquarium && showsAquarium3D
      && (configuration.source == .generative || !hasCameraFrame)
  }

  /// Where the saver reads the planted tank the app saved: the app-group root when the shared
  /// container is enabled, else the default store for the extension's bundle.
  func aquariumCheckpointURL() -> URL {
    let directory =
      aquariumStoreDirectory?()
      ?? sharedPaths?.rootURL
      ?? IdleScreenAquariumProduct.storeDirectory(bundle: Bundle(for: IdleScreenSaverView.self))
    return directory.appendingPathComponent(IdleScreenSaverAquarium3DHost.checkpointFileName)
  }

  /// The web scene replaces `renderFrame`, so the agent status line is kept on the layer
  /// above it, refreshed on the saver tick.
  private func refreshAgentStatusOverWebScene() {
    let text = IdleScreenAgentPresentationPolicy.accessibilityLabel(for: agentSpritePresentations)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    agentFallbackLayer.isHidden = text == nil
    if let text {
      agentFallbackLayer.string = text
      agentFallbackLayer.foregroundColor =
        NSColor.white.withAlphaComponent(0.85 * rendererConfiguration.sceneBrightness).cgColor
      refreshLayerContentsScale()
    }
    CATransaction.commit()
  }

  /// Each pattern declares how many presents a second it needs; slow fields
  /// run at 12 to 20 fps, which is the battery win on laptops.
  private func applyFramePacing(elapsed: TimeInterval) {
    guard let renderer else { return }
    let interval = 1 / Double(renderer.preferredFramesPerSecond(at: elapsed))
    if abs(animationTimeInterval - interval) > 0.0005 {
      animationTimeInterval = interval
    }
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    displayResolutionWorkItem?.cancel()
    displayResolutionWorkItem = nil
    NotificationCenter.default.removeObserver(
      self,
      name: NSWindow.didChangeScreenNotification,
      object: nil
    )
    if window == nil {
      if lifecycle.phase == .animating {
        stopAnimation()
      }
      aquarium3D.teardown()
      detachCameraIfNeeded()
      detachDisplayCoordinationIfNeeded()
      lifecycle.apply(.detach)
      publishHealth()
    } else if lifecycle.phase == .detached {
      lifecycle.apply(.attach)
    }

    if let window {
      attachDisplayCoordinationIfNeeded()
      displayIdentifier = nil
      NotificationCenter.default.addObserver(
        self,
        selector: #selector(windowDidChangeScreen(_:)),
        name: NSWindow.didChangeScreenNotification,
        object: window
      )
      scheduleDisplayResolution()
    }

    if window != nil, lifecycle.phase != .animating {
      startAnimation()
    }
    viewLogger.info(
      "View attachment changed attached=\(self.window != nil, privacy: .public) instance=\(self.instanceIdentifier, privacy: .public) display=\(self.displayLogValue, privacy: .public)"
    )
  }

  @objc private func windowDidChangeScreen(_ notification: Notification) {
    resolveDisplayIdentity(source: "window-screen-change")
  }

  private func scheduleDisplayResolution() {
    let workItem = DispatchWorkItem { [weak self] in
      self?.resolveDisplayIdentity(source: "settled-fallback")
    }
    displayResolutionWorkItem = workItem
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: workItem)
  }

  private func resolveDisplayIdentity(source: String) {
    guard let window else { return }
    resolvePersistentDisplayIdentity(
      frame: Self.topologyFrame(window.screen?.frame ?? window.frame))
    guard
      let resolvedIdentifier = IdleScreenDisplayResolver.resolve(
        windowFrame: window.frame,
        displays: IdleScreenDisplayResolver.liveDisplays()
      )
    else {
      viewLogger.error(
        "Display resolution failed instance=\(self.instanceIdentifier, privacy: .public) originX=\(window.frame.origin.x, privacy: .public) originY=\(window.frame.origin.y, privacy: .public) source=\(source, privacy: .public)"
      )
      return
    }

    displayResolutionWorkItem?.cancel()
    displayResolutionWorkItem = nil
    guard displayIdentifier != resolvedIdentifier else { return }
    displayIdentifier = resolvedIdentifier
    publishHealth()
    viewLogger.info(
      "Display resolved instance=\(self.instanceIdentifier, privacy: .public) display=\(resolvedIdentifier, privacy: .public) originX=\(window.frame.origin.x, privacy: .public) originY=\(window.frame.origin.y, privacy: .public) source=\(source, privacy: .public)"
    )
  }

  private func resolvePersistentDisplayIdentity(
    frame: DisplayTopology.Rect?
  ) {
    let resolvedIdentifier = frame.flatMap {
      displayCoordinator?.representativeIdentifier(for: $0)
    }
    persistentDisplayIdentifier = resolvedIdentifier
  }

  private static func topologyFrame(_ frame: CGRect) -> DisplayTopology.Rect {
    .init(
      x: Double(frame.origin.x),
      y: Double(frame.origin.y),
      width: Double(frame.width),
      height: Double(frame.height)
    )
  }

  /// Attaches once, but resolves the display every time: the first call comes before there
  /// is a window.
  private func attachDisplayCoordinationIfNeeded() {
    guard let displayCoordinator else { return }
    if displayHostToken == nil {
      displayHostToken = displayCoordinator.attach(
        settings: configuration.display, configurationRevision: configuration.revision)
    }
    resolvePersistentDisplayIdentity(
      frame: injectedDisplayHostFrame
        ?? window.map { Self.topologyFrame($0.screen?.frame ?? $0.frame) }
    )
  }

  private func detachDisplayCoordinationIfNeeded() {
    guard let displayCoordinator, let displayHostToken else { return }
    displayCoordinator.detach(displayHostToken)
    self.displayHostToken = nil
    persistentDisplayIdentifier = nil
  }

  private var displayAssignment: DisplaySceneAssignment? {
    guard let persistentDisplayIdentifier else { return nil }
    return displayCoordinator?.latestPlan?.assignment(
      for: persistentDisplayIdentifier
    )
  }

  private static func sceneRoleLabel(
    _ assignment: DisplaySceneAssignment
  ) -> String {
    switch assignment.role {
    case .panorama: "panorama"
    case .independent: "independent"
    case .focus: "focus"
    case .quiet(.black): "quiet-black"
    case .quiet(.subdued): "quiet-subdued"
    }
  }

  override func layout() {
    super.layout()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    rendererView.frame = bounds
    dimLayer.frame = bounds
    gradientLayer.frame = bounds
    glyphLayer.frame = bounds.insetBy(
      dx: bounds.width * 0.06,
      dy: bounds.height * 0.08
    )
    agentFallbackLayer.frame = IdleScreenSaverClock.agentStatusFrame(in: bounds)
    CATransaction.commit()
    updateClock()

    scheduleInitialLayoutRecoveryDrawIfNeeded()
  }

  private func configureLayers() {
    rendererView.frame = bounds
    rendererView.autoresizingMask = [.width, .height]
    rendererView.wantsLayer = true
    addSubview(rendererView)
    rendererView.layer?.zPosition = 0

    ensureRenderer()

    guard let layer else { return }
    gradientLayer.type = .axial
    gradientLayer.zPosition = 10
    layer.addSublayer(gradientLayer)

    glyphLayer.alignmentMode = .center
    updateTypography()
    glyphLayer.isWrapped = true
    glyphLayer.truncationMode = .none
    glyphLayer.opacity = 0.72
    glyphLayer.zPosition = 11
    layer.addSublayer(glyphLayer)

    agentFallbackLayer.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold)
    agentFallbackLayer.fontSize = 12
    agentFallbackLayer.alignmentMode = .left
    agentFallbackLayer.truncationMode = .end
    agentFallbackLayer.zPosition = 13
    agentFallbackLayer.isHidden = true
    layer.addSublayer(agentFallbackLayer)

    clockLayer.alignmentMode = .center
    clockLayer.foregroundColor = NSColor.white.withAlphaComponent(0.85).cgColor
    clockLayer.shadowColor = NSColor.black.cgColor
    clockLayer.shadowOpacity = 1
    clockLayer.shadowOffset = .zero
    clockLayer.zPosition = 14
    clockLayer.isHidden = true
    layer.addSublayer(clockLayer)

    dimLayer.backgroundColor = NSColor.black.cgColor
    dimLayer.opacity = 0
    dimLayer.zPosition = 20
    dimLayer.frame = bounds
    layer.addSublayer(dimLayer)

    needsLayout = true
  }

  private var isInDimWindow: Bool {
    guard let window = configuration.dimWindow else { return false }
    let components = Calendar.current.dateComponents([.hour, .minute], from: agentClock())
    return window.contains(
      minuteOfDay: (components.hour ?? 0) * 60 + (components.minute ?? 0))
  }

  /// Runs on every tick and only touches the layer when the answer changes. It fades when the
  /// time window's answer changed, and switches when only the display's role did.
  private func updateDimming(fading: Bool) {
    let inWindow = isInDimWindow
    let windowChanged = inWindow != wasInDimWindow
    wasInDimWindow = inWindow
    // Quiet displays are already black or subdued, so they aren't dimmed again.
    var isQuiet = false
    if case .quiet = displayAssignment?.role { isQuiet = true }
    let dims = inWindow && !isQuiet
    guard dims != isDimmed else {
      // It may have turned quiet while the last fade was still running.
      if isQuiet { dimLayer.removeAnimation(forKey: Self.dimFadeKey) }
      return
    }
    isDimmed = dims
    let shown = dimLayer.presentation()?.opacity ?? dimLayer.opacity
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    dimLayer.opacity = dims ? Self.dimOpacity : 0
    dimLayer.removeAnimation(forKey: Self.dimFadeKey)
    if fading && windowChanged && !isQuiet && !reduceMotionProvider() {
      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = shown
      fade.toValue = dimLayer.opacity
      fade.duration = 2
      dimLayer.add(fade, forKey: Self.dimFadeKey)
    }
    CATransaction.commit()
  }

  /// Hidden on quiet displays, and while the Scroller is already showing the time. Without
  /// Metal the fallback draws another pattern in the Scroller's place, so the clock stays.
  private var shouldShowClock: Bool {
    guard configuration.showsClock else { return false }
    if case .quiet = displayAssignment?.role { return false }
    let presented = rendererConfiguration
    let scrollerShowsTime =
      renderer != nil && presented.patternRawValue == "demoScroller"
      && presented.demoScrollerPhrase == nil
      && rendererMode(hasCameraFrame: lastCameraSample != nil) != .camera
    return !scrollerShowsTime
  }

  private func nextClockPresentation() -> IdleScreenSaverClockPresentation? {
    guard shouldShowClock, bounds.width >= 1, bounds.height >= 1 else { return nil }
    let fontSize = IdleScreenSaverClock.fontSize(in: bounds)
    if clockMetrics?.fontSize != fontSize {
      let font = clockFontProvider(fontSize)
      clockMetrics = (font, fontSize, IdleScreenSaverClock.textSize(font: font))
    }
    guard let clockMetrics else { return nil }
    let now = agentClock()
    return IdleScreenSaverClockPresentation(
      text: IdleScreenDemoScroller.clockText(at: now, locale: clockLocale),
      frame: IdleScreenSaverClock.frame(at: now, textSize: clockMetrics.textSize, bounds: bounds),
      fontName: clockMetrics.font.fontName,
      fontSize: fontSize)
  }

  /// Runs on every tick and only touches the layer when what it shows changes.
  private func updateClock() {
    let next = nextClockPresentation()
    guard next != clockPresentation else { return }
    clockPresentation = next
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    clockLayer.isHidden = next == nil
    if let next {
      clockLayer.font = clockMetrics?.font
      clockLayer.fontSize = next.fontSize
      clockLayer.shadowRadius = next.fontSize * 0.08
      clockLayer.string = next.text
      clockLayer.frame = next.frame
    }
    CATransaction.commit()
  }

  private func renderFrame(
    elapsed: TimeInterval,
    cameraSample: IdleScreenCameraGlyphSample? = nil
  ) {
    renderAttemptGeneration &+= 1
    let frameConfiguration = rendererConfiguration
    let frame = IdleScreenAnimationFrame.sample(at: elapsed)
    let sceneBrightness = frameConfiguration.sceneBrightness
    let dark = NSColor(
      calibratedHue: frame.backgroundHue,
      saturation: 0.76,
      brightness: 0.12 * sceneBrightness,
      alpha: 1
    )
    let glow = NSColor(
      calibratedHue: frame.accentHue,
      saturation: 0.72,
      brightness: 0.76 * sceneBrightness,
      alpha: 1
    )
    if let renderer {
      renderer.update(configuration: frameConfiguration)
      let frameMode = rendererMode(hasCameraFrame: cameraSample != nil)
      renderer.update(mode: frameMode)
      if let rendererFrame = cameraSample?.rendererFrame {
        renderer.submit(cameraFrame: rendererFrame)
      } else {
        renderer.clearCameraFrame()
      }
      // Aquarium tanks read the process-shared tick, not this view's own Date.
      let sceneElapsed = IdleScreenAquariumProduct.sceneElapsed(
        configuration: frameConfiguration, mode: frameMode, sessionElapsed: elapsed,
        clock: aquariumSceneClock)
      if renderer.draw(at: sceneElapsed) {
        hasSubmittedRendererFrame = true
      }
    }
    let showsLayerFallback = !hasSubmittedRendererFrame

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    gradientLayer.isHidden = !showsLayerFallback
    glyphLayer.isHidden = !showsLayerFallback
    gradientLayer.colors = [dark.cgColor, NSColor.black.cgColor, dark.cgColor]
    gradientLayer.startPoint = CGPoint(x: frame.progress, y: 0)
    gradientLayer.endPoint = CGPoint(x: 1 - frame.progress, y: 1)
    glyphLayer.foregroundColor = glow.cgColor
    // The layer fallback is procedural-only. Do not rebuild its CPU glyph
    // string while the Metal renderer is presenting successfully.
    if showsLayerFallback {
      glyphLayer.string = proceduralFallbackGlyphField(
        elapsed: elapsed,
        rendererConfiguration: frameConfiguration
      )
    }
    let fallbackText =
      showsLayerFallback
      ? IdleScreenAgentPresentationPolicy.accessibilityLabel(for: agentSpritePresentations)
      : nil
    agentFallbackLayer.isHidden = fallbackText == nil
    if let fallbackText {
      agentFallbackLayer.string = fallbackText
      agentFallbackLayer.foregroundColor =
        NSColor.white.withAlphaComponent(0.85 * sceneBrightness).cgColor
    }
    cameraFrameChecksum = cameraSample?.checksum
    refreshLayerContentsScale()
    CATransaction.commit()
  }

  /// Tahoe can lay out the chooser after the eager initialization draw was
  /// discarded with a zero-sized drawable. Schedule exactly one recovery
  /// attempt after the first real layout. If an animation tick renders first,
  /// its generation change coalesces this attempt instead of issuing a second
  /// draw on the main thread. Later layouts and resizes never trigger draws.
  private func scheduleInitialLayoutRecoveryDrawIfNeeded() {
    guard !hasScheduledInitialLayoutRecoveryDraw,
      bounds.width >= 1,
      bounds.height >= 1
    else {
      return
    }
    hasScheduledInitialLayoutRecoveryDraw = true
    let scheduledGeneration = renderAttemptGeneration
    DispatchQueue.main.async { [weak self] in
      guard let self,
        self.renderAttemptGeneration == scheduledGeneration
      else {
        return
      }
      let elapsed =
        self.animationStartedAt.map {
          max(0, CACurrentMediaTime() - $0)
        } ?? 0
      self.renderFrame(
        elapsed: elapsed,
        cameraSample: self.lastCameraSample
      )
    }
  }

  var rendererConfiguration: IdleScreenRendererConfiguration {
    #if IDLESCREEN_SYNTHETIC_HOSTED_GATE
      rendererFrameConfigurationResolutionCount += 1
    #endif
    let presentedConfiguration =
      agentOverlayPresentation == nil
      ? configuration
      : IdleScreenAgentPresentationPolicy.configuration(
        configuration,
        applyingTemporaryLookFrom: IdleScreenAgentPresentationPolicy.signal(
          behind: agentSpritePresentations.first, in: activeAgentSignals)
      )
    return IdleScreenRendererConfigurationBridge.configuration(
      for: presentedConfiguration,
      assignment: displayAssignment,
      agentPresentations: agentSpritePresentations,
      reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    )
  }

  #if IDLESCREEN_SYNTHETIC_HOSTED_GATE
    func rendererConfigurationResolutionCountForOneTestFrame() -> Int {
      let before = rendererFrameConfigurationResolutionCount
      renderFrame(elapsed: 0)
      return rendererFrameConfigurationResolutionCount - before
    }
  #endif

  private var showsAquarium3D: Bool {
    switch displayAssignment?.role {
    // A panorama gets one tank per display; the web scene can't span displays.
    case nil, .independent?, .focus?, .panorama?: true
    case .quiet?: false
    }
  }

  private func rendererMode(hasCameraFrame: Bool) -> IdleScreenRendererMode {
    if case .quiet = displayAssignment?.role {
      return .generative
    }
    return switch configuration.source {
    case .generative: .generative
    case .camera: hasCameraFrame ? .camera : .generative
    }
  }

  private func ensureRenderer() {
    guard renderer == nil else { return }
    do {
      renderer = try IdleScreenRenderer(
        metalView: rendererView,
        configuration: rendererConfiguration,
        mode: rendererMode(hasCameraFrame: lastCameraSample != nil),
        automaticallyDraws: false,
        pixelMaterialsCoordinator: pixelMaterialsCoordinator
      )
      renderer?.autoCycleOffset = autoCycleOffset
    } catch {
      viewLogger.error(
        "Metal renderer unavailable; retaining procedural layer fallback: \(error.localizedDescription, privacy: .public)"
      )
    }
  }

  #if IDLESCREEN_SYNTHETIC_HOSTED_GATE
    var rendererAutoCycleOffset: TimeInterval? { renderer?.autoCycleOffset }

    func dropRendererForTest() { shutdownRenderer() }

    func recreateRendererForTest() {
      shutdownRenderer()
      ensureRenderer()
    }
  #endif

  private func shutdownRenderer() {
    renderer?.shutdown()
    renderer = nil
    hasSubmittedRendererFrame = false
  }

  private var cameraDemandEnabled: Bool {
    if case .quiet = displayAssignment?.role {
      return false
    }
    #if IDLESCREEN_SYNTHETIC_HOSTED_GATE
      return IdleScreenSaverCameraDemandPolicy.permitsCamera(
        source: configuration.source,
        hostContext: syntheticCameraHostContext,
        isPreviewHint: isPreviewMode
      )
    #else
      return IdleScreenSaverShippingCameraDemand.permitsCamera(
        source: configuration.source,
        hostActivity: globalHostActivity,
        isPreviewHint: isPreviewMode,
        producerAlreadyWarm: false
      )
    #endif
  }

  private func reconcileCameraDemand() {
    if cameraDemandEnabled {
      cameraConsumer?.attach()
    } else {
      detachCameraIfNeeded()
      cameraDiagnosticPolicy = IdleScreenSaverCameraDiagnosticPolicy()
    }
  }

  private func detachCameraIfNeeded() {
    cameraConsumer?.detach()
    lastCameraSample = nil
    cameraFrameChecksum = nil
    renderer?.clearCameraFrame()
  }

  private func refreshGlobalHostActivity(
    source: String,
    observedAt: CFTimeInterval? = nil,
    logWhenUnchanged: Bool = true
  ) {
    let observation = hostActivityReader()
    let changed = observation != globalHostActivity
    globalHostActivity = observation
    if let observedAt {
      lastHostActivityObservationAt = observedAt
    }
    if changed || logWhenUnchanged {
      logGlobalHostActivity(source: source, changed: changed)
    }
  }

  private func refreshGlobalHostActivityIfDue(at now: CFTimeInterval) {
    if let lastHostActivityObservationAt {
      let elapsed = now - lastHostActivityObservationAt
      if elapsed >= 0,
        elapsed < Self.hostActivityObservationInterval
      {
        return
      }
    }
    refreshGlobalHostActivity(
      source: "animation-frame",
      observedAt: now,
      logWhenUnchanged: false
    )
  }

  private func logGlobalHostActivity(source: String, changed: Bool) {
    viewLogger.info(
      "Global host activity state=\(self.globalHostActivity.rawValue, privacy: .public) source=\(source, privacy: .public) changed=\(changed, privacy: .public) cameraDemand=\(self.cameraDemandEnabled, privacy: .public)"
    )
  }

  private func emitCameraDiagnosticIfDue() {
    let observedEvent =
      lastCameraSample?.diagnosticEvent
      ?? .fallbackUnavailable
    guard
      let event = cameraDiagnosticPolicy.emission(
        for: observedEvent,
        at: cameraDiagnosticClock()
      )
    else {
      return
    }
    cameraDiagnosticSink(instanceIdentifier, displayIdentifier, event)
  }

  nonisolated private static func logCameraDiagnostic(
    instanceIdentifier: String,
    displayIdentifier: UInt32?,
    event: IdleScreenSaverCameraDiagnosticEvent
  ) {
    let display = displayIdentifier.map(String.init) ?? "unknown"
    viewLogger.info(
      "\(event.logMessage, privacy: .public) instance=\(instanceIdentifier, privacy: .public) display=\(display, privacy: .public)"
    )
  }

  private func connectSharedState() {
    let bundle = Bundle(for: IdleScreenSaverView.self)
    guard
      Self.boolInfoValue(bundle.object(forInfoDictionaryKey: "IdleScreenSharedContainerEnabled"))
    else {
      viewLogger.info("Shared container access is disabled for this build configuration")
      return
    }
    guard
      let identifier = bundle.object(forInfoDictionaryKey: "IdleScreenAppGroupIdentifier")
        as? String
    else {
      viewLogger.error("Extension bundle is missing IdleScreenAppGroupIdentifier")
      return
    }
    sharedPaths = IdleScreenSharedContainer.locate(appGroupIdentifier: identifier)
    if sharedPaths == nil {
      viewLogger.error("Shared container is unavailable for \(identifier, privacy: .public)")
    }
    if let sharedPaths {
      configurationMonitor = IdleScreenConfigurationMonitor(
        store: IdleScreenConfigurationStore(fileURL: sharedPaths.configurationURL)
      )
      if agentSignalMonitor == nil {
        agentSignalMonitor = IdleScreenAgentSignalMonitor(
          store: IdleScreenAgentSignalStore(
            fileURL: sharedPaths.agentSignalsInboxURL
          )
        )
      }
      refreshConfiguration(at: CACurrentMediaTime())
    }
  }

  private static func boolInfoValue(_ value: Any?) -> Bool {
    if let value = value as? Bool { return value }
    if let value = value as? NSNumber { return value.boolValue }
    if let value = value as? String {
      return ["YES", "TRUE", "1"].contains(value.uppercased())
    }
    return false
  }

  private func refreshConfiguration(at monotonicTime: TimeInterval) {
    var updatedConfiguration: IdleScreenConfiguration?
    if configurationMonitor != nil {
      do {
        updatedConfiguration = try configurationMonitor?.readChange(at: monotonicTime)
      } catch {
        viewLogger.error(
          "Unable to read configuration: \(error.localizedDescription, privacy: .public)")
      }
    }
    if let updated = updatedConfiguration {
      if updated.source != configuration.source {
        detachCameraIfNeeded()
        cameraDiagnosticPolicy = IdleScreenSaverCameraDiagnosticPolicy()
      }
      configuration = updated
    }
    guard let updated = updatedConfiguration else { return }
    updateDisplayPlan()
    updateTypography()
    publishHealth()
    viewLogger.info("Configuration loaded revision=\(updated.revision, privacy: .public)")
  }

  private func updateDisplayPlan() {
    _ = displayCoordinator?.update(
      settings: configuration.display, configurationRevision: configuration.revision)
  }

  private func refreshAgentSignal(at date: Date) {
    guard var monitor = agentSignalMonitor else {
      applyAgentSprites([])
      return
    }
    do {
      if let change = try monitor.poll(at: date) {
        activeAgentSignal = change.signal
        activeAgentSignals = change.signals
      }
      agentSignalMonitor = monitor
      guard activeAgentSignal != nil else {
        applyAgentSprites([])
        return
      }
      let components = Calendar.current.dateComponents([.hour, .minute], from: date)
      let minute = (components.hour ?? 0) * 60 + (components.minute ?? 0)
      let visible = IdleScreenAgentPresentationPolicy.isVisible(
        destination: configuration.agentIntegration.displayDestination,
        display: agentDisplayContext
      )
      let presentations =
        visible
        ? activeAgentSignals.compactMap {
          IdleScreenAgentPresentationPolicy.presentation(
            for: $0,
            configuration: configuration.agentIntegration,
            at: date,
            minuteOfDay: minute
          )
        } : []
      applyAgentSprites(presentations)
    } catch {
      agentSignalMonitor = monitor
      activeAgentSignal = nil
      activeAgentSignals = []
      applyAgentSprites([])
      viewLogger.error(
        "Unable to read AgentSignal inbox: \(error.localizedDescription, privacy: .public)"
      )
    }
  }

  /// Keeps the strongest presentation for accessibility and the per-agent list
  /// for the renderer. Only the strongest drives the temporary look.
  private func applyAgentSprites(
    _ presentations: [IdleScreenAgentOverlayPresentation]
  ) {
    agentSpritePresentations = presentations
    let first = presentations.first
    if first == agentOverlayPresentation {
      setAccessibilityLabel(accessibilityLabel())
    }
    applyAgentPresentation(first)
  }

  private var currentAgentDisplay: DisplayTopology.Display? {
    persistentDisplayIdentifier.flatMap { identifier in
      displayCoordinator?.latestSnapshot?.topology.displays.first {
        $0.persistentIdentifier == identifier
      }
    }
  }

  private var agentDisplayContext: IdleScreenAgentDisplayContext {
    let display = currentAgentDisplay
    let isFocus =
      displayAssignment?.ownsFocalElement == true
      || {
        guard let role = displayAssignment?.role else { return false }
        if case .focus = role { return true }
        return false
      }()
    return IdleScreenAgentDisplayContext(
      isPrimary: display?.isPrimary ?? true,
      isFocus: isFocus || displayCoordinator?.latestSnapshot == nil
    )
  }

  /// The scene draws agent status as sprites, so there is no card to lay out.
  /// The view itself stays the accessibility element carrying the label.
  private func applyAgentPresentation(
    _ presentation: IdleScreenAgentOverlayPresentation?
  ) {
    guard presentation != agentOverlayPresentation else { return }
    agentOverlayPresentation = presentation
    agentOverlayApplicationCount += 1
    guard presentation != nil else {
      setAccessibilityElement(false)
      setAccessibilityLabel(nil)
      return
    }
    setAccessibilityElement(true)
    setAccessibilityLabel(accessibilityLabel())
  }

  private func refreshLayerContentsScale() {
    let scale = backingScaleProvider(window)
    glyphLayer.contentsScale = scale
    agentFallbackLayer.contentsScale = scale
    if clockLayer.contentsScale != scale { clockLayer.contentsScale = scale }
    if dimLayer.contentsScale != scale { dimLayer.contentsScale = scale }
  }

  private func updateTypography() {
    let baseSize = isPreviewMode ? 14.0 : 26.0
    let fontSize = baseSize * (0.65 + configuration.appearance.glyphScale)
    glyphLayer.font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
    glyphLayer.fontSize = fontSize
    glyphLayer.opacity = Float(0.42 + configuration.appearance.contrast * 0.5)
  }

  private func publishHealth() {
    guard let sharedPaths else { return }
    let bundle = Bundle(for: IdleScreenSaverView.self)
    let report = IdleScreenProcessHealth(
      process: .screenSaverExtension,
      instanceIdentifier: instanceIdentifier,
      displayIdentifier: displayIdentifier,
      lifecycle: diagnosticState.lifecycle,
      build: IdleScreenBuildIdentity(
        version: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
          ?? "unknown",
        buildNumber: bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown",
        bundleIdentifier: bundle.bundleIdentifier ?? "unknown"
      ),
      updatedAt: Date(),
      configurationRevision: configuration.revision,
      issue: nil
    )
    let logger = viewLogger
    IdleScreenHealthStore(directoryURL: sharedPaths.healthDirectoryURL).writeInBackground(report) {
      error in
      logger.error("Unable to publish health: \(error.localizedDescription, privacy: .public)")
    }
  }

  private var displayLogValue: String {
    displayIdentifier.map(String.init) ?? "unknown"
  }

  /// Keeps the emergency non-Metal layer truthful to the selected creative
  /// pattern. Camera bytes still never enter this fallback path, but the
  /// configured procedural fallback no longer collapses to an unrelated
  /// single-glyph animation when Metal initialization fails.
  private func proceduralFallbackGlyphField(
    elapsed: TimeInterval,
    rendererConfiguration: IdleScreenRendererConfiguration
  ) -> String {
    let columns = isPreviewMode ? 24 : 54
    let rows = isPreviewMode ? 9 : 18
    let settings = rendererConfiguration.proceduralSettings

    return (0..<rows).map { row in
      (0..<columns).map { column in
        let sample = IdleScreenProceduralPatterns.cellSample(
          patternRawValue: rendererConfiguration.patternRawValue,
          settings: settings,
          column: column,
          row: row,
          columns: columns,
          rows: rows,
          glyphCount: Self.fallbackGlyphRamp.count,
          time: elapsed,
          viewport: rendererConfiguration.viewport,
          sceneSeed: rendererConfiguration.sceneSeed,
          sceneBrightness: rendererConfiguration.sceneBrightness,
          autoCycleOffset: autoCycleOffset
        )
        return String(Self.fallbackGlyphRamp[sample.glyphIndex])
      }.joined(separator: " ")
    }.joined(separator: "\n")
  }
}
