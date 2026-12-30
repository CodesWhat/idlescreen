import AppKit
import IdleScreenCamera
import IdleScreenDisplay
import IdleScreenSystem
import OSLog
import ServiceManagement
import SwiftUI

private struct IdleScreenCameraAgentRebindResult: Codable {
  let status: String
  let companionProcessIdentifier: Int32
  let previousHelperProcessIdentifier: Int32?
  let helperProcessIdentifier: Int32?
  let helperProcessEpoch: UInt64?
  let helperBundleVersion: String?
  let helperSourceAppPath: String?
  let helperCodeDirectoryHash: String?
  let failureMessage: String?
}

@MainActor
final class IdleScreenAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
  private let logger = Logger(subsystem: "com.idlescreen.app", category: "WindowLifecycle")
  private var mainWindow: NSWindow?
  private var preferencesWindow: NSWindow?
  private var mainWindowIsEnteringFullScreen = false
  private let navigation = IdleScreenCompanionNavigation(
    preferences: IdleScreenAppDelegate.navigationPreferences(
      arguments: ProcessInfo.processInfo.arguments))
  private lazy var keyboardGame = makeKeyboardGame()
  private let displayCoordinator = DisplaySceneCoordinator.shared
  private var displayHostToken: DisplaySceneHostToken?
  private lazy var cameraClient = Self.makeCameraClient(
    navigation: navigation
  )
  lazy var menuBarGlyph = IdleScreenMenuBarGlyph(
    model: IdleScreenAppModel.shared,
    cameraClient: cameraClient
  )

  /// A UI-test launch gets a throwaway defaults suite, cleared on each launch,
  /// so it never reads or writes the real window preferences.
  nonisolated static func navigationPreferences(arguments: [String]) -> UserDefaults {
    guard IdleScreenLaunchPolicy.isUITesting(arguments: arguments),
      let suite = UserDefaults(suiteName: "com.idlescreen.app.ui-testing")
    else { return .standard }
    suite.removePersistentDomain(forName: "com.idlescreen.app.ui-testing")
    return suite
  }

  private func makeKeyboardGame() -> KeyboardGameController {
    let allowed = IdleScreenLaunchPolicy.allowsKeyboardGame(
      arguments: ProcessInfo.processInfo.arguments)
    return KeyboardGameController(
      defaults: allowed ? .standard : nil,
      isAvailable: allowed,
      hasBlockingInterface: { [weak self] in
        self?.navigation.showingSetup == true || NSApp.modalWindow != nil
          || NSApp.windows.contains { window in
            window.attachedSheet != nil || (window is NSSavePanel && window.isVisible)
          }
      },
      presentationChanged: { [weak self] in self?.updateMainWindowPresentationState() })
  }

  override init() {
    super.init()
    logger.info("App delegate initialized")
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    DesignFontRegistry.registerAtLaunch()
    navigation.openPreferences = { [weak self] in self?.presentSettings() }
    navigation.openMainWindow = { [weak self] in self?.showMainWindow() }
    logger.info("Application did finish launching")
    // Construction performs one read-only SMAppService status observation.
    // It does not connect XPC, bootstrap preview, register, prompt, or open UI.
    _ = cameraClient
    menuBarGlyph.start()
    let arguments = ProcessInfo.processInfo.arguments
    let showsMainWindow = IdleScreenLaunchPolicy.shouldShowMainWindow(arguments: arguments)
    // Decided once, before anything opens: settling the policy here and not
    // per-branch keeps a normal launch from flipping .regular twice, which
    // flickers the Dock tile.
    applyDockPresentation(showsMainWindow: showsMainWindow)
    let backgroundProbe = IdleScreenLaunchPolicy.backgroundProbe(arguments: arguments)
    if case .cameraAgentRebind(let resultPath, let previousProcessIdentifier) =
      backgroundProbe
    {
      logger.info("Starting hidden camera-agent upgrade rebind")
      performCameraAgentUpgradeRebind(
        resultPath: resultPath,
        previousProcessIdentifier: previousProcessIdentifier
      )
      return
    }
    guard showsMainWindow else {
      logger.info("Background lifecycle probe will not activate or reveal the main window")
      if case .configurationContrast(let contrast) = backgroundProbe {
        logger.info("Applying background configuration delivery probe")
        IdleScreenAppModel.shared.updateContrast(contrast)
      }
      return
    }
    if IdleScreenAppModel.shared.configurationLoadFailure == nil {
      navigation.workspace.recoverPendingCommit(active: IdleScreenAppModel.shared.configuration)
    }
    showMainWindow()
    keyboardGame.updateIdlePolling()
  }

  private func performCameraAgentUpgradeRebind(
    resultPath: String,
    previousProcessIdentifier: Int32?
  ) {
    cameraClient.rebindCameraAgentForInstalledUpgrade(
      previousProcessIdentifier: previousProcessIdentifier
    ) { [weak self] receipt, failureMessage in
      guard let self else { return }
      let result = IdleScreenCameraAgentRebindResult(
        status: receipt == nil ? "failed" : "verified",
        companionProcessIdentifier: ProcessInfo.processInfo.processIdentifier,
        previousHelperProcessIdentifier:
          receipt?.previousProcessIdentifier
          ?? previousProcessIdentifier,
        helperProcessIdentifier: receipt?.processIdentifier,
        helperProcessEpoch: receipt?.processEpoch,
        helperBundleVersion: receipt?.bundleVersion,
        helperSourceAppPath: receipt?.sourceAppPath,
        helperCodeDirectoryHash: receipt?.codeDirectoryHash,
        failureMessage: failureMessage
      )
      do {
        let resultURL = URL(fileURLWithPath: resultPath)
        guard !FileManager.default.fileExists(atPath: resultURL.path) else {
          throw CocoaError(.fileWriteFileExists)
        }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .xml
        try encoder.encode(result).write(to: resultURL, options: .atomic)
        self.logger.info(
          "Camera-agent upgrade rebind finished status=\(result.status, privacy: .public)"
        )
      } catch {
        self.logger.error(
          "Could not write camera-agent rebind result: \(error.localizedDescription, privacy: .public)"
        )
      }
      DispatchQueue.main.async {
        NSApp.terminate(nil)
      }
    }
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    showMainWindow()
    return true
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    false
  }

  func applicationDidBecomeActive(_ notification: Notification) {
    keyboardGame.didBecomeActive()
    updateMainWindowPresentationState()
  }

  func applicationDidResignActive(_ notification: Notification) {
    cameraClient.settingsPresentationDidChange(isActive: false)
    cameraClient.mainWindowPresentationDidChange(isActive: false)
    keyboardGame.didResignActive()
  }

  func applicationWillTerminate(_ notification: Notification) {
    keyboardGame.shutdown()
    detachDisplayHost()
  }

  func applicationDidChangeScreenParameters(_ notification: Notification) {
    keyboardGame.displaysChanged()
    guard let mainWindow,
      !mainWindowIsEnteringFullScreen,
      !mainWindow.styleMask.contains(.fullScreen)
    else {
      return
    }
    scheduleScreenAspectRatioNormalization(for: mainWindow)
  }

  func showMainWindow() {
    guard !keyboardGame.isOpen else { return }
    logger.info("showMainWindow requested existing=\(self.mainWindow != nil, privacy: .public)")
    // Ordered before activation: an .accessory app cannot take key focus.
    applyDockPresentation(showsMainWindow: true)
    NSApp.activate(ignoringOtherApps: true)
    attachDisplayHostIfNeeded()
    if let mainWindow {
      mainWindow.makeKeyAndOrderFront(nil)
      cameraClient.mainWindowDidOpen()
      updateMainWindowPresentationState()
      return
    }

    let rootView = ContentView()
      .environment(IdleScreenAppModel.shared)
      .environment(cameraClient)
      .environment(navigation)
      .environment(displayCoordinator)
    let window = Self.makeMainWindow(rootView: rootView)
    window.delegate = self
    window.isReleasedWhenClosed = false
    window.center()
    // A UI-test launch must not read or persist the real window frame.
    if !IdleScreenLaunchPolicy.isUITesting(arguments: ProcessInfo.processInfo.arguments) {
      window.setFrameAutosaveName("IdleScreenMainWindow")
    }
    applyScreenAspectRatio(to: window)
    mainWindow = window
    window.makeKeyAndOrderFront(nil)
    #if DEBUG
      DispatchQueue.main.async { Self.recordResizeProbe(window, phase: "shown") }
    #endif
    cameraClient.mainWindowDidOpen()
    updateMainWindowPresentationState()
    logger.info(
      "Main window ordered visible=\(window.isVisible, privacy: .public) windows=\(NSApp.windows.count, privacy: .public)"
    )
  }

  #if DEBUG
    private static func recordResizeProbe(
      _ window: NSWindow, phase: String, extra: [String: String] = [:]
    ) {
      let args = ProcessInfo.processInfo.arguments
      guard Bundle.main.bundleIdentifier == "com.idlescreen.aquarium-qa.dev",
        let index = args.firstIndex(of: "--aquarium-store-path"), index + 1 < args.count
      else { return }
      var value = extra
      value["phase"] = phase
      value["frame"] = NSStringFromRect(window.frame)
      value["contentMin"] = NSStringFromSize(window.contentMinSize)
      value["contentMax"] = NSStringFromSize(window.contentMaxSize)
      value["frameMin"] = NSStringFromSize(window.minSize)
      value["frameMax"] = NSStringFromSize(window.maxSize)
      value["view"] = String(describing: type(of: window.contentView))
      let url = URL(fileURLWithPath: args[index + 1]).appendingPathExtension("window-probe.jsonl")
      if let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]) {
        var all = (try? Data(contentsOf: url)) ?? Data()
        all.append(data)
        all.append(10)
        try? all.write(to: url, options: .atomic)
      }
    }
  #endif

  static func makeMainWindow<Content: View>(rootView: Content) -> NSWindow {
    let hostingController = IdleScreenWorkbenchHostingController(
      rootView: rootView.frame(
        minWidth: 900, maxWidth: .infinity, minHeight: 600, maxHeight: .infinity))
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1180, height: 780),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered,
      defer: false
    )
    window.title = "IdleScreen"
    window.identifier = NSUserInterfaceItemIdentifier("main")
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.toolbarStyle = .unifiedCompact
    window.contentViewController = hostingController
    Self.configureMainWindowResizing(window)
    return window
  }

  static func configureMainWindowResizing(_ window: NSWindow) {
    window.contentResizeIncrements = NSSize(width: 1, height: 1)
    window.contentMinSize = IdleScreenPreviewWindowGeometry.absoluteMinimumContentSize
    window.contentMaxSize = NSSize(
      width: CGFloat(Float.greatestFiniteMagnitude), height: CGFloat(Float.greatestFiniteMagnitude))
  }

  func showStudio() {
    navigation.destination = .studio
    navigation.workspace.close()
    showMainWindow()
  }

  func showDiagnostics() {
    showSettings(.diagnostics)
  }

  func showSettings(_ tab: CompanionSettingsTab = .general) {
    navigation.settings(tab)
  }

  func playKeyboardGame() {
    DispatchQueue.main.async { [weak self] in self?.keyboardGame.playNow() }
  }

  private func presentSettings() {
    guard !keyboardGame.isOpen else { return }
    if mainWindow?.isVisible != true { showMainWindow() }
    if preferencesWindow == nil {
      let content = CompanionSettings(keyboardGame: keyboardGame)
        .environment(IdleScreenAppModel.shared)
        .environment(cameraClient)
        .environment(navigation)
        .environment(displayCoordinator)
      let window = NSWindow(contentViewController: NSHostingController(rootView: content))
      window.title = "IdleScreen Settings"
      window.identifier = NSUserInterfaceItemIdentifier("settings")
      window.isReleasedWhenClosed = false
      window.setContentSize(NSSize(width: 980, height: 660))
      window.contentMinSize = NSSize(width: 900, height: 600)
      window.center()
      window.delegate = self
      preferencesWindow = window
    }
    NSApp.activate()
    preferencesWindow?.makeKeyAndOrderFront(nil)
    updateMainWindowPresentationState()
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    if sender === preferencesWindow { return true }
    cameraClient.mainWindowWillClose()
    return true
  }

  func windowWillClose(_ notification: Notification) {
    if let window = notification.object as? NSWindow, window === preferencesWindow {
      cameraClient.settingsPresentationDidChange(isActive: false)
      preferencesWindow = nil
      navigation.showingSetup = false
      return
    }
    // Keep this second, idempotent edge: AppKit can bypass
    // `windowShouldClose` during process-driven teardown.
    cameraClient.mainWindowWillClose()
    detachDisplayHost()
    guard let window = notification.object as? NSWindow,
      window === mainWindow
    else { return }
    navigation.cameraPreviewPaused = true
    navigation.destination = .studio
    navigation.workspace.close()
    preferencesWindow?.close()
    preferencesWindow = nil
    // AppKit does not deliver windowDidExitFullScreen to a window that closes
    // out of full screen, and the window is reused, so leaving the latch set
    // disables every later resize and screen-change normalization.
    mainWindowIsEnteringFullScreen = false
    // Deferred on purpose: changing the process type inside the close, and
    // inside a full-screen Space teardown, is what strands the Space. The next
    // turn also never arrives during NSApp.terminate, so quitting no longer
    // pops the tile on the way out.
    DispatchQueue.main.async { [weak self] in
      guard let self, let window = self.mainWindow else { return }
      // isVisible is false for a miniaturized window, so both are required:
      // an accessory app loses the minimized tile too, stranding the window.
      guard !self.keyboardGame.isOpen, !window.isVisible, !window.isMiniaturized else { return }
      self.applyDockPresentation(showsMainWindow: false)
    }
  }

  private func applyDockPresentation(showsMainWindow: Bool) {
    let policy = IdleScreenDockPresentation.activationPolicy(
      showsMainWindow: showsMainWindow
    )
    guard NSApp.activationPolicy() != policy else { return }
    guard NSApp.setActivationPolicy(policy) else {
      // A refused .regular transition leaves the app with no Dock tile and no
      // menu bar, so the window opens non-key and the camera preview never
      // starts. The guard above re-attempts it on the next call.
      logger.error(
        "Dock presentation refused showsMainWindow=\(showsMainWindow, privacy: .public)"
      )
      return
    }
    logger.info("Dock presentation set showsMainWindow=\(showsMainWindow, privacy: .public)")
  }

  func windowDidChangeOcclusionState(_ notification: Notification) {
    guard let window = notification.object as? NSWindow,
      window === mainWindow || window === preferencesWindow
    else { return }
    updateMainWindowPresentationState()
  }

  func windowDidMiniaturize(_ notification: Notification) {
    guard let window = notification.object as? NSWindow,
      window === mainWindow || window === preferencesWindow
    else { return }
    updateMainWindowPresentationState()
  }

  func windowDidDeminiaturize(_ notification: Notification) {
    guard let window = notification.object as? NSWindow,
      window === mainWindow || window === preferencesWindow
    else { return }
    updateMainWindowPresentationState()
  }

  func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
    guard sender === mainWindow,
      !mainWindowIsEnteringFullScreen,
      !sender.styleMask.contains(.fullScreen),
      let screen = sender.screen ?? NSScreen.main,
      screen.frame.width > 0,
      screen.frame.height > 0
    else {
      return frameSize
    }

    let proposedContentSize = sender.contentRect(
      forFrameRect: NSRect(origin: .zero, size: frameSize)
    ).size
    let currentContentSize = sender.contentRect(
      forFrameRect: sender.frame
    ).size
    let aspectRatio = screen.frame.width / screen.frame.height
    let constrainedContentSize = Self.constrainedPreviewContentSize(
      proposed: proposedContentSize,
      current: currentContentSize,
      previewAspectRatio: aspectRatio
    )
    let result = sender.frameRect(
      forContentRect: NSRect(origin: .zero, size: constrainedContentSize)
    ).size
    #if DEBUG
      Self.recordResizeProbe(
        sender, phase: "resize",
        extra: ["proposed": NSStringFromSize(frameSize), "returned": NSStringFromSize(result)])
    #endif
    return result
  }

  func windowDidChangeScreen(_ notification: Notification) {
    guard let window = notification.object as? NSWindow,
      window === mainWindow,
      !mainWindowIsEnteringFullScreen,
      !window.styleMask.contains(.fullScreen)
    else {
      return
    }
    scheduleScreenAspectRatioNormalization(for: window)
  }

  func windowWillEnterFullScreen(_ notification: Notification) {
    guard let window = notification.object as? NSWindow,
      window === mainWindow
    else {
      return
    }
    mainWindowIsEnteringFullScreen = true
  }

  func windowDidExitFullScreen(_ notification: Notification) {
    guard let window = notification.object as? NSWindow,
      window === mainWindow
    else {
      return
    }
    mainWindowIsEnteringFullScreen = false
    scheduleScreenAspectRatioNormalization(for: window)
  }

  func windowDidFailToEnterFullScreen(_ window: NSWindow) {
    guard window === mainWindow else { return }
    mainWindowIsEnteringFullScreen = false
    scheduleScreenAspectRatioNormalization(for: window)
  }

  func windowDidFailToExitFullScreen(_ window: NSWindow) {
    guard window === mainWindow else { return }
    mainWindowIsEnteringFullScreen = true
  }

  private func updateMainWindowPresentationState() {
    guard !keyboardGame.suppressesCompanionPresentation else {
      cameraClient.settingsPresentationDidChange(isActive: false)
      cameraClient.mainWindowPresentationDidChange(isActive: false)
      return
    }
    cameraClient.settingsPresentationDidChange(
      isActive: NSApp.isActive && !NSApp.isHidden && preferencesWindow?.isVisible == true
        && preferencesWindow?.isMiniaturized == false
        && preferencesWindow?.occlusionState.contains(.visible) == true)

    guard let mainWindow else {
      cameraClient.mainWindowPresentationDidChange(isActive: false)
      return
    }
    let isPresented =
      NSApp.isActive
      && !NSApp.isHidden
      && mainWindow.isVisible
      && !mainWindow.isMiniaturized
      && mainWindow.occlusionState.contains(.visible)
    cameraClient.mainWindowPresentationDidChange(isActive: isPresented)
  }

  private func attachDisplayHostIfNeeded() {
    guard displayHostToken == nil else { return }
    let configuration = IdleScreenAppModel.shared.configuration
    displayHostToken = displayCoordinator.attach(
      settings: configuration.display, configurationRevision: configuration.revision)
  }

  private func detachDisplayHost() {
    guard let displayHostToken else { return }
    displayCoordinator.detach(displayHostToken)
    self.displayHostToken = nil
  }

  private func scheduleScreenAspectRatioNormalization(for window: NSWindow) {
    DispatchQueue.main.async { [weak self, weak window] in
      guard let self,
        let window,
        window === self.mainWindow,
        !self.mainWindowIsEnteringFullScreen,
        !window.styleMask.contains(.fullScreen)
      else {
        return
      }
      self.applyScreenAspectRatio(to: window)
    }
  }

  private func applyScreenAspectRatio(to window: NSWindow) {
    guard let screen = window.screen ?? NSScreen.main,
      screen.frame.width > 0,
      screen.frame.height > 0
    else {
      return
    }

    let aspectRatio = screen.frame.width / screen.frame.height
    navigation.displayAspectRatio = aspectRatio
    Self.configureMainWindowResizing(window)

    let minimumContentSize = Self.minimumContentSize(for: aspectRatio)
    window.contentMinSize = minimumContentSize
    window.minSize =
      window.frameRect(
        forContentRect: NSRect(origin: .zero, size: minimumContentSize)
      ).size

    let currentContentSize = window.contentRect(forFrameRect: window.frame)
      .size
    let targetContentSize = IdleScreenPreviewWindowGeometry.normalizedContentSize(
      current: currentContentSize,
      previewAspectRatio: aspectRatio,
      availableSize: window.contentRect(forFrameRect: screen.visibleFrame).size
    )
    window.setContentSize(targetContentSize)
    let constrainedFrame = window.constrainFrameRect(window.frame, to: screen)
    if constrainedFrame.width >= window.minSize.width,
      constrainedFrame.height >= window.minSize.height
    {
      window.setFrame(constrainedFrame, display: true)
    }

    logger.info(
      "Main window display ratio updated to \(aspectRatio, privacy: .public)"
    )
  }

  private static func minimumContentSize(for aspectRatio: CGFloat) -> NSSize {
    IdleScreenPreviewWindowGeometry.minimumContentSize(
      previewAspectRatio: aspectRatio
    )
  }

  static func constrainedPreviewContentSize(
    proposed: CGSize,
    current: CGSize,
    previewAspectRatio: CGFloat
  ) -> CGSize {
    IdleScreenPreviewWindowGeometry.constrainedContentSize(
      proposed: proposed,
      current: current,
      previewAspectRatio: previewAspectRatio
    )
  }

  private static func makeCameraClient(
    navigation: IdleScreenCompanionNavigation
  ) -> IdleScreenCompanionCameraClient {
    let infoDictionary = Bundle.main.infoDictionary ?? [:]
    let serviceIdentity = (infoDictionary[CameraClientBootstrap.appGroupInfoKey] as? String).flatMap
    { appGroupIdentifier in
      try? CameraAgentServiceIdentity(
        appGroupIdentifier: appGroupIdentifier
      )
    }
    let registrationClient = serviceIdentity.map { identity in
      CameraAgentRegistrationClient(identity: identity)
    }
    let identityCollector = {
      guard let serviceIdentity,
        let teamIdentifier =
          infoDictionary[CameraClientBootstrap.teamIdentifierInfoKey] as? String,
        let configuration = try? CameraAgentIdentityCollectorConfiguration(
          containingApplicationURL: Bundle.main.bundleURL,
          serviceIdentity: serviceIdentity,
          expectedTeamIdentifier: teamIdentifier
        )
      else {
        return nil as CameraAgentIdentityCollector?
      }
      return CameraAgentIdentityCollector(configuration: configuration)
    }()

    let controlClient = {
      guard
        let machServiceName =
          infoDictionary[CameraClientBootstrap.machServiceInfoKey] as? String,
        let teamIdentifier =
          infoDictionary[CameraClientBootstrap.teamIdentifierInfoKey] as? String,
        let configuration = CameraAgentXPCClientConfiguration(
          machServiceName: machServiceName,
          expectedTeamIdentifier: teamIdentifier
        )
      else {
        return nil as CameraAgentControlClient?
      }
      return CameraAgentControlClient(configuration: configuration)
    }()

    return IdleScreenCompanionCameraClient(
      infoDictionary: infoDictionary,
      effects: IdleScreenCompanionCameraEffects(
        readServiceRegistration: {
          guard let registrationClient else { return .failed }
          return cameraRegistration(
            from: registrationClient.refresh()
          )
        },
        registerAgent: {
          guard let registrationClient else { return .failed }
          return cameraRegistration(
            from: registrationClient.register()
          )
        },
        replaceAgent: { completion in
          guard let registrationClient else {
            completion(
              .failed(
                "The installed app is missing its camera-agent registration configuration."
              ))
            return
          }
          registrationClient.replace { outcome in
            Task { @MainActor in
              completion(cameraReplacement(from: outcome))
            }
          }
        },
        openRepairSurface: { surface in
          switch surface {
          case .backgroundItemsSettings:
            SMAppService.openSystemSettingsLoginItems()
            return true
          case .cameraPrivacySettings:
            guard
              let url = URL(
                string:
                  "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera"
              )
            else { return false }
            return NSWorkspace.shared.open(url)
          case .cameraAgentDiagnostics:
            navigation.showCameraDiagnostics()
            return true
          }
        },
        bootstrapPreview: { infoDictionary in
          let result = CameraClientBootstrap.makeRuntime(
            infoDictionary: infoDictionary
          )
          return IdleScreenCompanionCameraBootstrap(
            status: result.status,
            runtime: result.runtime
          )
        },
        assessAgentIdentity: { identity, remoteProcessIdentifier in
          let generationIdentifier = cameraAgentGenerationIdentifier(
            identity
          )
          guard let registrationClient else {
            return IdleScreenCompanionCameraIdentityAssessment(
              observation: .unknown,
              generationIdentifier: generationIdentifier,
              serviceRegistration: .failed
            )
          }
          let registrationState = cameraRegistrationState(
            from: registrationClient.refresh()
          )
          let serviceRegistration = cameraRegistration(
            from: registrationState
          )
          guard
            identity.matches(
              remoteProcessIdentifier: remoteProcessIdentifier
            )
          else {
            return IdleScreenCompanionCameraIdentityAssessment(
              observation: .mismatched,
              generationIdentifier: generationIdentifier,
              serviceRegistration: serviceRegistration
            )
          }
          guard let identityCollector else {
            return IdleScreenCompanionCameraIdentityAssessment(
              observation: .unknown,
              generationIdentifier: generationIdentifier,
              serviceRegistration: serviceRegistration
            )
          }

          let helperBundleURL = URL(
            fileURLWithPath: identity.sourceAppPath,
            isDirectory: true
          ).appendingPathComponent(
            "Contents/Helpers/IdleScreenCameraAgent.app",
            isDirectory: true
          ).resolvingSymlinksInPath().standardizedFileURL
          guard
            let fingerprint = try? CameraAgentArtifactFingerprint(
              canonicalBundlePath: helperBundleURL.path,
              serviceIdentifier: identity.serviceIdentifier,
              bundleIdentifier: identity.bundleIdentifier,
              bundleVersion: identity.bundleVersion,
              marketingVersion: identity.marketingVersion,
              signingIdentifier: identity.signingIdentifier,
              teamIdentifier: identity.teamIdentifier,
              codeDirectoryHash: identity.codeDirectoryHash,
              executableSHA256: identity.executableSHA256,
              launchAgentSHA256: identity.launchAgentSHA256,
              provisioningProfileSHA256: identity.provisioningProfileSHA256
            ),
            let liveEvidence = try? CameraAgentAuthenticatedLiveIdentityEvidence(
              processIdentifier: identity.processIdentifier,
              authenticatedControlProcessIdentifier: remoteProcessIdentifier,
              processEpoch: identity.processIncarnationEpoch,
              bundleURL: helperBundleURL,
              fingerprint: fingerprint
            )
          else {
            return IdleScreenCompanionCameraIdentityAssessment(
              observation: .mismatched,
              generationIdentifier: generationIdentifier,
              serviceRegistration: serviceRegistration
            )
          }

          let assessment = CameraAgentIdentityHealthMapper.map(
            identityCollector.collect(
              registrationState: registrationState,
              liveEvidence: liveEvidence
            )
          )
          return IdleScreenCompanionCameraIdentityAssessment(
            observation: cameraIdentityObservation(
              from: assessment.classification
            ),
            generationIdentifier: assessment.generationIdentifier
              ?? generationIdentifier,
            serviceRegistration: serviceRegistration,
            runningBundleVersion: identity.bundleVersion,
            runningSourceAppPath: identity.sourceAppPath,
            runningProcessIdentifier: identity.processIdentifier,
            runningProcessEpoch: identity.processIncarnationEpoch,
            runningCodeDirectoryHash: identity.codeDirectoryHash
          )
        },
        connectControl: { attempt, eventHandler in
          controlClient?.connect(
            attempt: attempt,
            eventHandler: eventHandler
          )
        }
      ),
      scheduler: IdleScreenCompanionCameraTaskScheduler()
    )
  }

  static func cameraRegistration(
    from outcome: CameraAgentRegistrationOutcome
  ) -> CameraAgentServiceRegistration {
    switch outcome {
    case .refreshed(let state),
      .registered(let state),
      .unregistered(let state),
      .replaced(let state):
      return cameraRegistration(from: state)
    case .failed:
      return .failed
    }
  }

  static func cameraRegistrationState(
    from outcome: CameraAgentRegistrationOutcome
  ) -> CameraAgentRegistrationState {
    switch outcome {
    case .refreshed(let state),
      .registered(let state),
      .unregistered(let state),
      .replaced(let state),
      .failed(_, let state, _):
      state
    }
  }

  static func cameraReplacement(
    from outcome: CameraAgentRegistrationOutcome
  ) -> IdleScreenCompanionCameraAgentReplacementOutcome {
    switch outcome {
    case .replaced(let state):
      let registration = cameraRegistration(from: state)
      guard registration == .enabled else {
        return .failed(
          state == .requiresApproval
            ? "The replacement needs approval in Login Items."
            : "The replacement was submitted but did not become enabled.",
          serviceRegistration: registration
        )
      }
      return .succeeded(registration)
    case .failed(_, let state, let diagnostic):
      return .failed(
        diagnostic.description,
        serviceRegistration: cameraRegistration(from: state)
      )
    case .refreshed(let state),
      .registered(let state),
      .unregistered(let state):
      return .failed(
        "The camera agent replacement returned an unexpected operation result.",
        serviceRegistration: cameraRegistration(from: state)
      )
    }
  }

  static func cameraRegistration(
    from state: CameraAgentRegistrationState
  ) -> CameraAgentServiceRegistration {
    switch state {
    case .notRegistered: .notRegistered
    case .enabled: .enabled
    case .requiresApproval: .requiresApproval
    case .notFound: .notFound
    }
  }

  static func cameraIdentityObservation(
    from classification: CameraAgentIdentityHealthClassification
  ) -> CameraAgentHelperIdentityObservation {
    switch classification {
    case .unknown: .unknown
    case .absent: .absent
    case .stale: .stale
    case .mismatched: .mismatched
    case .current: .current
    }
  }

  static func cameraAgentGenerationIdentifier(
    _ identity: IdleScreenCameraAgentIdentity
  ) -> String {
    let helperPath = (identity.sourceAppPath as NSString).appendingPathComponent(
      "Contents/Helpers/IdleScreenCameraAgent.app"
    )
    return [
      "pid=\(identity.processIdentifier)",
      "epoch=\(identity.processIncarnationEpoch)",
      "path=\(helperPath)",
      "service=\(identity.serviceIdentifier)",
      "bundle=\(identity.bundleIdentifier)",
      "bundle-version=\(identity.bundleVersion)",
      "marketing-version=\(identity.marketingVersion)",
      "signing=\(identity.signingIdentifier)",
      "team=\(identity.teamIdentifier)",
      "cdhash=\(identity.codeDirectoryHash.lowercased())",
      "executable=\(identity.executableSHA256.lowercased())",
      "launch-agent=\(identity.launchAgentSHA256.lowercased())",
      "profile=\(identity.provisioningProfileSHA256.lowercased())",
    ].joined(separator: ";")
  }
}
