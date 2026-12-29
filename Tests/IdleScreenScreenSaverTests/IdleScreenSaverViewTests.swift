import AppKit
import IdleScreenCore
import IdleScreenDisplay
import IdleScreenRenderer
import QuartzCore
import Testing

@MainActor
@Suite("Production screen saver view")
struct IdleScreenSaverViewTests {
  @Test("post-migration window geometry resolves identical displays independently")
  func migratedDisplayResolution() {
    let displays = [
      IdleScreenDisplayGeometry(
        identifier: 2,
        bounds: CGRect(x: 0, y: 0, width: 3360, height: 1890)
      ),
      IdleScreenDisplayGeometry(
        identifier: 3,
        bounds: CGRect(x: 3360, y: 0, width: 3360, height: 1890)
      ),
    ]

    #expect(
      IdleScreenDisplayResolver.resolve(
        windowFrame: CGRect(x: 0, y: 0, width: 3360, height: 1890),
        displays: displays
      ) == 2
    )
    #expect(
      IdleScreenDisplayResolver.resolve(
        windowFrame: CGRect(x: 3360, y: 0, width: 3360, height: 1890),
        displays: displays
      ) == 3
    )
  }

  @Test("the saver draws no product label over the scene")
  func noProductLabel() throws {
    let view = try #require(
      IdleScreenSaverView(frame: NSRect(x: 0, y: 0, width: 640, height: 360), isPreview: false))
    view.layoutSubtreeIfNeeded()
    let texts = (view.layer?.sublayers ?? []).compactMap { $0 as? CATextLayer }
    #expect(!texts.isEmpty)
    #expect(!texts.contains { ($0.string as? String)?.contains("IdleScreen") == true })
  }

  @Test("concurrent hosted views have independent diagnostic identities")
  func concurrentViewIdentity() throws {
    let first = try #require(
      IdleScreenSaverView(
        frame: NSRect(x: 0, y: 0, width: 1920, height: 1080),
        isPreview: false
      )
    )
    let second = try #require(
      IdleScreenSaverView(
        frame: NSRect(x: 0, y: 0, width: 1920, height: 1080),
        isPreview: false
      )
    )

    #expect(first.diagnosticState.instanceIdentifier != second.diagnosticState.instanceIdentifier)
  }

  @Test(
    "window attachment starts animation when the App Extension host omits the traditional callback")
  func windowAttachmentStartsAnimation() throws {
    let view = try #require(
      IdleScreenSaverView(
        frame: NSRect(x: 0, y: 0, width: 640, height: 360),
        isPreview: false
      )
    )
    let window = NSWindow(
      contentRect: view.frame,
      styleMask: .borderless,
      backing: .buffered,
      defer: false
    )

    window.contentView = view
    view.viewDidMoveToWindow()

    #expect(view.diagnosticState.lifecycle == .animating)
  }

  @Test("saver views join and leave the shared aquarium scene clock with their animation")
  func aquariumClockRegistration() throws {
    let clock = IdleScreenAquariumSceneClock()
    let views = try (0..<2).map { _ in
      let view = try #require(
        IdleScreenSaverView(
          frame: NSRect(x: 0, y: 0, width: 640, height: 360),
          isPreview: false
        )
      )
      view.aquariumSceneClock = clock
      return view
    }
    for view in views { view.startAnimation() }
    #expect(clock.consumerCount == 2)
    views[0].stopAnimation()
    #expect(clock.consumerCount == 1)
    views[1].stopAnimation()
    #expect(clock.consumerCount == 0)
  }

  @Test("the saver reads the planted tank from the app-group root when the shared container is on")
  func checkpointURLUsesSharedContainerRoot() throws {
    let view = try #require(
      IdleScreenSaverView(frame: NSRect(x: 0, y: 0, width: 640, height: 360), isPreview: false))
    let root = URL(fileURLWithPath: "/tmp/idlescreen-test-group", isDirectory: true)
    view.sharedPaths = IdleScreenSharedPaths(rootURL: root)
    #expect(
      view.aquariumCheckpointURL()
        == root.appendingPathComponent(IdleScreenSaverAquarium3DHost.checkpointFileName))
  }

  @Test("the 3D tank shows whenever the saver would draw the generative aquarium")
  func aquarium3DPresentationGate() {
    var configuration = IdleScreenConfiguration.default
    configuration.creative.pattern = .aquarium
    configuration.source = .generative
    func present(preview: Bool = false, frame: Bool = false) -> Bool {
      IdleScreenSaverView.shouldPresentAquarium3D(
        isPreview: preview, configuration: configuration, showsAquarium3D: true,
        hasCameraFrame: frame)
    }
    #expect(present())
    #expect(present(frame: true))
    #expect(!present(preview: true))
    configuration.source = .camera
    #expect(present(frame: false))
    #expect(!present(frame: true))
    #expect(!present(preview: true, frame: false))
    #expect(
      !IdleScreenSaverView.shouldPresentAquarium3D(
        isPreview: false, configuration: configuration, showsAquarium3D: false,
        hasCameraFrame: false))
  }

  @Test("initialization produces a visible attached preview frame")
  func initialPreviewFrame() throws {
    let view = try #require(
      IdleScreenSaverView(
        frame: NSRect(x: 0, y: 0, width: 428, height: 260),
        isPreview: true
      )
    )

    #expect(view.diagnosticState.lifecycle == .attached)
    #expect(view.diagnosticState.isPreview)
    #expect(view.diagnosticState.renderedGlyphField.isEmpty)
    let gradient = try #require(
      view.layer?.sublayers?.compactMap { $0 as? CAGradientLayer }.first
    )
    let colors = try #require(gradient.colors as? [CGColor])
    #expect(colors.count == 3)
    #expect(colors[0] == colors[2])
    #expect(colors[1] == NSColor.black.cgColor)
    #expect(gradient.startPoint == CGPoint(x: 0, y: 0))
    #expect(gradient.endPoint == CGPoint(x: 1, y: 1))
  }

  @Test("host lifecycle stops cleanly and can restart after detachment")
  func lifecycleRestart() throws {
    let view = try #require(
      IdleScreenSaverView(
        frame: NSRect(x: 0, y: 0, width: 1920, height: 1080),
        isPreview: false
      )
    )

    view.startAnimation()
    #expect(view.diagnosticState.lifecycle == .animating)

    view.stopAnimation()
    #expect(view.diagnosticState.lifecycle == .attached)

    view.viewDidMoveToWindow()
    #expect(view.diagnosticState.lifecycle == .detached)

    view.startAnimation()
    #expect(view.diagnosticState.lifecycle == .animating)
  }

  private func animatingView(wallTime: TimeInterval) throws -> IdleScreenSaverView {
    let view = try #require(
      IdleScreenSaverView(
        frame: NSRect(x: 0, y: 0, width: 640, height: 360),
        isPreview: false,
        cameraClient: nil,
        wallClock: { wallTime }
      ))
    view.startAnimation()
    return view
  }

  private func cycleState(
    _ view: IdleScreenSaverView, elapsed: TimeInterval
  ) throws -> IdleScreenProceduralPatterns.AutoCycleState {
    let offset = try #require(view.rendererAutoCycleOffset)
    return IdleScreenProceduralPatterns.autoCycleState(at: elapsed + offset)
  }

  @Test("the time of day picks where Auto Cycle starts")
  func autoCycleStartFollowsWallClock() throws {
    let first = try animatingView(wallTime: 800_000_010)
    let later = try animatingView(wallTime: 800_000_040)
    defer {
      first.stopAnimation()
      later.stopAnimation()
    }
    #expect(
      try cycleState(first, elapsed: 0).current != cycleState(later, elapsed: 0).current)
  }

  @Test("displays that start seconds apart show the same Auto Cycle slot")
  func autoCycleAgreesAcrossDisplays() throws {
    let start: TimeInterval = 800_000_000
    let first = try animatingView(wallTime: start)
    let second = try animatingView(wallTime: start + 7)
    defer {
      first.stopAnimation()
      second.stopAnimation()
    }
    // 800_000_000 is 20 s into a slot, so 8 s later is inside the crossfade.
    for moment: TimeInterval in [8, 40, 100] {
      let a = try cycleState(first, elapsed: moment)
      let b = try cycleState(second, elapsed: moment - 7)
      #expect(a == b)
    }
    #expect(try cycleState(first, elapsed: 8).blend > 0)
  }

  @Test("a recreated renderer keeps the Auto Cycle offset")
  func autoCycleOffsetSurvivesRendererRecreation() throws {
    let view = try animatingView(wallTime: 800_000_000)
    defer { view.stopAnimation() }
    view.recreateRendererForTest()
    #expect(view.rendererAutoCycleOffset == 800_000_000)
  }

  @Test("layout fills the host bounds without implicit layer animation")
  func layoutMatchesHostBounds() throws {
    let view = try #require(
      IdleScreenSaverView(
        frame: NSRect(x: 0, y: 0, width: 640, height: 360),
        isPreview: true
      )
    )

    view.layout()

    let gradient = try #require(view.layer?.sublayers?.compactMap { $0 as? CAGradientLayer }.first)
    #expect(gradient.frame == view.bounds)
    #expect(gradient.animationKeys()?.isEmpty != false)
  }

  @Test("Pixel Materials configuration is identical and stop releases its scene")
  func pixelMaterialsLifecycle() throws {
    var configuration = IdleScreenConfiguration.default
    configuration.creative.pattern = .pixelMaterials
    configuration.materials = .init(
      material: .mixed,
      terrainFamily: .terraces,
      seed: 808,
      basinCount: 4,
      cellScale: 2
    )
    let coordinator = IdleScreenPixelMaterialsSceneCoordinator()
    let view = try #require(
      IdleScreenSaverView(
        frame: NSRect(x: 0, y: 0, width: 640, height: 360),
        isPreview: false,
        cameraClient: nil,
        configuration: configuration,
        pixelMaterialsCoordinator: coordinator
      ))

    #expect(view.rendererConfiguration.patternRawValue == "pixelMaterials")
    #expect(view.rendererConfiguration.pixelMaterialsSettings.material == .mixed)
    #expect(view.rendererConfiguration.pixelMaterialsSettings.terrainStyle == .terraces)
    #expect(view.rendererConfiguration.pixelMaterialsSettings.seed == 808)
    #expect(view.rendererConfiguration.pixelMaterialsSettings.basinCount == 4)
    #expect(coordinator.consumerCount == 1)

    view.startAnimation()
    view.animateOneFrame()
    view.stopAnimation()

    #expect(coordinator.consumerCount == 0)
    #expect(coordinator.activeSceneCount == 0)
  }

  @Test("a render frame resolves its effective configuration once")
  func rendererConfigurationResolvedOncePerFrame() throws {
    let view = try #require(
      IdleScreenSaverView(
        frame: NSRect(x: 0, y: 0, width: 640, height: 360),
        isPreview: false,
        cameraClient: nil,
        configuration: .default
      ))
    #expect(view.rendererConfigurationResolutionCountForOneTestFrame() == 1)
  }

  @Test("AgentSignal presentation expires independently of renderer and camera lifetimes")
  func agentSignalPresentationExpires() throws {
    let root = FileManager.default.temporaryDirectory
      .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    let now = Date(timeIntervalSince1970: 1_786_295_958)
    let store = IdleScreenAgentSignalStore(
      fileURL: root.appending(path: "AgentSignals/inbox-v1.json")
    )
    let signal = try IdleScreenAgentSignal.validated(
      provider: .codex,
      sessionID: "session-1",
      eventID: "event-1",
      state: .needsAttention,
      title: "Codex needs attention",
      message: "Approve the next step",
      temporaryLookID: nil,
      priority: 50,
      createdAt: now,
      expiresAt: now.addingTimeInterval(2),
      acknowledgedAt: nil,
      nonce: "nonce-1",
      validatedAt: now
    )
    _ = try store.apply(.set(signal), at: now)
    var configuration = IdleScreenConfiguration.default
    configuration.agentIntegration.codexEnabled = true
    var clock = now
    let view = try #require(
      IdleScreenSaverView(
        frame: NSRect(x: 0, y: 0, width: 640, height: 360),
        isPreview: false,
        cameraClient: nil,
        configuration: configuration,
        agentSignalStore: store,
        agentClock: { clock }
      ))

    view.startAnimation()
    view.animateOneFrame()
    #expect(view.agentOverlayPresentation?.title == "Codex needs attention")
    #expect(view.agentOverlayApplicationCount == 1)
    #expect(view.isAccessibilityElement())
    #expect(view.accessibilityLabel()?.contains("Codex needs attention") == true)

    clock = now.addingTimeInterval(2)
    view.animateOneFrame()
    #expect(view.agentOverlayPresentation == nil)
    #expect(view.agentOverlayApplicationCount == 2)
    #expect(!view.isAccessibilityElement())
    #expect(view.accessibilityLabel() == nil)
    view.animateOneFrame()
    #expect(view.agentOverlayApplicationCount == 2)
    #expect(view.diagnosticState.lifecycle == .animating)
    view.stopAnimation()
  }

  @Test("unchanged AgentSignal presentation is applied once while layout remains live")
  func unchangedAgentSignalPresentationIsNotReappliedPerFrame() throws {
    let root = FileManager.default.temporaryDirectory
      .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    let now = Date(timeIntervalSince1970: 1_786_295_958)
    let store = IdleScreenAgentSignalStore(
      fileURL: root.appending(path: "AgentSignals/inbox-v1.json")
    )
    let signal = try IdleScreenAgentSignal.validated(
      provider: .codex,
      sessionID: "stable-session",
      eventID: "stable-event",
      state: .needsAttention,
      title: "Codex needs attention",
      message: "Approve the next step",
      temporaryLookID: nil,
      priority: 50,
      createdAt: now,
      expiresAt: now.addingTimeInterval(60),
      acknowledgedAt: nil,
      nonce: "stable-nonce",
      validatedAt: now
    )
    _ = try store.apply(.set(signal), at: now)
    var configuration = IdleScreenConfiguration.default
    configuration.agentIntegration.codexEnabled = true
    let view = try #require(
      IdleScreenSaverView(
        frame: NSRect(x: 0, y: 0, width: 640, height: 360),
        isPreview: false,
        cameraClient: nil,
        configuration: configuration,
        agentSignalStore: store,
        agentClock: { now }
      ))

    #expect(view.agentOverlayApplicationCount == 1)
    view.startAnimation()
    for _ in 0..<90 {
      view.animateOneFrame()
    }
    #expect(view.agentOverlayApplicationCount == 1)

    view.setFrameSize(NSSize(width: 900, height: 500))
    view.layout()
    #expect(view.agentOverlayApplicationCount == 1)
    view.stopAnimation()
  }

  private func agentSignal(
    _ provider: IdleScreenAgentProvider,
    _ state: IdleScreenAgentSignalState,
    at now: Date,
    expiresIn lifetime: TimeInterval = 120
  ) throws -> IdleScreenAgentSignal {
    try IdleScreenAgentSignal.validated(
      provider: provider,
      sessionID: "\(provider.rawValue)-session",
      eventID: "\(provider.rawValue)-\(state.rawValue)",
      state: state,
      title: nil,
      message: nil,
      temporaryLookID: nil,
      priority: 10,
      createdAt: now,
      expiresAt: now.addingTimeInterval(lifetime),
      acknowledgedAt: nil,
      nonce: "\(provider.rawValue)-nonce",
      validatedAt: now
    )
  }

  @Test("two live agents become two sprites for the shared renderer")
  func agentSignalsBecomeSprites() throws {
    let root = FileManager.default.temporaryDirectory
      .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    let now = Date(timeIntervalSince1970: 1_786_295_958)
    let store = IdleScreenAgentSignalStore(
      fileURL: root.appending(path: "AgentSignals/inbox-v1.json")
    )
    _ = try store.apply(.set(try agentSignal(.codex, .needsAttention, at: now)), at: now)
    _ = try store.apply(.set(try agentSignal(.claude, .working, at: now)), at: now)
    var configuration = IdleScreenConfiguration.default
    configuration.agentIntegration.codexEnabled = true
    configuration.agentIntegration.claudeEnabled = true
    let view = try #require(
      IdleScreenSaverView(
        frame: NSRect(x: 0, y: 0, width: 640, height: 360),
        isPreview: false,
        cameraClient: nil,
        configuration: configuration,
        agentSignalStore: store,
        agentClock: { now }
      ))

    let sprites = view.rendererConfiguration.agentSprites
    #expect(sprites.count == 2)
    #expect(Set(sprites.map(\.kind)) == [.codex, .claude])
    #expect(sprites.first?.kind == .codex)
    #expect(sprites.first?.state == .needsAttention)
    #expect(sprites.allSatisfy { $0.startedAt == now })
    #expect(view.agentOverlayPresentation?.provider == .codex)
    #expect(view.isAccessibilityElement())
  }

  @Test("a transient inbox failure clears sprites and they return at the next scheduled poll")
  func agentSpritesRecoverAfterTransientFailure() throws {
    let root = FileManager.default.temporaryDirectory
      .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    let now = Date(timeIntervalSince1970: 1_786_295_958)
    let fileURL = root.appending(path: "AgentSignals/inbox-v1.json")
    let store = IdleScreenAgentSignalStore(fileURL: fileURL)
    _ = try store.apply(.set(try agentSignal(.codex, .needsAttention, at: now)), at: now)
    let healthy = try Data(contentsOf: fileURL)
    var configuration = IdleScreenConfiguration.default
    configuration.agentIntegration.codexEnabled = true
    var clock = now
    let view = try #require(
      IdleScreenSaverView(
        frame: NSRect(x: 0, y: 0, width: 640, height: 360),
        isPreview: false,
        cameraClient: nil,
        configuration: configuration,
        agentSignalStore: store,
        agentClock: { clock }
      ))
    view.startAnimation()
    view.animateOneFrame()
    #expect(view.rendererConfiguration.agentSprites.count == 1)

    try Data("not json".utf8).write(to: fileURL)
    clock = now.addingTimeInterval(5)
    view.animateOneFrame()
    #expect(view.rendererConfiguration.agentSprites.isEmpty)

    try healthy.write(to: fileURL)
    clock = now.addingTimeInterval(10)
    view.animateOneFrame()
    #expect(view.rendererConfiguration.agentSprites.count == 1)
    #expect(view.agentOverlayPresentation?.provider == .codex)
    view.stopAnimation()
  }

  @Test("sprites obey the presentation policy gates")
  func agentSpritesObeyPolicy() throws {
    let root = FileManager.default.temporaryDirectory
      .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    let now = Date(timeIntervalSince1970: 1_786_295_958)
    let store = IdleScreenAgentSignalStore(
      fileURL: root.appending(path: "AgentSignals/inbox-v1.json")
    )
    _ = try store.apply(.set(try agentSignal(.codex, .done, at: now)), at: now)
    _ = try store.apply(.set(try agentSignal(.claude, .error, at: now)), at: now)
    var configuration = IdleScreenConfiguration.default
    configuration.agentIntegration.codexEnabled = true
    configuration.agentIntegration.claudeEnabled = true
    configuration.agentIntegration.stateVisuals.error = .hidden
    let view = try #require(
      IdleScreenSaverView(
        frame: NSRect(x: 0, y: 0, width: 640, height: 360),
        isPreview: false,
        cameraClient: nil,
        configuration: configuration,
        agentSignalStore: store,
        agentClock: { now }
      ))
    #expect(view.rendererConfiguration.agentSprites.map(\.kind) == [.codex])

    let quiet = IdleScreenConfiguration.default
    let silentView = try #require(
      IdleScreenSaverView(
        frame: NSRect(x: 0, y: 0, width: 640, height: 360),
        isPreview: false,
        cameraClient: nil,
        configuration: quiet,
        agentSignalStore: store,
        agentClock: { now }
      ))
    #expect(silentView.rendererConfiguration.agentSprites.isEmpty)
  }

  @Test("quiet hours suppress the sprites end to end and lift when the window passes")
  func agentSpritesObeyQuietHours() throws {
    let now = Date(timeIntervalSince1970: 1_786_295_958)
    let parts = Calendar.current.dateComponents([.hour, .minute], from: now)
    let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    let signals: (IdleScreenAgentSignalStore, Date) throws -> Void = { store, now in
      _ = try store.apply(.set(try agentSignal(.codex, .working, at: now)), at: now)
    }

    let (inside, insideRoot) = try agentView(
      {
        $0.agentIntegration.codexEnabled = true
        $0.agentIntegration.quietHours = .init(
          startMinute: (minute + 1_440 - 5) % 1_440, endMinute: (minute + 5) % 1_440)
      }, signals: signals)
    defer { try? FileManager.default.removeItem(at: insideRoot) }
    #expect(inside.rendererConfiguration.agentSprites.isEmpty)
    #expect(inside.agentOverlayPresentation == nil)

    let (outside, outsideRoot) = try agentView(
      {
        $0.agentIntegration.codexEnabled = true
        $0.agentIntegration.quietHours = .init(
          startMinute: (minute + 10) % 1_440, endMinute: (minute + 20) % 1_440)
      }, signals: signals)
    defer { try? FileManager.default.removeItem(at: outsideRoot) }
    #expect(outside.rendererConfiguration.agentSprites.count == 1)

    let (everQuiet, everRoot) = try agentView(
      {
        $0.agentIntegration.codexEnabled = true
        $0.agentIntegration.quietHours = .init(startMinute: minute, endMinute: minute)
      }, signals: signals)
    defer { try? FileManager.default.removeItem(at: everRoot) }
    #expect(everQuiet.rendererConfiguration.agentSprites.count == 1)
  }

  private func agentView(
    _ configure: (inout IdleScreenConfiguration) -> Void,
    signals: (IdleScreenAgentSignalStore, Date) throws -> Void
  ) throws -> (view: IdleScreenSaverView, root: URL) {
    let root = FileManager.default.temporaryDirectory
      .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    let now = Date(timeIntervalSince1970: 1_786_295_958)
    let store = IdleScreenAgentSignalStore(
      fileURL: root.appending(path: "AgentSignals/inbox-v1.json")
    )
    try signals(store, now)
    var configuration = IdleScreenConfiguration.default
    configure(&configuration)
    let view = try #require(
      IdleScreenSaverView(
        frame: NSRect(x: 0, y: 0, width: 640, height: 360),
        isPreview: false,
        cameraClient: nil,
        configuration: configuration,
        agentSignalStore: store,
        agentClock: { now }
      ))
    return (view, root)
  }

  @Test("VoiceOver hears every live agent, not just the strongest")
  func accessibilityJoinsBothAgents() throws {
    let (view, root) = try agentView(
      {
        $0.agentIntegration.codexEnabled = true
        $0.agentIntegration.claudeEnabled = true
      },
      signals: { store, now in
        _ = try store.apply(.set(try agentSignal(.codex, .needsAttention, at: now)), at: now)
        _ = try store.apply(.set(try agentSignal(.claude, .working, at: now)), at: now)
      })
    defer { try? FileManager.default.removeItem(at: root) }
    let label = try #require(view.accessibilityLabel())
    #expect(label.contains("Codex needs attention"))
    #expect(label.contains("Claude is working"))
  }

  @Test("the temporary look comes from the agent that passed the policy")
  func temporaryLookFollowsThePresentedAgent() throws {
    let claudeLook = UUID()
    let codexLook = UUID()
    var source = IdleScreenConfiguration.default
    source.appearance.palette = "Ocean"
    var withLooks = try source.savingCurrentLook(id: claudeLook, named: "Ocean")
    withLooks.appearance.palette = "Phosphor"
    withLooks = try withLooks.savingCurrentLook(id: codexLook, named: "Phosphor")
    withLooks.appearance.palette = "Ember"
    withLooks.agentIntegration.codexEnabled = false
    withLooks.agentIntegration.claudeEnabled = true
    let durable = withLooks

    let (view, root) = try agentView(
      { $0 = durable },
      signals: { store, now in
        func signal(
          _ provider: IdleScreenAgentProvider, _ state: IdleScreenAgentSignalState,
          look: UUID, priority: Int
        ) throws -> IdleScreenAgentSignal {
          try IdleScreenAgentSignal.validated(
            provider: provider, sessionID: "\(provider.rawValue)-session",
            eventID: "\(provider.rawValue)-\(state.rawValue)", state: state,
            title: nil, message: nil, temporaryLookID: look, priority: priority,
            createdAt: now, expiresAt: now.addingTimeInterval(120), acknowledgedAt: nil,
            nonce: "\(provider.rawValue)-nonce", validatedAt: now)
        }
        _ = try store.apply(
          .set(try signal(.codex, .error, look: codexLook, priority: 90)), at: now)
        _ = try store.apply(
          .set(try signal(.claude, .working, look: claudeLook, priority: 10)), at: now)
      })
    defer { try? FileManager.default.removeItem(at: root) }
    #expect(view.agentOverlayPresentation?.provider == .claude)
    #expect(view.rendererConfiguration.palette == "Ocean")
  }

  @Test("the layer fallback names the agents because the sprites are not presented")
  func layerFallbackShowsAgentStatus() throws {
    let (view, root) = try agentView(
      {
        $0.agentIntegration.codexEnabled = true
        $0.agentIntegration.claudeEnabled = true
      },
      signals: { store, now in
        _ = try store.apply(.set(try agentSignal(.codex, .needsAttention, at: now)), at: now)
        _ = try store.apply(.set(try agentSignal(.claude, .working, at: now)), at: now)
      })
    defer { try? FileManager.default.removeItem(at: root) }
    view.startAnimation()
    view.animateOneFrame()
    defer { view.stopAnimation() }
    let showsFallback = !view.diagnosticState.renderedGlyphField.isEmpty
    if showsFallback {
      let text = try #require(view.agentFallbackText)
      #expect(text == view.accessibilityLabel())
      #expect(text.contains("Codex needs attention") && text.contains("Claude is working"))
    } else {
      #expect(view.agentFallbackText == nil)
    }
  }
}

@MainActor
@Suite("Screen saver dims at night")
struct IdleScreenSaverDimTests {
  private final class Clock {
    var now = Clock.at(12, 0)

    static func at(_ hour: Int, _ minute: Int) -> Date {
      let day = Date(timeIntervalSince1970: 1_800_000_000)
      return Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day) ?? day
    }
  }

  private final class FakeSurface: IdleScreenSaverAquarium3DSurface {
    let hostView = NSView()
    var onProcessTerminated: (@MainActor () -> Void)?
    func load(sceneURL: URL) async throws {}
    func restoreCheckpoint(_ data: Data) async throws {}
    func present(_ presentation: IdleScreenAquariumWebSurface.Presentation) async throws {}
    func applyPerformance(_ performance: IdleScreenSaverAquarium3DPerformance) async throws {}
    func resume() async throws {}
    func pause() async throws {}
    func holdStill() async throws {}
    func releaseResources() { hostView.removeFromSuperview() }
  }

  private static let night = IdleScreenDailyWindow(startMinute: 1_320, endMinute: 420)

  private func makeView(
    _ clock: Clock,
    window: IdleScreenDailyWindow? = night,
    configure: (inout IdleScreenConfiguration) -> Void = { _ in },
    coordinator: DisplaySceneCoordinator? = nil,
    hostFrame: DisplayTopology.Rect? = nil,
    backingScale: @escaping (NSWindow?) -> CGFloat = { _ in 2 }
  ) throws -> IdleScreenSaverView {
    var configuration = IdleScreenConfiguration.default
    configuration.dimWindow = window
    configure(&configuration)
    let view = try #require(
      IdleScreenSaverView(
        frame: NSRect(x: 0, y: 0, width: 640, height: 360),
        isPreview: false,
        cameraClient: nil,
        configuration: configuration,
        displayCoordinator: coordinator,
        displayHostFrame: hostFrame,
        agentClock: { clock.now },
        backingScaleProvider: backingScale
      ))
    view.reduceMotionProvider = { false }
    return view
  }

  private static func display(
    _ id: String, x: Double, y: Double = 0, width: Double = 640, height: Double = 360,
    primary: Bool
  ) -> DisplayTopology.Display {
    .init(
      persistentIdentifier: .init(rawValue: id),
      logicalFrame: .init(x: x, y: y, width: width, height: height),
      nativePixelSize: .init(width: Int(width), height: Int(height)),
      backingScale: 1,
      rotationDegrees: 0,
      refreshRateRange: .init(minimumHz: 60, maximumHz: 60, currentHz: 60),
      safeAreaInsets: .zero,
      isPrimary: primary,
      mirrorTargetIdentifier: nil)
  }

  private static func coordinator(_ topology: DisplayTopology) -> DisplaySceneCoordinator {
    DisplaySceneCoordinator(
      notificationCenter: NotificationCenter(),
      notificationName: .init("idlescreen-dim-test"),
      readTopology: { topology })
  }

  private static func focusing(
    _ identifier: String, _ treatment: DisplayQuietTreatment
  ) -> DisplaySceneSettings {
    .init(
      policy: .focusDisplay, focalDisplayIdentifier: .init(rawValue: identifier),
      quietTreatment: treatment)
  }

  private func fade(_ view: IdleScreenSaverView) -> CAAnimation? {
    view.dimLayer.animation(forKey: IdleScreenSaverView.dimFadeKey)
  }

  private func isOnTop(_ view: IdleScreenSaverView) -> Bool {
    let others = (view.layer?.sublayers ?? []).filter { $0 !== view.dimLayer }
    return view.dimLayer.superlayer === view.layer
      && others.allSatisfy { $0.zPosition < view.dimLayer.zPosition }
  }

  @Test("a saver that starts inside the window is dark on its first frame, with no fade")
  func darkOnFirstFrame() throws {
    let clock = Clock()
    clock.now = Clock.at(23, 0)
    let view = try makeView(clock)
    #expect(view.dimLayer.opacity == 0.6)
    #expect(view.dimLayer.backgroundColor == NSColor.black.cgColor)
    #expect(view.dimLayer.frame == view.bounds)
    #expect(fade(view) == nil)
    view.startAnimation()
    defer { view.stopAnimation() }
    #expect(view.dimLayer.opacity == 0.6)
    #expect(fade(view) == nil)
    #expect(isOnTop(view))
  }

  @Test("the window starting and ending mid-session fades, and quiet ticks leave the layer alone")
  func fadesAtTheWindowEdges() throws {
    let clock = Clock()
    clock.now = Clock.at(21, 59)
    let view = try makeView(clock)
    view.startAnimation()
    defer { view.stopAnimation() }
    view.animateOneFrame()
    #expect(view.dimLayer.opacity == 0)

    clock.now = Clock.at(22, 0)
    view.animateOneFrame()
    #expect(view.dimLayer.opacity == 0.6)
    #expect(fade(view)?.duration == 2)

    view.dimLayer.removeAnimation(forKey: IdleScreenSaverView.dimFadeKey)
    view.dimLayer.opacity = 0.3
    clock.now = Clock.at(6, 59)
    view.animateOneFrame()
    #expect(view.dimLayer.opacity == 0.3)
    #expect(fade(view) == nil)

    clock.now = Clock.at(7, 0)
    view.animateOneFrame()
    #expect(view.dimLayer.opacity == 0)
    #expect(fade(view)?.duration == 2)
  }

  @Test("Reduce Motion switches without a fade")
  func reduceMotionSwitches() throws {
    let clock = Clock()
    let view = try makeView(clock)
    view.reduceMotionProvider = { true }
    view.startAnimation()
    defer { view.stopAnimation() }
    clock.now = Clock.at(23, 0)
    view.animateOneFrame()
    #expect(view.dimLayer.opacity == 0.6)
    #expect(fade(view) == nil)
    clock.now = Clock.at(12, 0)
    view.animateOneFrame()
    #expect(view.dimLayer.opacity == 0)
    #expect(fade(view) == nil)
  }

  @Test("no window and equal times never dim")
  func offAndEmpty() throws {
    let clock = Clock()
    clock.now = Clock.at(23, 0)
    #expect(try makeView(clock, window: nil).dimLayer.opacity == 0)
    #expect(
      try makeView(clock, window: .init(startMinute: 1_380, endMinute: 1_380)).dimLayer.opacity
        == 0)
  }

  @Test("the web tank is dimmed too, above its view and the agent status")
  func webTankDims() throws {
    let clock = Clock()
    let view = try makeView(clock) { $0.creative.pattern = .aquarium }
    let surface = FakeSurface()
    view.aquarium3D = IdleScreenSaverAquarium3DHost(
      makeSurface: { surface },
      sceneURL: { URL(fileURLWithPath: "/nonexistent/scene.html") },
      performance: { .plugged },
      observePower: { _ in {} },
      reduceMotion: { false },
      observeReduceMotion: { _ in {} })
    view.startAnimation()
    defer { view.stopAnimation() }
    view.animateOneFrame()
    #expect(view.aquarium3D.isPresenting)
    #expect(surface.hostView.superview === view)
    #expect(view.dimLayer.opacity == 0)

    clock.now = Clock.at(23, 0)
    view.animateOneFrame()
    #expect(view.aquarium3D.isPresenting)
    #expect(view.animationTimeInterval == 0.25)
    #expect(view.dimLayer.opacity == 0.6)
    #expect(isOnTop(view))
    #expect((surface.hostView.layer?.zPosition ?? 0) < view.dimLayer.zPosition)
  }

  @Test(
    "quiet displays aren't dimmed again, and the focus display still is",
    arguments: [DisplayQuietTreatment.black, .subdued])
  func quietDisplaysStayAsTheyAre(treatment: DisplayQuietTreatment) throws {
    let topology = try DisplayTopology(displays: [
      Self.display("focus", x: 0, primary: true), Self.display("quiet", x: 640, primary: false),
    ])
    let clock = Clock()
    clock.now = Clock.at(23, 0)
    for (x, expected) in [(0.0, Float(0.6)), (640.0, Float(0))] {
      let coordinator = Self.coordinator(topology)
      let view = try makeView(
        clock,
        configure: { $0.display = Self.focusing("focus", treatment) },
        coordinator: coordinator,
        hostFrame: .init(x: x, y: 0, width: 640, height: 360))
      view.startAnimation()
      view.animateOneFrame()
      #expect(view.dimLayer.opacity == expected)
      view.stopAnimation()
    }
  }

  @Test("a quiet display is never dimmed once its window says which display it is on")
  func quietDisplayInAWindowStartsUndimmed() throws {
    let clock = Clock()
    clock.now = Clock.at(23, 0)
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 640, height: 360),
      styleMask: .borderless,
      backing: .buffered,
      defer: false
    )
    // The view reads the screen the window is on, or the window itself on a Mac with none.
    // The topology is built from the same answer, so this doesn't depend on real displays.
    let frame = window.screen?.frame ?? window.frame
    let topology = try DisplayTopology(displays: [
      Self.display("focus", x: frame.maxX + 10_000, primary: true),
      Self.display(
        "quiet", x: frame.minX, y: frame.minY, width: frame.width, height: frame.height,
        primary: false),
    ])
    let view = try makeView(
      clock,
      configure: { $0.display = Self.focusing("focus", .subdued) },
      coordinator: Self.coordinator(topology))

    window.contentView = view
    view.viewDidMoveToWindow()
    view.startAnimation()
    defer { view.stopAnimation() }
    #expect(view.diagnosticState.sceneRole == "quiet-subdued")
    #expect(view.dimLayer.opacity == 0)

    view.animateOneFrame()
    #expect(view.dimLayer.opacity == 0)
    #expect(fade(view) == nil)
  }

  @Test(
    "a display that turns quiet as the window closes, or during the fade after it, clears at once",
    arguments: [true, false])
  func turningQuietEndsTheFade(sameTick: Bool) throws {
    let root = FileManager.default.temporaryDirectory
      .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = IdleScreenConfigurationStore(fileURL: root.appending(path: "configuration.json"))
    var configuration = IdleScreenConfiguration.default
    configuration.revision = 1
    configuration.dimWindow = Self.night
    configuration.display = Self.focusing("here", .subdued)
    try store.write(configuration)
    let topology = try DisplayTopology(displays: [
      Self.display("other", x: 0, primary: true), Self.display("here", x: 640, primary: false),
    ])
    let clock = Clock()
    clock.now = Clock.at(6, 59)
    let view = try makeView(
      clock,
      configure: { $0 = configuration },
      coordinator: Self.coordinator(topology),
      hostFrame: .init(x: 640, y: 0, width: 640, height: 360))
    view.configurationMonitor = IdleScreenConfigurationMonitor(store: store, pollingInterval: 0)
    view.startAnimation()
    defer { view.stopAnimation() }
    view.animateOneFrame()
    #expect(view.dimLayer.opacity == 0.6)

    clock.now = Clock.at(7, 0)
    if !sameTick {
      view.animateOneFrame()
      #expect(fade(view)?.duration == 2)
      view.animateOneFrame()
      #expect(fade(view) != nil)
    }
    configuration.revision = 2
    configuration.display = Self.focusing("other", .subdued)
    try store.write(configuration)
    view.animateOneFrame()
    #expect(view.diagnosticState.sceneRole == "quiet-subdued")
    #expect(view.dimLayer.opacity == 0)
    #expect(fade(view) == nil)
  }

  @Test("a display that stops being quiet inside the window dims at once, and the edge still fades")
  func roleChangeSwitchesWithoutAFade() throws {
    let root = FileManager.default.temporaryDirectory
      .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = IdleScreenConfigurationStore(fileURL: root.appending(path: "configuration.json"))
    var configuration = IdleScreenConfiguration.default
    configuration.revision = 1
    configuration.dimWindow = Self.night
    configuration.display = Self.focusing("focus", .subdued)
    try store.write(configuration)
    let topology = try DisplayTopology(displays: [
      Self.display("focus", x: 0, primary: true), Self.display("quiet", x: 640, primary: false),
    ])
    let clock = Clock()
    clock.now = Clock.at(23, 0)
    let view = try makeView(
      clock,
      configure: { $0 = configuration },
      coordinator: Self.coordinator(topology),
      hostFrame: .init(x: 640, y: 0, width: 640, height: 360))
    view.configurationMonitor = IdleScreenConfigurationMonitor(store: store, pollingInterval: 0)
    view.startAnimation()
    defer { view.stopAnimation() }
    view.animateOneFrame()
    #expect(view.dimLayer.opacity == 0)

    configuration.revision = 2
    configuration.display = Self.focusing("quiet", .subdued)
    try store.write(configuration)
    view.animateOneFrame()
    #expect(view.dimLayer.opacity == 0.6)
    #expect(fade(view) == nil)

    clock.now = Clock.at(7, 0)
    view.animateOneFrame()
    #expect(view.dimLayer.opacity == 0)
    #expect(fade(view)?.duration == 2)
  }

  @Test("turning the setting on and off applies with the configuration refresh")
  func followsConfigurationRefresh() throws {
    let root = FileManager.default.temporaryDirectory
      .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    let store = IdleScreenConfigurationStore(fileURL: root.appending(path: "configuration.json"))
    var configuration = IdleScreenConfiguration.default
    configuration.revision = 1
    try store.write(configuration)
    let clock = Clock()
    clock.now = Clock.at(23, 0)
    let view = try makeView(clock, window: nil)
    view.configurationMonitor = IdleScreenConfigurationMonitor(store: store, pollingInterval: 0)
    view.startAnimation()
    defer { view.stopAnimation() }
    #expect(view.dimLayer.opacity == 0)

    configuration.revision = 2
    configuration.dimWindow = Self.night
    try store.write(configuration)
    view.animateOneFrame()
    #expect(view.dimLayer.opacity == 0.6)
    #expect(fade(view) != nil)

    configuration.revision = 3
    configuration.dimWindow = nil
    try store.write(configuration)
    view.animateOneFrame()
    #expect(view.dimLayer.opacity == 0)
  }

  @Test("the layer follows resizes and backing scale")
  func followsResizeAndScale() throws {
    let clock = Clock()
    var scale: CGFloat = 1
    let view = try makeView(clock, backingScale: { _ in scale })
    view.setFrameSize(NSSize(width: 900, height: 500))
    view.layout()
    #expect(view.dimLayer.frame == view.bounds)
    #expect(view.dimLayer.contentsScale == 1)
    scale = 2
    view.viewDidChangeBackingProperties()
    #expect(view.dimLayer.contentsScale == 2)
  }
}
