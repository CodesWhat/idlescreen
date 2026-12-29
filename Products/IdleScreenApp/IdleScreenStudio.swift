// IdleScreen companion workbench.
// macOS 26+, SwiftUI.

import Combine
import Foundation
import IdleScreenCore
import IdleScreenDisplay
import IdleScreenRenderer
import MetalKit
import OSLog
import SwiftUI

private let previewLogger = Logger(subsystem: "com.idlescreen.app", category: "Preview")

#if !IDLESCREEN_APP_COMPILE_GATE
  @main
#endif
struct IdleScreenApp: App {
  @NSApplicationDelegateAdaptor(IdleScreenAppDelegate.self) private var appDelegate
  @State private var model = IdleScreenAppModel.shared

  var body: some Scene {
    MenuBarExtra {
      IdleScreenMenuBar()
        .environment(model)
    } label: {
      let glyph = appDelegate.menuBarGlyph
      let assetName = glyph.assetName
      Image(nsImage: glyph.image)
        .accessibilityLabel(glyph.state.accessibilityDescription)
        .id(assetName)
    }
    .menuBarExtraStyle(.menu)
    .commands {
      CommandGroup(after: .appInfo) {
        Button("IdleScreen Settings…") { appDelegate.showSettings() }.keyboardShortcut(",")
      }
      CommandGroup(after: .help) {
        Button("Diagnostics…") { appDelegate.showDiagnostics() }
      }
    }
  }
}

enum Destination: String, CaseIterable, Identifiable {
  case studio = "Scene"
  case aquarium = "Aquarium"
  case displays = "Displays"
  case integrations = "Agents"
  case status = "Settings"

  static let primaryCases: [Destination] = [.studio, .aquarium, .displays, .integrations, .status]

  var id: String { rawValue }
  var symbol: String {
    switch self {
    case .studio: "play.rectangle"
    case .aquarium: "fish"
    case .displays: "rectangle.3.group"
    case .integrations: "point.3.connected.trianglepath.dotted"
    case .status: "waveform.path.ecg"
    }
  }
}

@MainActor
@Observable
final class IdleScreenCompanionNavigation {
  var destination: Destination = .studio
  // Stays paused across navigation and device changes. Never changes the saver.
  var cameraPreviewPaused = true
  let workspace: SaverWorkspace
  var settingsTab: CompanionSettingsTab = .general
  var showingSetup = false
  func showSetup(fromCamera: Bool = false) {
    if fromCamera { setupSession.reopenFromCameraCard() } else { setupSession.continueSetup() }
    settings(.general)
    showingSetup = true
  }
  var openPreferences: (() -> Void)?
  var openMainWindow: (() -> Void)?

  /// Brings the main window forward on the screen saver gallery.
  func showGallery() {
    workspace.close()
    destination = .studio
    openMainWindow?()
  }

  func settings(_ tab: CompanionSettingsTab) {
    settingsTab = tab
    openPreferences?()
  }
  /// Setup progress that survives navigating away and back: the camera skip, the one-time upgrade auto-skip, the last fresh
  /// macOS answer, and "Set up later".
  var setupSession = SetupSession()
  /// Set by "Set up later". Studio shows instead of the setup flow until setup is reopened.
  var isSetupDeferred: Bool {
    get { setupSession.isDeferred }
    set { setupSession.isDeferred = newValue }
  }
  private let preferences: UserDefaults?

  private enum Preference {
    static let savedLooks = "workbench.showsSavedLooks"
    static let inspector = "workbench.inspectorVisible"
    static let sceneInspector = "workbench.sceneInspectorVisible"
    static let display = "workbench.previewDisplay"
  }

  init(preferences: UserDefaults? = nil) {
    workspace = SaverWorkspace(preferences: preferences)
    self.preferences = preferences
    showsSavedLooks = preferences?.bool(forKey: Preference.savedLooks) ?? false
    isInspectorVisible = preferences?.object(forKey: Preference.inspector) as? Bool ?? true
    isSceneInspectorVisible = preferences?.bool(forKey: Preference.sceneInspector) ?? false
    previewDisplayIdentifier = preferences?.string(forKey: Preference.display).map {
      .init(rawValue: $0)
    }
  }

  var showsSavedLooks = false {
    didSet { preferences?.set(showsSavedLooks, forKey: Preference.savedLooks) }
  }
  var isInspectorVisible = true {
    didSet { preferences?.set(isInspectorVisible, forKey: Preference.inspector) }
  }
  var isSceneInspectorVisible = false {
    didSet { preferences?.set(isSceneInspectorVisible, forKey: Preference.sceneInspector) }
  }

  var currentInspectorVisible: Bool {
    destination == .studio ? isSceneInspectorVisible : isInspectorVisible
  }
  var displayAspectRatio: CGFloat = 16 / 9
  var previewDisplayIdentifier: DisplayTopology.PersistentDisplayIdentifier? {
    didSet { preferences?.set(previewDisplayIdentifier?.rawValue, forKey: Preference.display) }
  }

  func showCameraDiagnostics() {
    settings(.diagnostics)
  }
}

struct ContentView: View {
  @Environment(IdleScreenAppModel.self) private var model
  @Environment(IdleScreenCompanionCameraClient.self) private var cameraClient
  @Environment(IdleScreenCompanionNavigation.self) private var navigation
  @Environment(DisplaySceneCoordinator.self) private var displayCoordinator
  var body: some View {
    ZStack {
      let browsing = navigation.workspace.entry == nil && navigation.destination == .studio
      SaverGallery()
        .opacity(browsing ? 1 : 0)
        .allowsHitTesting(browsing)
        .disabled(!browsing)
        .accessibilityHidden(!browsing)
      if !browsing {
        Group {
          switch navigation.destination {
          case .studio: StudioView()
          case .aquarium:
            VStack(spacing: 0) {
              HStack {
                Button("Aquarium", systemImage: "chevron.left") { navigation.destination = .studio }
                  .buttonStyle(.designSecondary).keyboardShortcut("[")
                Text("Changes save to the shared tank immediately.").foregroundStyle(
                  DesignPalette.ink2)
                Spacer()
              }.padding(.leading, 96).frame(height: 54)
              DesignHairline()
              IdleScreenAquariumWorkspaceView()
            }
          case .displays: DisplaysView()
          case .integrations: IntegrationsView()
          case .status: StatusView()
          }
        }
        .background(DesignPalette.surface)
      }
    }
    .background(DesignPalette.bg)
    .ignoresSafeArea()
    .windowAppearance(Self.windowAppearance(for: navigation.destination))
    .onAppear { model.refresh() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    { _ in model.refresh() }
    .alert(
      "Couldn’t save changes",
      isPresented: Binding(
        get: { navigation.workspace.error != nil },
        set: { if !$0 { navigation.workspace.error = nil } })
    ) {
      Button("OK") { navigation.workspace.error = nil }
    } message: {
      Text(navigation.workspace.error ?? "")
    }
    .onChange(of: model.configuration.revision, initial: true) {
      _, _ in updateDisplayPresentation()
    }
    .onChange(of: displayCoordinator.latestSnapshot?.generation, initial: true) { _, _ in
      synchronizePreviewDisplay()
    }
    .onChange(of: navigation.previewDisplayIdentifier) { _, _ in
      synchronizePreviewDisplay()
    }
    .task {
      while !Task.isCancelled {
        model.agentIntegration.refreshAgentSignals()
        try? await Task.sleep(for: .seconds(1))
      }
    }
  }

  private func synchronizePreviewDisplay() {
    guard let topology = displayCoordinator.latestSnapshot?.topology else { return }
    let displays = topology.displays.filter { $0.mirrorTargetIdentifier == nil }
    let selected =
      displays.first { $0.persistentIdentifier == navigation.previewDisplayIdentifier }
      ?? displays.first(where: \.isPrimary) ?? displays.first
    navigation.previewDisplayIdentifier = selected?.persistentIdentifier
    if let selected {
      navigation.displayAspectRatio = selected.logicalFrame.width / selected.logicalFrame.height
    }
  }

  private func updateDisplayPresentation() {
    _ = displayCoordinator.update(
      settings: model.configuration.display,
      configurationRevision: model.configuration.revision)
  }

  static func windowAppearance(for destination: Destination, showsSetup: Bool = false)
    -> NSAppearance?
  {
    nil
  }

}

struct StudioView: View {
  @Environment(IdleScreenAppModel.self) private var activeModel
  private var model: SaverWorkspace { navigation.workspace }
  @Environment(IdleScreenCompanionCameraClient.self) private var cameraClient
  @Environment(IdleScreenCompanionNavigation.self) private var navigation
  @Environment(DisplaySceneCoordinator.self) private var displayCoordinator
  @State private var isOnScreen = false
  @State private var immersive = false
  @State private var enteredFullScreen = false
  @State private var isPixelAdvancedExpanded = false
  @State private var isLoupeEnabled = false
  @State private var loupePointerLocation: CGPoint?
  @State private var studioClockStartedAt = Date()
  @State private var aquariumPreview = IdleScreenStudioAquariumPreview()
  @State private var aquariumPreviewWanted = false
  @State private var aquariumRecheck = Timer.publish(every: 1, on: .main, in: .common)
    .autoconnect()
  @State private var isSaveLookPresented = false
  @State private var lookNameDraft = ""
  @State private var lookBeingRenamed: IdleScreenSavedLook?
  @State private var pendingLookDeletion: IdleScreenSavedLook?
  @AppStorage(IdleScreenSetupStore.completedKey) private var setupCompleted = false

  /// Render fixtures can open advanced material controls.
  init(pixelAdvancedInitiallyExpanded: Bool = false) {
    _isPixelAdvancedExpanded = State(initialValue: pixelAdvancedInitiallyExpanded)
  }

  private enum CameraPillStatus {
    case quiet
    case paused
    case live
    case starting
    case unavailable
    case checking

    var label: String {
      switch self {
      case .quiet: "Quiet display"
      case .paused: "Sample"
      case .live: "Camera Live"
      case .starting: "Camera Starting"
      case .unavailable: "Camera Unavailable"
      case .checking: "Camera Checking"
      }
    }

    var kind: DesignStatusKind {
      switch self {
      case .paused, .quiet: .neutral
      case .live: .ok
      case .starting, .checking: .pending
      case .unavailable: .attention
      }
    }
  }

  var body: some View {
    VStack(spacing: 0) {
      if !immersive {
        editorHeader
        DesignHairline()
      }
      HStack(spacing: 0) {
        VStack(spacing: 0) {
          previewCanvas.frame(maxWidth: .infinity, maxHeight: .infinity).background(.black)
          if !immersive { canvasToolbar }
        }
        if !immersive {
          Divider()
          Group { if aquariumSelected { tankInspector } else { sceneInspector } }
            .frame(width: 320)
            .background(DesignPalette.surface)
        }
      }
    }
    .background(DesignPalette.surface)
    .onExitCommand { if immersive { exitPreview() } else { model.close() } }
    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) {
      _ in
      immersive = false
      enteredFullScreen = false
    }
    .onAppear {
      studioClockStartedAt = Date()
      isOnScreen = true
      reconcileCameraPreviewSurface()
    }
    .onChange(of: model.configuration.source) { _, _ in
      reconcileCameraPreviewSurface()
    }
    .onChange(of: navigation.previewDisplayIdentifier) { _, _ in
      reconcileCameraPreviewSurface()
    }
    .onChange(of: model.requiresCameraApply(activeModel.configuration)) { _, pending in
      if pending { navigation.cameraPreviewPaused = true }
    }
    .onChange(of: previewUsesCamera) { _, _ in
      reconcileCameraPreviewSurface()
    }
    .onChange(of: cameraClient.canStartCameraPreview) { _, canStart in
      guard previewUsesCamera, canStart else { return }
      cameraClient.startCameraPreview()
    }
    .onDisappear {
      isLoupeEnabled = false
      loupePointerLocation = nil
      // A change callback can still run after this and must not reopen the camera.
      isOnScreen = false
      navigation.cameraPreviewPaused = true
      cameraClient.studioCameraEditorDidChange(isPresented: false, wantsLivePreview: false)
    }
    .alert("Save Current Look", isPresented: $isSaveLookPresented) {
      TextField("Look name", text: $lookNameDraft)
      Button("Cancel", role: .cancel) {}
      Button("Save") {
        if !activeModel.storeLook(SaverVisual(model.configuration), name: lookNameDraft) {
          model.error =
            activeModel.lookRejection ?? "Couldn’t save this look. Check Settings → Diagnostics."
        }
      }
      .disabled(lookNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    } message: {
      Text("Save this screen saver, palette, and its adjustments.")
    }
    .alert(
      "Rename Saved Look",
      isPresented: Binding(
        get: { lookBeingRenamed != nil },
        set: { if !$0 { lookBeingRenamed = nil } }
      )
    ) {
      TextField("Look name", text: $lookNameDraft)
      Button("Cancel", role: .cancel) { lookBeingRenamed = nil }
      Button("Rename") {
        if let lookBeingRenamed,
          !activeModel.renameSavedLook(id: lookBeingRenamed.id, to: lookNameDraft)
        {
          model.error =
            activeModel.lookRejection
            ?? "Couldn’t rename this look. Check Settings → Diagnostics."
        }
        lookBeingRenamed = nil
      }
      .disabled(lookNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
    .confirmationDialog(
      "Delete Saved Look?",
      isPresented: Binding(
        get: { pendingLookDeletion != nil },
        set: { if !$0 { pendingLookDeletion = nil } }
      ),
      presenting: pendingLookDeletion
    ) { savedLook in
      Button("Delete “\(savedLook.name)”", role: .destructive) {
        if !activeModel.removeSavedLook(id: savedLook.id) {
          model.error = "Couldn’t delete this look. Check Settings → Diagnostics."
        }
        pendingLookDeletion = nil
      }
      Button("Cancel", role: .cancel) { pendingLookDeletion = nil }
    }
  }

  @ViewBuilder
  private var previewCanvas: some View {
    GeometryReader { geometry in
      let canvasSize = IdleScreenPreviewWindowGeometry.fittedPreviewSize(
        inside: geometry.size, aspectRatio: previewAspectRatio)
      ZStack {
        Color.black.frame(width: canvasSize.width, height: canvasSize.height)

        if cameraClient.isMainWindowPresentationActive,
          canvasSize.width > 0,
          canvasSize.height > 0
        {
          ZStack(alignment: .topLeading) {
            // The Metal frame stays live while the 3D tank loads and as the failed fallback,
            // and is dropped once the 3D tank is running so two renderers never run at once.
            if !(aquariumPreviewWanted && aquariumPreview.phase == .running) {
              TimelineView(.periodic(from: .now, by: 1)) { timeline in
                IdleScreenMetalPreview(
                  configuration: previewRendererConfiguration(at: timeline.date),
                  mode: previewRendererMode,
                  cameraFrame: previewFrame,
                  cameraFrameRelay: previewUsesCamera ? cameraClient.rendererFrameRelay : nil,
                  pointerLocationDidChange: { location in
                    guard isLoupeEnabled else { return }
                    loupePointerLocation = location
                  }
                )
              }
              .background(.black)
            }

            if aquariumPreviewWanted, aquariumPreview.isPresenting,
              let hostView = aquariumPreview.hostView
            {
              IdleScreenStudioAquariumPreviewHost(
                hostView: hostView, visible: aquariumPreview.phase == .running
              )
              .frame(width: canvasSize.width, height: canvasSize.height)
              .allowsHitTesting(false)
            }

            if isLoupeEnabled,
              !(aquariumPreviewWanted && aquariumPreview.phase == .running),
              let loupePointerLocation
            {
              TimelineView(
                .animation(minimumInterval: 1 / 15)
              ) { timeline in
                IdleScreenLoupeView(
                  configuration: previewRendererConfiguration(at: timeline.date),
                  mode: previewRendererMode,
                  cameraFrame: previewFrame,
                  canvasSize: canvasSize,
                  pointerLocation: loupePointerLocation,
                  elapsedTime: max(
                    0,
                    timeline.date.timeIntervalSince(
                      studioClockStartedAt
                    )
                  )
                )
              }
            }

            if previewUsesCamera,
              let guidance = cameraSetupGuidance
            {
              cameraSetupOverlay(guidance)
                .frame(
                  maxWidth: .infinity,
                  maxHeight: .infinity,
                  alignment: .center
                )
            }

          }
          .frame(width: canvasSize.width, height: canvasSize.height)
        }
      }
      .frame(width: geometry.size.width, height: geometry.size.height)
    }
    .onChange(of: wantsAquarium3DPreview, initial: true) { _, wanted in
      aquariumPreviewWanted = wanted
    }
    .onReceive(aquariumRecheck) { _ in
      // Agent looks expire and quiet hours change even without a settings edit.
      let wanted = wantsAquarium3DPreview
      if wanted != aquariumPreviewWanted { aquariumPreviewWanted = wanted }
      if wanted, aquariumPreview.phase == .running {
        Task { await aquariumPreview.update(tankPresentation) }
      }
    }
    .onReceive(
      NSWorkspace.shared.notificationCenter.publisher(
        for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
    ) { _ in
      let wanted = wantsAquarium3DPreview
      if wanted != aquariumPreviewWanted { aquariumPreviewWanted = wanted }
    }
    .task(id: aquariumPreviewWanted) {
      if aquariumPreviewWanted {
        aquariumPreview.start { tankPresentation }
      } else {
        aquariumPreview.stop()
      }
    }
    .task(id: aquariumPreview.phase == .running ? tankPresentation : nil) {
      if aquariumPreviewWanted, aquariumPreview.phase == .running {
        await aquariumPreview.update(tankPresentation)
        while !Task.isCancelled, aquariumPreview.phase == .running, aquariumSelected {
          do { try await Task.sleep(for: .seconds(8)) } catch { return }
          await aquariumPreview.refreshStock()
        }
      }
    }
    .onDisappear { aquariumPreview.stop() }
  }

  /// The Scene tab previews the saver's 3D tank for the Aquarium scene. It stays off while
  /// another tab is showing, so the Aquarium tab's editor and this preview never both hold a
  /// WebGL context.
  private var wantsAquarium3DPreview: Bool {
    var isQuietDisplay = false
    if case .quiet? = previewAssignment?.role { isQuietDisplay = true }
    return navigation.destination == .studio
      && cameraClient.isMainWindowPresentationActive
      && IdleScreenStudioAquariumPreview.shouldPresent(
        patternRawValue: previewRendererConfiguration(at: Date()).patternRawValue,
        mode: previewRendererMode,
        isQuietDisplay: isQuietDisplay)
  }

  private var previewAssignment: DisplaySceneAssignment? {
    let plan = displayCoordinator.latestPlan
    if let identifier = navigation.previewDisplayIdentifier,
      let assignment = plan?.assignment(for: identifier)
    {
      return assignment
    }
    return plan?.assignments.first(where: { !$0.isMirrorFollower })
  }

  private var sampleRequested: Bool {
    navigation.cameraPreviewPaused || model.requiresCameraApply(activeModel.configuration)
  }

  private var previewUsesCamera: Bool {
    StudioCameraPreviewReconciliation.usesCamera(
      source: model.configuration.source,
      previewRole: previewAssignment?.role,
      paused: sampleRequested
    )
  }

  private var previewRendererMode: IdleScreenRendererMode {
    // Keep the lease while waiting for a fresh frame, but show the same fallback as the saver.
    usesSample || (previewUsesCamera && !cameraClient.isUsingProceduralFallback)
      ? .camera : .generative
  }

  private func previewRendererConfiguration(at date: Date) -> IdleScreenRendererConfiguration {
    model.configuration
      .rendererConfiguration(
        for: previewAssignment,
        agentPresentations: activeModel.agentIntegration.agentPresentations(at: date),
        reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
      )
  }

  private var usesSample: Bool {
    cameraSourceSelected && sampleRequested && !isQuietPreview
  }

  private var previewFrame: IdleScreenRendererCameraFrame? {
    if usesSample { return Self.sampleFrame }
    return previewUsesCamera ? cameraClient.rendererCameraFrame : nil
  }

  private static let sampleFrame: IdleScreenRendererCameraFrame? = {
    var pixels = [UInt8]()
    for y in 0..<90 {
      for x in 0..<160 {
        let sun = (x - 104) * (x - 104) + (y - 30) * (y - 30) < 225
        let ridge = 50 + Int(10 * sin(Double(x) / 16))
        if y > 64 {
          let reflection = abs(x - 104 + Int(5 * sin(Double(y) * 2))) < (90 - y) / 2
          pixels += reflection ? [110, 180, 245, 255] : [100, 55, 24, 255]
        } else if y > ridge {
          pixels += [78, 42, 25, 255]
        } else {
          pixels += sun ? [167, 234, 255, 255] : [185, UInt8(65 + y * 2), UInt8(48 + y * 3), 255]
        }
      }
    }
    return pixels.withUnsafeBytes {
      IdleScreenRendererCameraFrame.samplingBGRA(
        producerStreamEpoch: UInt64.max, sequence: 1, width: 160, height: 90, bytesPerRow: 640,
        pixels: $0, columns: 160, rows: 90)
    }
  }()

  private var cameraSourceSelected: Bool {
    model.configuration.source == .camera
  }

  private var cameraPillStatus: CameraPillStatus {
    if isQuietPreview { return .quiet }
    if sampleRequested { return .paused }
    if previewRendererMode == .camera {
      return .live
    }
    if cameraSetupGuidance != nil {
      return .unavailable
    }
    if cameraClient.isPreviewLeaseRequested
      || cameraClient.canStartCameraPreview
    {
      return .starting
    }
    return .checking
  }

  private func reconcileCameraPreviewSurface() {
    cameraClient.studioCameraEditorDidChange(
      isPresented: isOnScreen && cameraSourceSelected,
      wantsLivePreview: isOnScreen && previewUsesCamera)
  }

  @ViewBuilder
  private func cameraSetupOverlay(_ guidance: CameraCardGuidance) -> some View {
    VStack(spacing: 8) {
      Image(systemName: DesignStatusKind.attention.symbol)
        .font(.system(size: 22, weight: .semibold))
        .foregroundStyle(DesignStatusKind.attention.color)
        .accessibilityHidden(true)
      Text(guidance.title)
        .font(DesignFont.sans(DesignFont.panelTitle, .semibold))
        .foregroundStyle(DesignPalette.ink)
        .accessibilityAddTraits(.isHeader)
      Text(guidance.detail)
        .font(DesignFont.sans(DesignFont.detail))
        .foregroundStyle(DesignPalette.ink2)
        .multilineTextAlignment(.center)
      if let actionTitle = guidance.actionTitle {
        Button(actionTitle) {
          performCameraSetupAction(guidance.action)
        }
        .buttonStyle(.designPrimary)
      }
    }
    .padding(.horizontal, 20)
    .padding(.vertical, 16)
    .frame(maxWidth: 310)
    .studioPanel()
    .accessibilityElement(children: .contain)
  }

  private func performCameraSetupAction(_ action: CameraCardGuidance.Action) {
    switch action {
    case .openSetup:
      navigation.showSetup(fromCamera: true)
    case .allowAccess, .openCameraPrivacy:
      cameraClient.performSetupCameraAction()
    case .openStatus:
      navigation.settings(.diagnostics)
    case .none:
      break
    }
  }

  /// Studio only reports a camera that stopped working. First-run permission and agent setup lives in the setup flow and Status.
  private var cameraSetupGuidance: CameraCardGuidance? {
    guard cameraHasRuntimeFailure else { return nil }
    return CameraCardGuidance.make(
      authorization: cameraClient.readinessSnapshot.authorization, setupCompleted: setupCompleted)
  }

  private var cameraHasRuntimeFailure: Bool {
    let snapshot = cameraClient.readinessSnapshot
    if let bootstrapStatus = cameraClient.bootstrapStatus, bootstrapStatus != .ready {
      return true
    }
    switch snapshot.serviceRegistration {
    case .notRegistered, .notFound, .requiresApproval, .failed: return true
    case .unknown, .enabled: break
    }
    switch snapshot.identity {
    case .absent, .stale, .mismatched: return true
    case .unknown, .current: break
    }
    switch snapshot.liveSnapshot {
    case .unavailable, .rejected: return true
    case .unknown, .accepted: break
    }
    switch snapshot.authorization {
    case .observed(.notDetermined), .observed(.denied), .observed(.restricted): return true
    case .unknown, .observed(.authorized): break
    }
    switch cameraClient.controlReachability {
    case .unreachable, .timedOut: return true
    case .unknown, .reachable: break
    }
    if cameraClient.isPreviewLeaseRequested {
      switch snapshot.frame {
      case .unavailable, .stalled: return true
      case .unknown, .awaitingFirstFrame, .ready: break
      }
    }
    return false
  }

  private var canvasToolbar: some View {
    ViewThatFits(in: .horizontal) {
      canvasToolbarItems.labelStyle(.titleAndIcon)
      canvasToolbarItems.labelStyle(.iconOnly)
    }
    .font(DesignFont.sans(DesignFont.caption))
    .foregroundStyle(DesignPalette.ink2)
    .buttonStyle(.plain)
    .padding(.horizontal, 16)
    .frame(height: 36)
    .background(DesignPalette.surface)
    .overlay(alignment: .bottom) { DesignHairline() }
  }

  private var canvasToolbarItems: some View {
    HStack(spacing: 14) {
      Button("Preview Full Screen", systemImage: "arrow.up.left.and.arrow.down.right") {
        isLoupeEnabled = false
        immersive = true
        if let window = NSApp.keyWindow, !window.styleMask.contains(.fullScreen) {
          enteredFullScreen = true
          window.toggleFullScreen(nil)
        }
      }.help("Preview full screen. Press Escape to return.")
      if previewDisplays.count > 1 {
        Menu {
          ForEach(previewDisplays, id: \.persistentIdentifier) { display in
            Button(displayLabel(display.persistentIdentifier)) {
              navigation.previewDisplayIdentifier = display.persistentIdentifier
            }
          }
        } label: {
          Label("Preview on · \(previewDisplayLabel)", systemImage: "display")
        }
        .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Preview on")
      }
      Spacer(minLength: 0)
      if cameraSourceSelected {
        DesignStatus(kind: cameraPillStatus.kind, text: cameraPillStatus.label)
        Button(
          navigation.cameraPreviewPaused ? "Live Preview" : "Pause Preview",
          systemImage: navigation.cameraPreviewPaused ? "video" : "pause.fill"
        ) {
          navigation.cameraPreviewPaused.toggle()
        }.accessibilityIdentifier("camera-preview-toggle")
          .disabled(isQuietPreview || model.requiresCameraApply(activeModel.configuration))
        if model.requiresCameraApply(activeModel.configuration) {
          Text("Apply camera changes to preview.").font(.caption)
        }
      }
      if !aquariumSelected && !isQuietPreview
        && !(aquariumPreviewWanted && aquariumPreview.isPresenting)
        && (cameraSourceSelected
          || ![.pixelMaterials, .demoScroller].contains(model.configuration.creative.pattern))
      {
        Button("Inspect Cells", systemImage: "magnifyingglass") {
          isLoupeEnabled.toggle()
          loupePointerLocation = nil
        }.accessibilityValue(isLoupeEnabled ? "On" : "Off")
          .foregroundStyle(isLoupeEnabled ? DesignPalette.accentMark : DesignPalette.ink2)
      }
    }
  }

  private func exitPreview() {
    immersive = false
    if enteredFullScreen, let window = NSApp.keyWindow, window.styleMask.contains(.fullScreen) {
      window.toggleFullScreen(nil)
    }
    enteredFullScreen = false
  }

  private var editorHeader: some View {
    let current = activeModel.configuration.saver == model.configuration.saver
    let dirty = model.hasDraft(model.configuration.saver)
    return HStack(spacing: 12) {
      Button("All Screen Savers", systemImage: "chevron.left") { model.close() }
        .buttonStyle(.designSecondary).keyboardShortcut("[")
      Text(selectedSaverName).font(DesignFont.display(26)).lineLimit(1)
      if dirty { Text("Draft").designEyebrow() }
      Spacer(minLength: 4)
      SaverUndoButton()
      looksMenu
      if current && !dirty {
        Label("Current", systemImage: "checkmark").foregroundStyle(DesignPalette.accentMark)
      } else {
        Button(current ? "Apply Changes" : "Use \(selectedSaverName)") {
          model.apply(to: activeModel)
        }
        .buttonStyle(.designPrimary).keyboardShortcut(.return, modifiers: .command)
      }
    }
    .padding(.leading, 96).padding(.trailing, 20).frame(height: 60)
  }

  private var looksMenu: some View {
    let looks = activeModel.configuration.savedLooks.filter {
      $0.snapshot.saver == model.configuration.saver
    }
    return Menu("Looks") {
      Button("Save As…") { beginSavingLook() }
        .disabled(activeModel.configuration.savedLooks.count >= IdleScreenSavedLook.maximumCount)
      if activeModel.configuration.savedLooks.count >= IdleScreenSavedLook.maximumCount {
        Text("Delete a look to make room.")
      }
      ForEach(looks) { look in
        Menu(look.name) {
          Button("Preview") { model.load(look) }
          Button("Update from Preview") {
            if !activeModel.storeLook(
              SaverVisual(model.configuration), name: look.name, replacing: look.id)
            {
              model.error = "Couldn’t update the saved look. Check Settings → Diagnostics."
            }
          }.disabled(look.snapshot == SaverVisual(model.configuration).look)
          Button("Rename…") {
            lookNameDraft = look.name
            lookBeingRenamed = look
          }
          Divider()
          Button("Delete…", role: .destructive) { pendingLookDeletion = look }
        }
      }
      if model.hasDraft(model.configuration.saver) {
        Divider()
        Button("Discard Draft") { model.discard() }
      }
    }.fixedSize()
  }

  private var previewDisplays: [DisplayTopology.Display] {
    displayCoordinator.latestSnapshot?.topology.displays.filter { $0.mirrorTargetIdentifier == nil }
      ?? []
  }

  private var selectedPreviewDisplay: DisplayTopology.Display? {
    previewDisplays.first { $0.persistentIdentifier == navigation.previewDisplayIdentifier }
      ?? previewDisplays.first(where: \.isPrimary) ?? previewDisplays.first
  }

  private var previewAspectRatio: CGFloat {
    guard let frame = selectedPreviewDisplay?.logicalFrame else {
      return navigation.displayAspectRatio
    }
    return frame.width / frame.height
  }

  private var previewDisplayLabel: String {
    selectedPreviewDisplay.map { displayLabel($0.persistentIdentifier) } ?? "Display"
  }

  private func displayLabel(_ identifier: DisplayTopology.PersistentDisplayIdentifier) -> String {
    guard let index = previewDisplays.firstIndex(where: { $0.persistentIdentifier == identifier })
    else { return "Display" }
    return previewDisplays[index].isPrimary ? "Main display" : "Display \(index + 1)"
  }

  private var aquariumSelected: Bool {
    !cameraSourceSelected && model.configuration.creative.pattern == .aquarium
  }

  private var cameraStylePicker: some View {
    Picker(
      "Camera treatment",
      selection: Binding(
        get: { model.configuration.creative.cameraStyle },
        set: { model.updateCameraStyle($0) }
      )
    ) {
      ForEach(IdleScreenCameraStyle.allCases, id: \.self) { style in
        Text(style.rawValue.capitalized).tag(style)
      }
    }
    .labelsHidden().accessibilityLabel("Camera treatment")
    .accessibilityIdentifier("camera-treatment")
  }

  private var fallbackPicker: some View {
    Picker(
      "Fallback",
      selection: Binding(
        get: { model.configuration.creative.pattern },
        set: { model.updateCreativePattern($0) }
      )
    ) {
      ForEach(IdleScreenCreativePattern.allCases) { pattern in
        Text(pattern.displayName).tag(pattern)
      }
    }.pickerStyle(.menu).accessibilityIdentifier("camera-fallback")
  }

  private var isQuietPreview: Bool {
    if case .quiet? = previewAssignment?.role { return true }
    return false
  }

  private var tankPresentation: IdleScreenAquariumWebSurface.Presentation {
    model.configuration.creative.aquarium.presentation(
      isPrimary: selectedPreviewDisplay?.isPrimary ?? true,
      isFocus: previewAssignment?.ownsFocalElement == true
        || {
          if case .focus? = previewAssignment?.role { return true }
          return false
        }(),
      agents: activeModel.configuration.agentIntegration,
      activity: activeModel.agentIntegration.agentPresentations())
  }

  private var tankViewBinding: Binding<IdleScreenTankView> {
    Binding(
      get: {
        model.configuration.creative.aquarium.resolvedView(
          isPrimary: selectedPreviewDisplay?.isPrimary ?? true)
      },
      set: { view in
        let primary = selectedPreviewDisplay?.isPrimary ?? true
        model.updateAquarium {
          if primary { $0.view = view } else { $0.secondary = view }
        }
      })
  }

  private var tankPicker: some View {
    Picker("Aquarium view", selection: tankViewBinding) {
      ForEach(IdleScreenTankView.allCases, id: \.self) { view in
        Text(view.rawValue.capitalized).tag(view)
      }
    }
    .labelsHidden().accessibilityLabel("Aquarium view")
    .accessibilityIdentifier("aquarium-view")
  }

  private var tankLighting: some View {
    Picker(
      "Light",
      selection: Binding(
        get: { model.configuration.creative.aquarium.lighting },
        set: { value in model.updateAquarium { $0.lighting = value } }
      )
    ) {
      ForEach(IdleScreenTankLighting.allCases, id: \.self) { light in
        Text(light == .original ? "Tank setting" : light.rawValue.capitalized).tag(light)
      }
    }.pickerStyle(.menu)
  }

  private var secondaryPicker: some View {
    Picker(
      "Other displays",
      selection: Binding<IdleScreenTankView?>(
        get: { model.configuration.creative.aquarium.secondary },
        set: { value in model.updateAquarium { $0.secondary = value } }
      )
    ) {
      Text("Match main").tag(nil as IdleScreenTankView?)
      ForEach(IdleScreenTankView.allCases, id: \.self) { view in
        Text(view.rawValue.capitalized).tag(Optional(view))
      }
    }.pickerStyle(.menu)
  }

  private var subjectPicker: some View {
    let selected = model.configuration.creative.aquarium.shrimpID
    let residents = aquariumPreview.shrimp
    return Picker(
      "Shrimp",
      selection: Binding<String?>(
        get: { model.configuration.creative.aquarium.shrimpID },
        set: { value in model.updateAquarium { $0.shrimpID = value } }
      )
    ) {
      Text("Automatic").tag(nil as String?)
      if let selected, !residents.contains(where: { $0.id == selected }) {
        Text("Unavailable · whole tank").tag(Optional(selected))
      }
      ForEach(Array(residents.enumerated()), id: \.element.id) { number, shrimp in
        Text("\(number + 1) · \(shrimpName(shrimp))").tag(Optional(shrimp.id))
      }
    }.pickerStyle(.menu)
  }

  private func shrimpName(_ shrimp: IdleScreenAquariumWebSurface.StockAnimal) -> String {
    if shrimp.variant == "red" { return "Red Cherry" }
    return (shrimp.variant ?? shrimp.species).replacingOccurrences(of: "-", with: " ").capitalized
  }

  @ViewBuilder private var tankCaption: some View {
    if isQuietPreview {
      Text("Quiet display · Change its role in Displays to view the 3D tank.")
    } else if aquariumPreview.phase == .failed {
      Text("The 3D tank is unavailable. Showing the pixel tank.")
    } else if aquariumPreview.phase == .loading {
      Text("Opening the planted tank…")
    } else if tankViewBinding.wrappedValue == .cinematic {
      Text(
        "Cinematic waits for grazing, feeding, molts and broods, then returns to the whole tank.")
    } else if tankViewBinding.wrappedValue == .tank {
      Text("Whole tank · 60 × 36 × 36 cm")
    } else if aquariumPreview.shrimp.isEmpty {
      Text("Add a shrimp in Manage tank to see a close-up.")
    } else {
      subjectPicker.fixedSize()
    }
  }

  private func habitatRow<Value: Equatable>(
    _ label: String, _ key: WritableKeyPath<IdleScreenHabitat, Value>,
    _ choices: [(Value, String)]
  ) -> some View {
    let primary = selectedPreviewDisplay?.isPrimary ?? true
    let layout = model.configuration.creative.aquarium.resolvedHabitat(isPrimary: primary)
    let index = choices.firstIndex { $0.0 == layout[keyPath: key] } ?? 0
    func move(_ delta: Int) {
      model.updateAquarium { tank in
        var next = tank.resolvedHabitat(isPrimary: primary)
        next[keyPath: key] = choices[(index + delta + choices.count) % choices.count].0
        if primary { tank.habitat = next } else { tank.secondaryHabitat = next }
      }
    }
    return HStack {
      Text(label).frame(width: 52, alignment: .leading)
      Button {
        move(-1)
      } label: {
        Image(systemName: "chevron.left")
      }
      .accessibilityLabel("Previous " + label)
      Text(choices[index].1).lineLimit(1).minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity).accessibilityLabel(label + ", " + choices[index].1)
      Button {
        move(1)
      } label: {
        Image(systemName: "chevron.right")
      }
      .accessibilityLabel("Next " + label)
    }.accessibilityElement(children: .contain)
      .accessibilityAdjustableAction { direction in move(direction == .increment ? 1 : -1) }
  }

  private var tankInspector: some View {
    WorkbenchInspector(eyebrow: "Aquarium", title: "Tank") {
      StudioSection(title: "Setup") {
        habitatRow(
          "Room", \.room,
          [
            (.automatic, "Saved room"), (.studio, "Studio"), (.afterDark, "After dark"),
            (.concrete, "Concrete"),
          ])
        habitatRow(
          "Tank", \.shape, [(.rectangle, "Rectangle"), (.square, "Square"), (.shallow, "Shallow")])
        habitatRow(
          "Size", \.size, [(.room, "In the room"), (.fit, "Fit to screen"), (.close, "Close crop")])
        habitatRow(
          "Scene", \.scene,
          [
            (.saved, "My layout"), (.cove, "Pirate’s Cove"), (.brutalist, "Brutalist"),
            (.dutch, "Dutch garden"), (.moss, "Moss jungle"), (.stone, "Stone garden"),
            (.driftwood, "Driftwood"),
          ])
      }
      StudioSection(title: "View") {
        tankPicker.pickerStyle(.menu)
        tankCaption.font(DesignFont.sans(DesignFont.caption)).foregroundStyle(DesignPalette.ink2)
        tankLighting
      }
      if previewDisplays.count > 1 {
        StudioSection(title: "Displays") {
          secondaryPicker
          Text("Displays share animals. Select a display to change its setup.").font(.caption)
          if model.configuration.creative.aquarium.secondaryHabitat != nil {
            Button("Match main setup") { model.updateAquarium { $0.secondaryHabitat = nil } }
          }
        }
      }
      Button("Manage Tank", systemImage: "fish") { navigation.destination = .aquarium }
        .buttonStyle(.designSecondary).accessibilityIdentifier("manage-tank")
      if model.hasDraft(.pattern(.aquarium)) { Button("Discard Draft") { model.discard() } }
    }
  }

  private var sceneInspector: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        HStack {
          Text("Customize").font(DesignFont.display(24))
          Spacer()
          if model.hasDraft(model.configuration.saver) {
            Button("Discard Draft") { model.discard() }.buttonStyle(.plain).foregroundStyle(
              DesignPalette.accentMark)
          }
        }
        if cameraSourceSelected {
          StudioSection(title: "Treatment") {
            cameraStylePicker.pickerStyle(.menu)
            Toggle(
              "Mirror",
              isOn: Binding(
                get: { model.configuration.camera.isMirrored },
                set: { model.updateCameraMirroring($0) }))
            Text("Live Preview uses your camera. Pausing affects only this window.").font(.caption)
          }
          paletteSelector
          expandedCameraSettings
        } else if model.configuration.creative.pattern == .pixelMaterials {
          expandedPixelMaterialsSettings
          Button("Reset Pixel Materials") { model.resetPixelMaterials() }
        } else {
          let pattern = model.configuration.creative.pattern
          if pattern == .demoScroller || pattern == .autoCycle { expandedPatternSpecificControl }
          if pattern == .autoCycle {
            StudioCyclePatterns(
              chosen: model.configuration.creative.settings.autoCyclePatterns,
              onChange: { model.updateCreativeAutoCyclePattern($0, included: $1) },
              onIncludeAll: { model.includeAllAutoCyclePatterns() })
          }
          paletteSelector
          expandedProceduralSettings
          Button("Reset Motion") { model.resetCreativeSettings() }
        }
      }.padding(20)
    }
  }

  private func cameraSelectionMenu(includesUtilities: Bool) -> some View {
    Menu {
      Section("Camera") {
        Button {
          model.updateCameraSelection(.automatic)
          cameraClient.refreshCameraDeviceInventory()
        } label: {
          cameraMenuLabel(
            title: "Automatic",
            selected: model.configuration.camera.selection == .automatic
          )
        }

        ForEach(connectedCameraDevices) { device in
          Button {
            guard
              let selection = IdleScreenCameraSelection.deviceIfValid(
                uniqueID: device.deviceIdentifier
              )
            else { return }
            model.updateCameraSelection(selection)
            cameraClient.refreshCameraDeviceInventory()
          } label: {
            cameraMenuLabel(
              title: device.displayName,
              selected: model.configuration.camera.selection.deviceIdentifier
                == device.deviceIdentifier
            )
          }
        }
      }

      if model.configuration.camera.selection == .automatic {
        Section("Preferred") {
          Button {
            model.updatePreferredCamera(nil)
            cameraClient.refreshCameraDeviceInventory()
          } label: {
            cameraMenuLabel(
              title: "No preference",
              selected: model.configuration.camera.preferredDeviceIdentifier == nil,
              preferred: true
            )
          }

          ForEach(connectedCameraDevices) { device in
            Button {
              model.updatePreferredCamera(device.deviceIdentifier)
              cameraClient.refreshCameraDeviceInventory()
            } label: {
              cameraMenuLabel(
                title: device.displayName,
                selected: model.configuration.camera.preferredDeviceIdentifier
                  == device.deviceIdentifier,
                preferred: true
              )
            }
          }
        }
      }

      if includesUtilities {
        Divider()

        Button("Camera setup…") {
          navigation.settings(.diagnostics)
        }
      }
    } label: {
      HStack(spacing: 6) {
        Image(
          systemName: model.configuration.camera.preferredDeviceIdentifier == nil
            ? "camera.fill" : "star.fill"
        )
        .foregroundStyle(
          model.configuration.camera.preferredDeviceIdentifier == nil
            ? DesignPalette.ink2 : DesignPalette.accentMark
        )
        .accessibilityHidden(true)
        Text(selectedCameraLabel)
          .lineLimit(1)
          .truncationMode(.tail)
          .frame(
            maxWidth: includesUtilities ? 116 : 150,
            alignment: .trailing
          )
      }
      .font(DesignFont.sans(DesignFont.detail, .semibold))
      .foregroundStyle(DesignPalette.ink)
    }
    .menuStyle(.borderlessButton)
    .accessibilityHint(
      model.configuration.camera.preferredDeviceIdentifier == nil
        ? "Camera source" : "Camera source, a preferred camera is set")
  }

  private func cameraMenuLabel(
    title: String,
    selected: Bool,
    preferred: Bool = false
  ) -> some View {
    Label(
      title,
      systemImage: selected
        ? (preferred ? "star.fill" : "checkmark")
        : (preferred ? "star" : "circle")
    )
  }

  private var paletteSelector: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("Palette").font(DesignFont.sans(12, .medium))
        Spacer()
        Text(model.configuration.appearance.palette)
          .font(DesignFont.sans(DesignFont.caption)).foregroundStyle(DesignPalette.ink2)
      }
      HStack(spacing: 8) {
        ForEach(["Cobalt", "Ember", "Phosphor", "Ivory", "Blueprint", "Signal"], id: \.self) {
          palette in
          Button {
            model.updatePalette(palette)
          } label: {
            Circle().fill(palettePair(for: palette).b)
              .frame(width: 22, height: 22)
              .overlay {
                if model.configuration.appearance.palette == palette {
                  Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                    .foregroundStyle(palettePair(for: palette).a)
                }
              }
              .padding(3)
              .overlay {
                Circle().strokeBorder(
                  model.configuration.appearance.palette == palette
                    ? DesignPalette.accentMark : DesignPalette.hair,
                  lineWidth: model.configuration.appearance.palette == palette ? 2 : 1)
              }
          }
          .buttonStyle(.plain)
          .accessibilityLabel(palette + " palette")
          .accessibilityAddTraits(
            model.configuration.appearance.palette == palette ? .isSelected : [])
        }
      }
      if cameraSourceSelected {
        Button("Camera Color") { model.updatePalette("Camera Color") }
          .buttonStyle(.designSecondary)
          .disabled(!model.canSelectPalette("Camera Color"))
      }
    }
  }

  private var expandedCameraSettings: some View {
    VStack(alignment: .leading, spacing: 12) {
      VStack(alignment: .leading, spacing: 22) {
        StudioSection(title: "Input") {
          StudioField(title: "Source") {
            cameraSelectionMenu(includesUtilities: false)
              .accessibilityLabel("Source")
              .accessibilityValue(selectedCameraLabel)
          }

          if model.configuration.camera.selection == .automatic {
            StudioField(title: "Preferred") {
              Text(preferredCameraLabel)
                .font(DesignFont.sans(DesignFont.caption))
                .lineLimit(1)
                .foregroundStyle(DesignPalette.ink2)
                .accessibilityLabel("Preferred")
                .accessibilityValue(preferredCameraLabel)
            }
          }

          Button {
            navigation.settings(.diagnostics)
          } label: {
            Label("Camera Diagnostics…", systemImage: "gearshape")
          }
          .buttonStyle(.designSecondary)
        }

        StudioSection(title: "When the camera is unavailable") {
          fallbackPicker
          Text(
            "The saver uses this fallback until live frames return. Device changes take effect when applied."
          )
          .font(DesignFont.sans(DesignFont.caption)).foregroundStyle(DesignPalette.ink2)
        }
        appearanceSection
      }

      expandedSettingsFooter(showsQuality: false)
    }
  }

  private var expandedProceduralSettings: some View {
    VStack(alignment: .leading, spacing: 12) {
      VStack(alignment: .leading, spacing: 22) {
        StudioSection(title: "Motion") {
          StudioSlider(
            title: "Speed",
            value: Binding(
              get: { model.configuration.creative.settings.speed },
              set: { model.updateCreativeSpeed($0) }
            ),
            range: IdleScreenCreativeSettings
              .minimumSpeed...IdleScreenCreativeSettings.maximumSpeed,
            valueText: model.configuration.creative.settings.speed.formatted(
              .number.precision(.fractionLength(1))
            ) + "×",
            step: 0.1
          )

          if expandedScaleControlApplies {
            StudioSlider(
              title: "Scale",
              value: Binding(
                get: { model.configuration.creative.settings.scale },
                set: { model.updateCreativeScale($0) }
              ),
              range: IdleScreenCreativeSettings
                .minimumScale...IdleScreenCreativeSettings.maximumScale,
              valueText: model.configuration.creative.settings.scale.formatted(
                .number.precision(.fractionLength(2))
              ) + "×",
              step: 0.05
            )
          }

          if model.configuration.creative.pattern != .demoScroller {
            Picker(
              "Framing",
              selection: Binding(
                get: { model.configuration.creative.framing },
                set: { model.updateCreativeFraming($0) }
              )
            ) {
              ForEach(IdleScreenSceneFraming.allCases) { framing in
                Text(framing.displayName).tag(framing)
              }
            }
            .pickerStyle(.segmented)
          }
        }

        appearanceSection
      }

      DisclosureGroup("Pattern") {
        VStack(alignment: .leading, spacing: 12) {
          if expandedIntensityControlApplies {
            StudioSlider(
              title: "Intensity",
              value: Binding(
                get: { model.configuration.creative.settings.intensity },
                set: { model.updateCreativeIntensity($0) }
              ),
              range: 0...1,
              valueText: percentage(
                model.configuration.creative.settings.intensity
              ),
              step: 0.01
            )
          }

          if expandedTrailingControlApplies {
            StudioSlider(
              title: "Trailing",
              value: Binding(
                get: { model.configuration.creative.settings.trailing },
                set: { model.updateCreativeTrailing($0) }
              ),
              range: 0...1,
              valueText: percentage(
                model.configuration.creative.settings.trailing
              ),
              step: 0.01
            )
          }

          if ![.autoCycle, .demoScroller].contains(model.configuration.creative.pattern) {
            expandedPatternSpecificControl
          }

        }
      }
      .font(DesignFont.sans(DesignFont.caption))

      expandedSettingsFooter(showsQuality: expandedQualityControlApplies)
    }
  }

  private var expandedPixelMaterialsSettings: some View {
    VStack(alignment: .leading, spacing: 12) {
      VStack(alignment: .leading, spacing: 22) {
        StudioSection(title: "Material", minHeight: 0) {
          DesignSegmented(
            title: "Material",
            selection: Binding(
              get: { model.configuration.materials.material },
              set: { model.updatePixelMaterial($0) }
            ),
            choices: IdleScreenPixelMaterial.allCases.map { DesignChoice($0.label, $0) }
          )

          StudioField(title: "Palette") {
            DesignPopup(
              title: "Palette",
              selection: Binding(
                get: { model.configuration.materials.palette },
                set: { palette in
                  model.updatePixelMaterials { $0.palette = palette }
                }
              ),
              choices: IdleScreenPixelMaterialsPalette.allCases.map { DesignChoice($0.label, $0) }
            )
          }
        }

        StudioSection(title: "Terrain", minHeight: 0) {
          StudioField(title: "Terrain") {
            DesignPopup(
              title: "Terrain",
              selection: Binding(
                get: { model.configuration.materials.terrainFamily },
                set: { terrain in
                  model.updatePixelMaterials {
                    $0.terrainFamily = terrain
                  }
                }
              ),
              choices: IdleScreenPixelTerrainFamily.allCases.map { DesignChoice($0.label, $0) }
            )
          }

          Button("Try Another Layout") {
            model.updatePixelMaterials { settings in
              settings.seed =
                settings.seed
                &* 6_364_136_223_846_793_005 &+ 1
            }
          }
          .buttonStyle(.designSecondary)
          .accessibilityHint("Generates a new deterministic seed")
        }
      }

      StudioDisclosure(title: "Advanced", isExpanded: $isPixelAdvancedExpanded) {
        VStack {
          VStack(alignment: .leading, spacing: 22) {
            VStack(spacing: 12) {
              StudioField(title: "Seed") {

                Text(model.configuration.materials.seed.formatted())
                  .font(DesignFont.sans(DesignFont.caption).monospacedDigit())
                  .foregroundStyle(DesignPalette.ink2)
                  .lineLimit(1)
                  .accessibilityLabel("Seed")
                  .accessibilityValue(model.configuration.materials.seed.formatted())
              }
              StudioSection(title: "Watershed", minHeight: 0) {
                materialStepper(
                  "Basin count",
                  value: Binding(
                    get: { model.configuration.materials.basinCount },
                    set: { value in
                      model.updatePixelMaterials { $0.basinCount = value }
                    }
                  ),
                  range: 2...8
                )
                materialStepper(
                  "Basin depth",
                  value: Binding(
                    get: { model.configuration.materials.basinDepth },
                    set: { value in
                      model.updatePixelMaterials { $0.basinDepth = value }
                    }
                  ),
                  range: 3...24
                )
                materialStepper(
                  "Minimum basin capacity",
                  value: Binding(
                    get: {
                      model.configuration.materials
                        .minimumBasinCapacity
                    },
                    set: { value in
                      model.updatePixelMaterials {
                        $0.minimumBasinCapacity = value
                      }
                    }
                  ),
                  range: 8...4096
                )
                materialSlider(
                  "Channel connectivity",
                  value: Binding(
                    get: {
                      model.configuration.materials
                        .channelConnectivity
                    },
                    set: { value in
                      model.updatePixelMaterials {
                        $0.channelConnectivity = value
                      }
                    }
                  )
                )
                materialStepper(
                  "Channel width",
                  value: Binding(
                    get: { model.configuration.materials.channelWidth },
                    set: { value in
                      model.updatePixelMaterials { $0.channelWidth = value }
                    }
                  ),
                  range: 1...6
                )
                materialSlider(
                  "Rock ratio",
                  value: Binding(
                    get: { model.configuration.materials.rockRatio },
                    set: { value in
                      model.updatePixelMaterials { $0.rockRatio = value }
                    }
                  )
                )
                materialSlider(
                  "Soil ratio",
                  value: Binding(
                    get: { model.configuration.materials.soilRatio },
                    set: { value in
                      model.updatePixelMaterials { $0.soilRatio = value }
                    }
                  )
                )
              }
              StudioSection(title: "Emitters", minHeight: 0) {
                materialStepper(
                  "Emitter count",
                  value: Binding(
                    get: { model.configuration.materials.emitterCount },
                    set: { value in
                      model.updatePixelMaterials { $0.emitterCount = value }
                    }
                  ),
                  range: 1...4
                )
                materialSlider(
                  "Emitter position",
                  value: Binding(
                    get: {
                      model.configuration.materials.emitterPosition
                    },
                    set: { value in
                      model.updatePixelMaterials {
                        $0.emitterPosition = value
                      }
                    }
                  )
                )
                materialStepper(
                  "Emitter width",
                  value: Binding(
                    get: { model.configuration.materials.emitterWidth },
                    set: { value in
                      model.updatePixelMaterials { $0.emitterWidth = value }
                    }
                  ),
                  range: 1...8
                )
                materialStepper(
                  "Emitter rate",
                  value: Binding(
                    get: { model.configuration.materials.emitterRate },
                    set: { value in
                      model.updatePixelMaterials { $0.emitterRate = value }
                    }
                  ),
                  range: 1...8
                )
              }
            }
            VStack(spacing: 12) {
              StudioSection(title: "Flow", minHeight: 0) {
                materialSlider(
                  "Cell scale",
                  value: Binding(
                    get: { model.configuration.materials.cellScale },
                    set: { value in
                      model.updatePixelMaterials { $0.cellScale = value }
                    }
                  ),
                  range: 0.25...4,
                  step: 0.25
                )
                materialSlider(
                  "Gravity",
                  value: Binding(
                    get: { model.configuration.materials.gravity },
                    set: { value in
                      model.updatePixelMaterials { $0.gravity = value }
                    }
                  )
                )
                materialSlider(
                  "Lateral flow",
                  value: Binding(
                    get: { model.configuration.materials.waterLateralFlow },
                    set: { value in
                      model.updatePixelMaterials { $0.waterLateralFlow = value }
                    }
                  )
                )
                materialSlider(
                  "Equalization",
                  value: Binding(
                    get: { model.configuration.materials.waterEqualization },
                    set: { value in
                      model.updatePixelMaterials { $0.waterEqualization = value }
                    }
                  )
                )
                materialSlider(
                  "Water pressure",
                  value: Binding(
                    get: {
                      model.configuration.materials.waterPressure
                    },
                    set: { value in
                      model.updatePixelMaterials {
                        $0.waterPressure = value
                      }
                    }
                  )
                )
                materialSlider(
                  "Spill rate",
                  value: Binding(
                    get: { model.configuration.materials.spillRate },
                    set: { value in
                      model.updatePixelMaterials { $0.spillRate = value }
                    }
                  )
                )
                materialSlider(
                  "Drain rate",
                  value: Binding(
                    get: { model.configuration.materials.drainRate },
                    set: { value in
                      model.updatePixelMaterials { $0.drainRate = value }
                    }
                  )
                )
                materialSlider(
                  "Evaporation rate",
                  value: Binding(
                    get: {
                      model.configuration.materials.evaporationRate
                    },
                    set: { value in
                      model.updatePixelMaterials {
                        $0.evaporationRate = value
                      }
                    }
                  )
                )
                materialSlider(
                  "Obstacle density",
                  value: Binding(
                    get: {
                      model.configuration.materials.obstacleDensity
                    },
                    set: { value in
                      model.updatePixelMaterials {
                        $0.obstacleDensity = value
                      }
                    }
                  )
                )
                materialSlider(
                  "Persistence",
                  value: Binding(
                    get: { model.configuration.materials.persistence },
                    set: { value in
                      model.updatePixelMaterials {
                        $0.persistence = value
                      }
                    }
                  )
                )
              }
              StudioSection(title: "Phases", minHeight: 0) {
                materialSlider(
                  "Quiet duration",
                  value: Binding(
                    get: {
                      model.configuration.materials.phaseDurations
                        .quiet
                    },
                    set: { value in
                      model.updatePixelMaterials {
                        $0.phaseDurations.quiet = value
                      }
                    }
                  ),
                  range: 0.25...60,
                  step: 0.25,
                  suffix: "s"
                )
                materialSlider(
                  "Fill duration",
                  value: Binding(
                    get: {
                      model.configuration.materials.phaseDurations
                        .filling
                    },
                    set: { value in
                      model.updatePixelMaterials {
                        $0.phaseDurations.filling = value
                      }
                    }
                  ),
                  range: 0.25...300,
                  step: 0.25,
                  suffix: "s"
                )
                materialSlider(
                  "Settled duration",
                  value: Binding(
                    get: {
                      model.configuration.materials.phaseDurations
                        .settled
                    },
                    set: { value in
                      model.updatePixelMaterials {
                        $0.phaseDurations.settled = value
                      }
                    }
                  ),
                  range: 0.25...300,
                  step: 0.25,
                  suffix: "s"
                )
                materialSlider(
                  "Drain duration",
                  value: Binding(
                    get: {
                      model.configuration.materials.phaseDurations
                        .draining
                    },
                    set: { value in
                      model.updatePixelMaterials {
                        $0.phaseDurations.draining = value
                      }
                    }
                  ),
                  range: 0.25...300,
                  step: 0.25,
                  suffix: "s"
                )
                materialSlider(
                  "Regeneration",
                  value: Binding(
                    get: { model.configuration.materials.regenerationCadence },
                    set: { value in
                      model.updatePixelMaterials {
                        $0.regenerationCadence = value
                      }
                    }
                  ),
                  range: 5...120,
                  step: 1,
                  suffix: "s"
                )
              }
            }
          }
        }

      }

      expandedSettingsFooter(showsQuality: true)
    }
  }

  private func materialStepper(
    _ title: String,
    value: Binding<Int>,
    range: ClosedRange<Int>
  ) -> some View {
    Stepper(
      value: value,
      in: range
    ) {
      LabeledContent(title, value: value.wrappedValue.formatted())
    }
    .font(DesignFont.sans(DesignFont.caption, .medium))
    .foregroundStyle(DesignPalette.ink)
    .accessibilityLabel(title)
    .accessibilityValue(value.wrappedValue.formatted())
  }

  private func materialSlider(
    _ title: String,
    value: Binding<Double>,
    range: ClosedRange<Double> = 0...1,
    step: Double = 0.01,
    suffix: String = ""
  ) -> some View {
    StudioSlider(
      title: title,
      value: value,
      range: range,
      valueText: value.wrappedValue.formatted(
        .number.precision(.fractionLength(step < 0.1 ? 2 : 1))
      ) + suffix,
      step: step
    )
  }

  @ViewBuilder
  private func expandedSettingsFooter(showsQuality: Bool) -> some View {
    if showsQuality {
      DisclosureGroup("Rendering") {
        Picker("Quality", selection: expandedQualityBinding) {
          ForEach(ExpandedStudioQuality.allCases) { quality in Text(quality.title).tag(quality) }
        }
        .padding(.top, 8)
      }
      .font(DesignFont.sans(DesignFont.caption))
      .foregroundStyle(DesignPalette.ink2)
    }
  }

  private var expandedQualityBinding: Binding<ExpandedStudioQuality> {
    Binding(
      get: {
        ExpandedStudioQuality.nearest(
          to: model.configuration.creative.settings.qualityLevel
        )
      },
      set: { model.updateCreativeQualityLevel($0.rawValue) }
    )
  }

  @ViewBuilder
  private var expandedPatternSpecificControl: some View {
    switch model.configuration.creative.pattern {
    case .autoCycle:
      StudioSlider(
        title: "Every",
        value: Binding(
          get: { model.configuration.creative.settings.autoCycleInterval },
          set: { model.updateCreativeAutoCycleInterval($0) }
        ),
        range: 1...120,
        valueText: model.configuration.creative.settings.autoCycleInterval.formatted(
          .number.precision(.fractionLength(0))
        ) + "s",
        step: 1
      )
    case .matrixRain:
      StudioSlider(
        title: "Trail length",
        value: Binding(
          get: { model.configuration.creative.settings.matrixTrailLength },
          set: { model.updateCreativeMatrixTrailLength($0) }
        ),
        range: 0...1,
        valueText: percentage(
          model.configuration.creative.settings.matrixTrailLength
        ),
        step: 0.01
      )
    case .rainbowCycle:
      StudioSlider(
        title: "Amplitude",
        value: Binding(
          get: { model.configuration.creative.settings.rainbowAmplitude },
          set: { model.updateCreativeRainbowAmplitude($0) }
        ),
        range: 0...1,
        valueText: percentage(
          model.configuration.creative.settings.rainbowAmplitude
        ),
        step: 0.01
      )
    case .fireEffect:
      StudioSlider(
        title: "Decay",
        value: Binding(
          get: { model.configuration.creative.settings.fireDecay },
          set: { model.updateCreativeFireDecay($0) }
        ),
        range: 0...1,
        valueText: percentage(model.configuration.creative.settings.fireDecay),
        step: 0.01
      )
    case .demoScroller:
      StudioScrollerPhraseField(
        phrase: model.configuration.creative.settings.scrollerPhrase,
        onChange: { model.updateCreativeScrollerPhrase($0) }
      )
    default:
      EmptyView()
    }
  }

  private var expandedScaleControlApplies: Bool {
    switch model.configuration.creative.pattern {
    case .matrixRain, .staticNoise: false
    default: true
    }
  }

  private var expandedIntensityControlApplies: Bool {
    model.configuration.creative.pattern != .dvdBounce
  }

  private var expandedTrailingControlApplies: Bool {
    model.configuration.creative.pattern != .matrixRain
  }

  private var expandedQualityControlApplies: Bool {
    model.configuration.creative.pattern != .dvdBounce
  }

  private var appearanceSection: some View {
    StudioSection(title: "Appearance") {
      StudioSlider(
        title: "Size",
        value: Binding(
          get: { model.configuration.appearance.glyphScale },
          set: { model.updateGlyphScale($0) }
        ),
        range: 0...1,
        valueText: percentage(model.configuration.appearance.glyphScale),
        step: 0.01
      )
      StudioSlider(
        title: "Contrast",
        value: Binding(
          get: { model.configuration.appearance.contrast },
          set: { model.updateContrast($0) }
        ),
        range: 0...1,
        valueText: percentage(model.configuration.appearance.contrast),
        step: 0.01
      )
    }
  }

  private func percentage(_ value: Double) -> String {
    (value * 100).formatted(.number.precision(.fractionLength(0))) + "%"
  }

  private var connectedCameraDevices: [IdleScreenCompanionCameraDevice] {
    guard case .live(let snapshot) = cameraClient.cameraDeviceState else {
      return []
    }
    return snapshot.connectedDevices
  }

  private var selectedCameraLabel: String {
    switch model.configuration.camera.selection {
    case .automatic:
      if let preferredIdentifier = model.configuration.camera.preferredDeviceIdentifier,
        let device = connectedCameraDevices.first(where: {
          $0.deviceIdentifier == preferredIdentifier
        })
      {
        return device.displayName
      }
      return "Automatic"
    case .device(let uniqueID):
      return connectedCameraDevices.first(where: {
        $0.deviceIdentifier == uniqueID
      })?.displayName ?? "Selected camera"
    }
  }

  private var preferredCameraLabel: String {
    guard let identifier = model.configuration.camera.preferredDeviceIdentifier else {
      return "None"
    }
    return connectedCameraDevices.first(where: {
      $0.deviceIdentifier == identifier
    })?.displayName ?? "Unavailable camera"
  }

  private var selectedSaverName: String {
    cameraSourceSelected
      ? "Camera"
      : model.configuration.creative.pattern.displayName
  }

  private func beginSavingLook() {
    if cameraSourceSelected {
      lookNameDraft = "Camera · " + model.configuration.creative.cameraStyle.rawValue.capitalized
    } else if aquariumSelected {
      lookNameDraft = "Aquarium · " + tankViewBinding.wrappedValue.rawValue.capitalized
    } else {
      lookNameDraft = "\(selectedSaverName) Look"
    }
    isSaveLookPresented = true
  }

  private func palettePair(for palette: String) -> (a: Color, b: Color) {
    switch palette.lowercased() {
    case "cobalt":
      (
        Color(red: 0.016, green: 0.02, blue: 0.035),
        Color(red: 0.231, green: 0.424, blue: 0.941)
      )
    case "phosphor":
      (
        Color(red: 0.01, green: 0.04, blue: 0.01),
        Color(red: 0.28, green: 1.00, blue: 0.38)
      )
    case "ivory":
      (
        Color(red: 0.04, green: 0.035, blue: 0.025),
        Color(red: 1.00, green: 0.94, blue: 0.78)
      )
    case "blueprint":
      (
        Color(red: 0.01, green: 0.04, blue: 0.12),
        Color(red: 0.35, green: 0.78, blue: 1.00)
      )
    case "signal":
      (
        Color(red: 0.06, green: 0.01, blue: 0.01),
        Color(red: 1.00, green: 0.22, blue: 0.14)
      )
    case "camera color":
      (
        Color(red: 0.12, green: 0.65, blue: 1.00),
        Color(red: 1.00, green: 0.28, blue: 0.18)
      )
    default:
      (
        Color(red: 0.17, green: 0.09, blue: 0.03),
        Color(red: 1.00, green: 0.71, blue: 0.36)
      )
    }
  }

}

private enum ExpandedStudioQuality: Double, CaseIterable, Identifiable {
  case efficient = 0.4
  case balanced = 0.7
  case detailed = 1

  var id: Double { rawValue }

  var title: String {
    switch self {
    case .efficient: "Efficient"
    case .balanced: "Balanced"
    case .detailed: "Detailed"
    }
  }

  static func nearest(to value: Double) -> Self {
    allCases.min {
      abs($0.rawValue - value) < abs($1.rawValue - value)
    } ?? .balanced
  }
}

enum IdleScreenMetalPreviewState: Equatable, Sendable {
  case initializing
  case live
  case failed(String)
}

@MainActor
@Observable
private final class IdleScreenMetalPreviewStatus {
  var state: IdleScreenMetalPreviewState = .initializing

  func publish(_ newState: IdleScreenMetalPreviewState) {
    Task { @MainActor [weak self] in
      guard let self, self.state != newState else { return }
      self.state = newState
    }
  }
}

/// SwiftUI host for the shared production renderer. Initialization is explicit:
/// a failed Metal renderer is replaced by an honest in-view error instead of a
/// silent black surface in either Studio or Visuals.
@MainActor
struct IdleScreenMetalPreview: View {
  let configuration: IdleScreenRendererConfiguration
  let mode: IdleScreenRendererMode
  let cameraFrame: IdleScreenRendererCameraFrame?
  let cameraFrameRelay: IdleScreenRendererCameraFrameRelay?
  let elapsedTime: TimeInterval?
  private let pointerLocationDidChange: ((CGPoint?) -> Void)?
  private let reportedState: Binding<IdleScreenMetalPreviewState>?
  @State private var status = IdleScreenMetalPreviewStatus()

  init(
    configuration: IdleScreenRendererConfiguration,
    mode: IdleScreenRendererMode,
    cameraFrame: IdleScreenRendererCameraFrame?,
    cameraFrameRelay: IdleScreenRendererCameraFrameRelay? = nil,
    elapsedTime: TimeInterval? = nil,
    pointerLocationDidChange: ((CGPoint?) -> Void)? = nil,
    state: Binding<IdleScreenMetalPreviewState>? = nil
  ) {
    self.configuration = configuration
    self.mode = mode
    self.cameraFrame = cameraFrame
    self.cameraFrameRelay = cameraFrameRelay
    self.elapsedTime = elapsedTime
    self.pointerLocationDidChange = pointerLocationDidChange
    reportedState = state
  }

  var body: some View {
    ZStack {
      IdleScreenMetalViewHost(
        configuration: configuration,
        mode: mode,
        cameraFrame: cameraFrame,
        cameraFrameRelay: cameraFrameRelay,
        elapsedTime: elapsedTime,
        pointerLocationDidChange: pointerLocationDidChange,
        status: status
      )

      switch status.state {
      case .initializing:
        IdleScreenRendererStatusView(
          title: "Starting renderer…",
          message: nil,
          systemImage: "hourglass"
        )
      case .live:
        EmptyView()
      case .failed:
        IdleScreenRendererStatusView(
          title: "Metal preview unavailable",
          message: IdleScreenRendererStatusView.failedMessage,
          systemImage: "exclamationmark.triangle.fill"
        )
      }
    }
    .onAppear {
      reportedState?.wrappedValue = status.state
    }
    .onChange(of: status.state) { _, state in
      reportedState?.wrappedValue = state
    }
  }

}

/// What the preview shows while the renderer is starting or after it failed. The ground is dark in both appearances, so the
/// inks on it resolve dark too.
struct IdleScreenRendererStatusView: View {
  static let failedMessage = "Quit IdleScreen and open it again."

  let title: String
  let message: String?
  let systemImage: String

  var body: some View {
    VStack(spacing: 9) {
      Image(systemName: systemImage)
        .font(.title2)
        .foregroundStyle(DesignPalette.ink2)
        .accessibilityHidden(true)
      Text(title)
        .font(DesignFont.sans(DesignFont.body, .semibold))
        .foregroundStyle(DesignPalette.ink)
      if let message {
        Text(message)
          .font(DesignFont.sans(DesignFont.caption))
          .foregroundStyle(DesignPalette.ink2)
          .multilineTextAlignment(.center)
          .lineLimit(3)
      }
    }
    .padding(20)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(DesignPalette.previewGround)
    .environment(\.colorScheme, .dark)
    .accessibilityElement(children: .combine)
  }
}

/// AppKit lifecycle adapter for the shared renderer. State publication is
/// deferred to the main actor so SwiftUI is never mutated during view creation.
@MainActor
private struct IdleScreenMetalViewHost: NSViewRepresentable {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let configuration: IdleScreenRendererConfiguration
  let mode: IdleScreenRendererMode
  let cameraFrame: IdleScreenRendererCameraFrame?
  let cameraFrameRelay: IdleScreenRendererCameraFrameRelay?
  let elapsedTime: TimeInterval?
  let pointerLocationDidChange: ((CGPoint?) -> Void)?
  let status: IdleScreenMetalPreviewStatus

  private var presentedConfiguration: IdleScreenRendererConfiguration {
    var value = configuration
    if configuration.patternRawValue == "aquarium" {
      value.reduceMotion = value.reduceMotion || reduceMotion
    }
    return value
  }

  private var staticAquarium: Bool {
    configuration.patternRawValue == "aquarium" && mode != .camera
      && presentedConfiguration.reduceMotion
  }

  @MainActor
  final class Coordinator {
    var renderer: IdleScreenRenderer?
    var cameraFrameRelay: IdleScreenRendererCameraFrameRelay?
    var cameraFrameSubscription: IdleScreenRendererCameraFrameRelay.Subscription?

    func subscribe(
      renderer: IdleScreenRenderer,
      to relay: IdleScreenRendererCameraFrameRelay?
    ) {
      if cameraFrameRelay === relay { return }
      unsubscribe()
      cameraFrameRelay = relay
      cameraFrameSubscription = relay?.subscribe { [weak renderer] frame in
        guard let renderer else { return }
        if let frame {
          renderer.submit(cameraFrame: frame)
        } else {
          renderer.clearCameraFrame()
        }
      }
    }

    func unsubscribe() {
      if let cameraFrameSubscription {
        cameraFrameRelay?.unsubscribe(cameraFrameSubscription)
      }
      cameraFrameSubscription = nil
      cameraFrameRelay = nil
    }
  }

  func makeCoordinator() -> Coordinator {
    Coordinator()
  }

  func makeNSView(context: Context) -> IdleScreenTrackedMetalView {
    let metalView = IdleScreenTrackedMetalView(frame: .zero)
    metalView.autoresizingMask = [.width, .height]
    metalView.pointerLocationDidChange = pointerLocationDidChange
    status.publish(.initializing)
    do {
      let renderer = try IdleScreenRenderer(
        metalView: metalView,
        configuration: presentedConfiguration,
        mode: mode,
        automaticallyDraws: elapsedTime == nil && !staticAquarium
      )
      metalView.enableSetNeedsDisplay = staticAquarium
      if staticAquarium { metalView.needsDisplay = true }
      context.coordinator.renderer = renderer
      context.coordinator.subscribe(
        renderer: renderer,
        to: cameraFrameRelay
      )
      if cameraFrameRelay == nil, let cameraFrame {
        renderer.submit(cameraFrame: cameraFrame)
      }
      if let elapsedTime {
        renderer.draw(at: elapsedTime)
      }
      status.publish(.live)
    } catch {
      context.coordinator.renderer = nil
      metalView.isPaused = true
      previewLogger.error(
        "Renderer failed to start: \(error.localizedDescription, privacy: .public)")
      status.publish(.failed(error.localizedDescription))
    }
    return metalView
  }

  func updateNSView(
    _ metalView: IdleScreenTrackedMetalView,
    context: Context
  ) {
    metalView.pointerLocationDidChange = pointerLocationDidChange
    metalView.isPaused = elapsedTime != nil || staticAquarium
    metalView.enableSetNeedsDisplay = staticAquarium
    if staticAquarium { metalView.needsDisplay = true }
    guard let renderer = context.coordinator.renderer else { return }
    renderer.update(configuration: presentedConfiguration)
    renderer.update(mode: mode)
    context.coordinator.subscribe(
      renderer: renderer,
      to: cameraFrameRelay
    )
    if cameraFrameRelay == nil {
      if let cameraFrame {
        renderer.submit(cameraFrame: cameraFrame)
      } else {
        renderer.clearCameraFrame()
      }
    }
    if let elapsedTime {
      renderer.draw(at: elapsedTime)
    }
  }

  static func dismantleNSView(
    _ metalView: IdleScreenTrackedMetalView,
    coordinator: Coordinator
  ) {
    metalView.pointerLocationDidChange = nil
    coordinator.unsubscribe()
    coordinator.renderer?.shutdown()
    coordinator.renderer = nil
  }
}

/// AppKit owns pointer tracking for the Metal surface. SwiftUI hover gestures
/// are not reliably delivered through an `NSViewRepresentable`-backed MTKView,
/// while an NSTrackingArea follows the native view's real visible bounds.
@MainActor
private final class IdleScreenTrackedMetalView: MTKView {
  var pointerLocationDidChange: ((CGPoint?) -> Void)?
  private var pointerTrackingArea: NSTrackingArea?

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    window?.acceptsMouseMovedEvents = true
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let pointerTrackingArea {
      removeTrackingArea(pointerTrackingArea)
    }
    let trackingArea = NSTrackingArea(
      rect: .zero,
      options: [
        .activeInKeyWindow,
        .inVisibleRect,
        .mouseEnteredAndExited,
        .mouseMoved,
      ],
      owner: self,
      userInfo: nil
    )
    addTrackingArea(trackingArea)
    pointerTrackingArea = trackingArea
  }

  override func mouseEntered(with event: NSEvent) {
    publishPointerLocation(from: event)
  }

  override func mouseMoved(with event: NSEvent) {
    publishPointerLocation(from: event)
  }

  override func mouseDragged(with event: NSEvent) {
    publishPointerLocation(from: event)
  }

  override func rightMouseDragged(with event: NSEvent) {
    publishPointerLocation(from: event)
  }

  override func otherMouseDragged(with event: NSEvent) {
    publishPointerLocation(from: event)
  }

  override func mouseExited(with event: NSEvent) {
    pointerLocationDidChange?(nil)
  }

  private func publishPointerLocation(from event: NSEvent) {
    let point = convert(event.locationInWindow, from: nil)
    guard bounds.contains(point) else {
      pointerLocationDidChange?(nil)
      return
    }
    pointerLocationDidChange?(
      CGPoint(
        x: point.x - bounds.minX,
        y: bounds.maxY - point.y
      ))
  }
}

/// A bounded cell renderer for the pointer's local canvas region.
///
/// The original loupe embedded a second canvas-sized `MTKView` and clipped all
/// but this circle. That doubled the full glyph-grid rebuild and allocated a
/// second full-window drawable chain. This path evaluates and draws only the
/// cells that can actually appear inside the lens.
@MainActor
private struct IdleScreenLoupeView: View {
  private static let magnification: CGFloat = 2.25

  let configuration: IdleScreenRendererConfiguration
  let mode: IdleScreenRendererMode
  let cameraFrame: IdleScreenRendererCameraFrame?
  let canvasSize: CGSize
  let pointerLocation: CGPoint
  let elapsedTime: TimeInterval

  var body: some View {
    let radius = lensRadius
    let diameter = radius * 2
    let sourcePoint = boundedPointerLocation

    ZStack {
      IdleScreenLoupeCanvas(
        configuration: configuration,
        mode: mode,
        cameraFrame: cameraFrame,
        canvasSize: canvasSize,
        sourcePoint: sourcePoint,
        magnification: Self.magnification,
        elapsedTime: elapsedTime
      )

      VStack {
        Spacer()
        Text(
          Double(Self.magnification).formatted(
            .number.precision(.fractionLength(2))
          ) + "×"
        )
        .font(DesignFont.sans(DesignFont.eyebrow, .semibold).monospacedDigit())
        .foregroundStyle(.white)
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(.black.opacity(0.52), in: Capsule())
        .padding(.bottom, 10)
      }
    }
    .frame(width: diameter, height: diameter)
    .clipShape(Circle())
    .overlay {
      Circle()
        .strokeBorder(.white.opacity(0.88), lineWidth: 2)
    }
    .overlay {
      Circle()
        .inset(by: 5)
        .strokeBorder(.black.opacity(0.34), lineWidth: 1)
    }
    .position(lensCenter(radius: radius))
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  private var lensRadius: CGFloat {
    let shortestSide = min(canvasSize.width, canvasSize.height)
    return max(48, min(112, shortestSide * 0.22))
  }

  private var boundedPointerLocation: CGPoint {
    CGPoint(
      x: min(canvasSize.width, max(0, pointerLocation.x)),
      y: min(canvasSize.height, max(0, pointerLocation.y))
    )
  }

  private func lensCenter(radius: CGFloat) -> CGPoint {
    let margin: CGFloat = 8
    let minimumX = radius + margin
    let minimumY = radius + margin
    let maximumX = max(minimumX, canvasSize.width - radius - margin)
    let maximumY = max(minimumY, canvasSize.height - radius - margin)
    return CGPoint(
      x: min(maximumX, max(minimumX, pointerLocation.x)),
      y: min(maximumY, max(minimumY, pointerLocation.y))
    )
  }
}

private struct IdleScreenLoupeCanvas: View {
  private static let face = IdleScreenRenderer.glyphFace()
  private static let glyphRamp = face.ramp

  let configuration: IdleScreenRendererConfiguration
  let mode: IdleScreenRendererMode
  let cameraFrame: IdleScreenRendererCameraFrame?
  let canvasSize: CGSize
  let sourcePoint: CGPoint
  let magnification: CGFloat
  let elapsedTime: TimeInterval

  var body: some View {
    Canvas(rendersAsynchronously: true) { context, lensSize in
      drawLoupe(in: &context, lensSize: lensSize)
    }
  }

  private func drawLoupe(
    in context: inout GraphicsContext,
    lensSize: CGSize
  ) {
    guard canvasSize.width > 0,
      canvasSize.height > 0,
      lensSize.width > 0,
      lensSize.height > 0
    else {
      return
    }

    let palette = LoupePalette(configuration.palette)
    context.fill(
      Path(CGRect(origin: .zero, size: lensSize)),
      with: .color(palette.background.color)
    )

    let (columns, rows) = configuration.glyphGrid(in: canvasSize)
    let cellWidth = canvasSize.width / CGFloat(columns)
    let cellHeight = canvasSize.height / CGFloat(rows)
    let sourceHalfWidth = lensSize.width / (2 * magnification)
    let sourceHalfHeight = lensSize.height / (2 * magnification)
    let sourceMinX = sourcePoint.x - sourceHalfWidth
    let sourceMinY = sourcePoint.y - sourceHalfHeight
    let sourceMaxX = sourcePoint.x + sourceHalfWidth
    let sourceMaxY = sourcePoint.y + sourceHalfHeight
    let firstColumn = max(0, Int(floor(sourceMinX / cellWidth)))
    let lastColumn = min(
      columns - 1,
      Int(floor(sourceMaxX / cellWidth))
    )
    let firstRow = max(0, Int(floor(sourceMinY / cellHeight)))
    let lastRow = min(rows - 1, Int(floor(sourceMaxY / cellHeight)))
    guard firstColumn <= lastColumn, firstRow <= lastRow else { return }

    let renderedCellHeight = cellHeight * magnification
    let font = Font(
      CTFontCreateWithFontDescriptor(Self.face.descriptor, renderedCellHeight * 0.68, nil))
    let glyphs = Self.glyphRamp.map { glyph in
      context.resolve(
        Text(String(glyph))
          .font(font)
      )
    }
    let contrast = Float(
      0.6 + max(0, min(1, configuration.contrast)) * 1.6
    )
    let usesCameraColor =
      configuration.palette.caseInsensitiveCompare(
        "Camera Color"
      ) == .orderedSame

    for row in firstRow...lastRow {
      for column in firstColumn...lastColumn {
        let cameraSample = sampledCameraPixel(
          column: column,
          row: row,
          columns: columns,
          rows: rows
        )
        let proceduralSample = proceduralCell(
          column: column,
          row: row,
          columns: columns,
          rows: rows
        )
        let resolved = resolvedCell(
          proceduralSample: proceduralSample,
          cameraSample: cameraSample,
          contrast: contrast
        )
        var glyph = glyphs[resolved.glyphIndex]
        let foreground =
          if usesCameraColor,
            mode != .generative,
            let cameraSample
          {
            cameraSample.color
          } else {
            palette.foreground
          }
        // Match the glyph fragment shader's midtone lift and fade near black.
        let brightness = Double(resolved.brightness)
        let lum = pow(brightness, 0.7)
        let t = min(1, brightness / 0.04)
        let presence = t * t * (3 - 2 * t)
        let intensity = (0.22 + 0.78 * lum) * presence
        let opacity = (0.35 + 0.65 * lum) * presence
        glyph.shading = .color(
          foreground.multiplied(by: intensity)
            .color.opacity(opacity)
        )
        let center = CGPoint(
          x: lensSize.width / 2
            + (CGFloat(column) * cellWidth
              + cellWidth / 2 - sourcePoint.x) * magnification,
          y: lensSize.height / 2
            + (CGFloat(row) * cellHeight
              + cellHeight / 2 - sourcePoint.y) * magnification
        )
        context.draw(glyph, at: center, anchor: .center)
      }
    }
  }

  private func proceduralCell(
    column: Int,
    row: Int,
    columns: Int,
    rows: Int
  ) -> IdleScreenProceduralCellSample {
    IdleScreenProceduralPatterns.cellSample(
      patternRawValue: configuration.patternRawValue,
      settings: configuration.proceduralSettings,
      column: column,
      row: row,
      columns: columns,
      rows: rows,
      glyphCount: Self.glyphRamp.count,
      time: elapsedTime
    )
  }

  private func sampledCameraPixel(
    column: Int,
    row: Int,
    columns: Int,
    rows: Int
  ) -> LoupeCameraSample? {
    guard let cameraFrame,
      cameraFrame.columns > 0,
      cameraFrame.rows > 0,
      cameraFrame.luminance.count
        == cameraFrame.columns * cameraFrame.rows,
      cameraFrame.interleavedRGB.count
        == cameraFrame.luminance.count * 3
    else {
      return nil
    }
    let unmirroredCameraColumn = min(
      cameraFrame.columns - 1,
      max(0, column * cameraFrame.columns / columns)
    )
    let cameraColumn =
      if configuration.cameraIsMirrored,
        mode != .generative
      {
        cameraFrame.columns - 1 - unmirroredCameraColumn
      } else {
        unmirroredCameraColumn
      }
    let cameraRow = min(
      cameraFrame.rows - 1,
      max(0, row * cameraFrame.rows / rows)
    )
    let sampleIndex = cameraRow * cameraFrame.columns + cameraColumn
    let rgbIndex = sampleIndex * 3
    func channel(_ offset: Int) -> Double {
      let value = Double(cameraFrame.interleavedRGB[rgbIndex + offset]) / 255
      return configuration.cameraTreatment == .negative ? 1 - value : value
    }
    return LoupeCameraSample(
      brightness: configuration.cameraTreatment.brightness(
        in: cameraFrame, column: cameraColumn, row: cameraRow,
        mirrored: configuration.cameraIsMirrored),
      color: LoupeRGB(
        red: channel(0), green: channel(1), blue: channel(2)
      )
    )
  }

  private func resolvedCell(
    proceduralSample: IdleScreenProceduralCellSample,
    cameraSample: LoupeCameraSample?,
    contrast: Float
  ) -> LoupeResolvedCell {
    var brightness: Float
    var glyphIndex: Int?
    switch (mode, cameraSample?.brightness) {
    case (.generative, _), (.camera, nil):
      brightness = proceduralSample.brightness
      glyphIndex = proceduralSample.glyphIndex
    case (.camera, .some(let cameraBrightness)):
      brightness = cameraBrightness
      glyphIndex = nil
    }
    brightness = min(1, max(0, (brightness - 0.5) * contrast + 0.5))
    return LoupeResolvedCell(
      brightness: brightness,
      glyphIndex: glyphIndex
        ?? min(
          Self.glyphRamp.count - 1,
          Int(brightness * Float(Self.glyphRamp.count))
        )
    )
  }
}

private struct LoupeResolvedCell {
  let brightness: Float
  let glyphIndex: Int
}

private struct LoupeCameraSample {
  let brightness: Float
  let color: LoupeRGB
}

private struct LoupeRGB {
  let red: Double
  let green: Double
  let blue: Double

  var color: Color {
    Color(red: red, green: green, blue: blue)
  }

  func multiplied(by value: Double) -> Self {
    Self(red: red * value, green: green * value, blue: blue * value)
  }
}

private struct LoupePalette {
  let background: LoupeRGB
  let foreground: LoupeRGB

  init(_ name: String) {
    switch name.lowercased() {
    case "camera color":
      background = LoupeRGB(red: 0.008, green: 0.008, blue: 0.008)
      foreground = LoupeRGB(red: 0.92, green: 0.92, blue: 0.92)
    case "cobalt":
      background = LoupeRGB(red: 0.016, green: 0.02, blue: 0.035)
      foreground = LoupeRGB(red: 0.70, green: 0.74, blue: 0.82)
    case "phosphor":
      background = LoupeRGB(red: 0.01, green: 0.04, blue: 0.01)
      foreground = LoupeRGB(red: 0.28, green: 1, blue: 0.38)
    case "ivory":
      background = LoupeRGB(red: 0.04, green: 0.035, blue: 0.025)
      foreground = LoupeRGB(red: 1, green: 0.94, blue: 0.78)
    case "blueprint":
      background = LoupeRGB(red: 0.01, green: 0.04, blue: 0.12)
      foreground = LoupeRGB(red: 0.35, green: 0.78, blue: 1)
    case "signal":
      background = LoupeRGB(red: 0.06, green: 0.01, blue: 0.01)
      foreground = LoupeRGB(red: 1, green: 0.22, blue: 0.14)
    default:
      background = LoupeRGB(red: 0.043, green: 0.031, blue: 0.012)
      foreground = LoupeRGB(red: 1, green: 0.75, blue: 0.42)
    }
  }
}

extension IdleScreenConfiguration {
  var rendererConfiguration: IdleScreenRendererConfiguration {
    rendererConfiguration(for: nil)
  }

  func rendererConfiguration(
    for assignment: DisplaySceneAssignment?,
    agentPresentations: [IdleScreenAgentOverlayPresentation] = [],
    reduceMotion: Bool = false
  ) -> IdleScreenRendererConfiguration {
    IdleScreenRendererConfigurationBridge.configuration(
      for: self,
      assignment: assignment,
      agentPresentations: agentPresentations,
      reduceMotion: reduceMotion
    )
  }
}

// MARK: - Components

struct PalettePair: View {
  var a: Color, b: Color
  var body: some View {
    HStack(spacing: -4) {
      Circle().fill(a).frame(width: 12, height: 12)
      Circle().fill(b).frame(width: 12, height: 12)
    }
    .accessibilityHidden(true)
  }
}

#Preview {
  ContentView()
    .environment(IdleScreenAppModel())
    .environment(IdleScreenCompanionNavigation())
    .frame(width: 1040, height: 680)
}
