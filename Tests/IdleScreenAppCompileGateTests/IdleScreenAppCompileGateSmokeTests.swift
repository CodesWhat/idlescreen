import AppKit
import Foundation
import IdleScreenCore
import IdleScreenDisplay
import IdleScreenRenderer
import IdleScreenSystem
import SwiftUI
import Testing

@Suite("Companion source compile gate")
struct IdleScreenAppCompileGateSmokeTests {
  @Test("Studio and the saver agree on the camera treatment and display view")
  func presentationBridge() {
    var config = IdleScreenConfiguration.default
    config.source = .camera
    for style in IdleScreenCameraStyle.allCases {
      config.creative.cameraStyle = style
      let mapped = IdleScreenRendererConfigurationBridge.configuration(for: config, assignment: nil)
      #expect(String(describing: mapped.cameraTreatment) == style.rawValue)
    }
    config.creative.aquarium.view = .follow
    config.creative.aquarium.secondary = .glyphs
    config.creative.aquarium.shrimpID = "shrimp-1"
    #expect(config.creative.aquarium.presentation(isPrimary: true).view == "follow")
    #expect(
      config.creative.aquarium.presentation(isPrimary: false)
        == .init(view: "glyphs", shrimpID: "shrimp-1"))
  }

  @MainActor
  @Test("partial native resize requests preserve the valid dimension")
  func previewWindowPartialResize() {
    let current = CGSize(width: 1200, height: 800)
    for (proposed, expected) in [
      (CGSize(width: 1600, height: CGFloat.nan), CGSize(width: 1600, height: 800)),
      (CGSize(width: CGFloat.nan, height: 1000), CGSize(width: 1200, height: 1000)),
      (CGSize(width: CGFloat.infinity, height: 700), CGSize(width: 1200, height: 700)),
      (CGSize(width: 1050, height: -1), CGSize(width: 1050, height: 800)),
      (CGSize(width: 500, height: CGFloat.nan), CGSize(width: 900, height: 800)),
    ] {
      #expect(
        IdleScreenAppDelegate.constrainedPreviewContentSize(
          proposed: proposed, current: current, previewAspectRatio: 16.0 / 9) == expected)
    }
  }

  @MainActor
  @Test("window resize keeps the proposed width and height independent of the display")
  func previewWindowFreeResize() {
    for ratio in [16.0 / 9, 9.0 / 16, 21.0 / 9] {
      let content = IdleScreenAppDelegate.constrainedPreviewContentSize(
        proposed: CGSize(width: 1_200, height: 800),
        current: CGSize(width: 1_040, height: 680),
        previewAspectRatio: ratio
      )
      #expect(content == CGSize(width: 1_200, height: 800))
    }
  }

  @MainActor
  @Test("small window proposals clamp each dimension without changing their other dimension")
  func previewWindowMinimumSize() {
    let content = IdleScreenAppDelegate.constrainedPreviewContentSize(
      proposed: CGSize(width: 500, height: 800),
      current: CGSize(width: 1_200, height: 800),
      previewAspectRatio: 9.0 / 16
    )
    #expect(content == CGSize(width: 900, height: 800))
  }

  @Test("switching preview displays keeps saved window geometry intact")
  func previewWindowNormalization() {
    for ratio in [16.0 / 9, 9.0 / 16, 21.0 / 9] {
      let content = IdleScreenPreviewWindowGeometry.normalizedContentSize(
        current: CGSize(width: 1_200, height: 900),
        previewAspectRatio: ratio
      )
      #expect(content == CGSize(width: 1_200, height: 900))
    }
  }

  @Test("all workbench destinations are available")
  func companionSourcesAreLinked() {
    #expect(
      Destination.allCases.map(\.rawValue) == [
        "Scene", "Aquarium", "Displays", "Agents", "Settings",
      ])
  }

  @Test("the entire preview fits landscape, portrait and ultrawide displays")
  func previewFitsDisplay() {
    let available = CGSize(width: 600, height: 400)
    for ratio in [16.0 / 9, 9.0 / 16, 21.0 / 9] {
      let fitted = IdleScreenPreviewWindowGeometry.fittedPreviewSize(
        inside: available, aspectRatio: ratio)
      #expect(fitted.width <= available.width && fitted.height <= available.height)
      #expect(abs(fitted.width / fitted.height - ratio) < 0.000_001)
      #expect(fitted.width == available.width || fitted.height == available.height)
    }
    #expect(
      IdleScreenPreviewWindowGeometry.fittedPreviewSize(inside: available, aspectRatio: .nan)
        == .zero)
    #expect(
      IdleScreenPreviewWindowGeometry.fittedPreviewSize(inside: .zero, aspectRatio: 16.0 / 9)
        == .zero)
  }

  @MainActor
  @Test(
    "inspector and library preferences survive a relaunch without restoring transient setup state")
  func workbenchPreferencesSurviveRelaunch() throws {
    let suiteName = "IdleScreenWorkbenchTests.\(UUID().uuidString)"
    let preferences = try #require(UserDefaults(suiteName: suiteName))
    defer { preferences.removePersistentDomain(forName: suiteName) }
    let first = IdleScreenCompanionNavigation(preferences: preferences)
    #expect(!first.isSceneInspectorVisible)
    #expect(first.isInspectorVisible)
    first.isSceneInspectorVisible = true
    first.isInspectorVisible = false
    first.showsSavedLooks = true
    first.previewDisplayIdentifier = .init(rawValue: "external-display")
    first.isSetupDeferred = true
    first.destination = .integrations
    let restored = IdleScreenCompanionNavigation(preferences: preferences)
    #expect(restored.isSceneInspectorVisible)
    #expect(!restored.isInspectorVisible)
    #expect(restored.showsSavedLooks)
    #expect(restored.previewDisplayIdentifier?.rawValue == "external-display")
    #expect(restored.destination == .studio)
    #expect(!restored.isSetupDeferred)
  }

  @Test(
    "a tall saved window fits the available screen without shrinking its width below the minimum")
  func restoredWindowFitsScreen() {
    let fitted = IdleScreenPreviewWindowGeometry.normalizedContentSize(
      current: CGSize(width: 900, height: 2_200), previewAspectRatio: 16.0 / 9,
      availableSize: CGSize(width: 1_400, height: 850))
    #expect(fitted == CGSize(width: 900, height: 850))
    let wide = IdleScreenPreviewWindowGeometry.normalizedContentSize(
      current: CGSize(width: 3_000, height: 700), previewAspectRatio: 9.0 / 16,
      availableSize: CGSize(width: 1_400, height: 850))
    #expect(wide == CGSize(width: 1_400, height: 700))
  }

  @Test("a screen smaller than the workbench does not shrink content below its minimum")
  func smallScreenPreservesWindowMinimum() {
    let fitted = IdleScreenPreviewWindowGeometry.normalizedContentSize(
      current: CGSize(width: 1_200, height: 800), previewAspectRatio: 16.0 / 9,
      availableSize: CGSize(width: 800, height: 500))
    #expect(fitted == IdleScreenPreviewWindowGeometry.absoluteMinimumContentSize)
  }

  @Test("new scenes start full bleed without a dark sky mask")
  func defaultSceneIsFullBleed() {
    #expect(IdleScreenConfiguration.default.creative.framing == .none)
  }

  @Test("the Scroller phrase reaches the renderer only for the Scroller")
  func demoScrollerPhraseBridge() {
    var configuration = IdleScreenConfiguration.default
    configuration.creative.settings.scrollerPhrase = "idle!"
    configuration.creative.pattern = .demoScroller
    #expect(configuration.rendererConfiguration.demoScrollerPhrase == "IDLE!")
    configuration.creative.settings.scrollerPhrase = nil
    #expect(configuration.rendererConfiguration.demoScrollerPhrase == nil)
    configuration.creative.settings.scrollerPhrase = "IDLE"
    configuration.creative.pattern = .matrixRain
    #expect(configuration.rendererConfiguration.demoScrollerPhrase == nil)
  }

  @Test("the Scroller phrase field lays out at a nonzero height")
  @MainActor
  func demoScrollerPhraseFieldLayout() {
    let view = NSHostingView(
      rootView: StudioScrollerPhraseField(phrase: "IDLE", onChange: { _ in })
        .frame(width: 280, height: 60))
    view.setFrameSize(NSSize(width: 280, height: 60))
    view.layoutSubtreeIfNeeded()
    #expect(view.fittingSize.height > 0)
  }

  @Test("the Scroller phrase field cleans typed text and reports the phrase")
  @MainActor
  func demoScrollerPhraseFieldCleaning() {
    let typed = StudioScrollerPhraseField.cleaned("idle@")
    #expect(typed.shown == "IDLE")
    #expect(typed.phrase == "IDLE")
    let cleared = StudioScrollerPhraseField.cleaned("")
    #expect(cleared.shown.isEmpty)
    #expect(cleared.phrase == nil)
  }

  @Test("the Scroller maps to the renderer and carries Reduce Motion")
  func demoScrollerRendererMapping() {
    var configuration = IdleScreenConfiguration.default
    configuration.creative.pattern = .demoScroller
    #expect(configuration.rendererConfiguration.patternRawValue == "demoScroller")
    #expect(configuration.rendererConfiguration.reduceMotion == false)
    #expect(configuration.rendererConfiguration.demoScrollerPhrase == nil)
    #expect(
      configuration.rendererConfiguration(for: nil, reduceMotion: true).reduceMotion == true)
    #expect(IdleScreenCreativePattern.demoScroller.displayName == "Scroller")
    #expect(!IdleScreenCreativePattern.patterns.contains(.demoScroller))
  }

  @Test("Core's Auto Cycle list matches the renderer's")
  func autoCycleListMatchesRenderer() {
    #expect(
      IdleScreenCreativePattern.patterns.map(\.rawValue)
        == IdleScreenProceduralPatterns.patternRawValues)
  }

  @Test("the patterns that are on reach the renderer")
  func autoCycleChoiceRendererMapping() {
    var configuration = IdleScreenConfiguration.default
    configuration.creative.pattern = .autoCycle
    #expect(
      configuration.rendererConfiguration.proceduralSettings.autoCyclePatterns
        == IdleScreenProceduralPatterns.patternRawValues)
    configuration.creative.settings.setAutoCyclePattern(.perlin, included: false)
    #expect(
      configuration.rendererConfiguration.proceduralSettings.autoCyclePatterns
        == Array(IdleScreenProceduralPatterns.patternRawValues.dropFirst()))
  }

  @Test("shared Pixel Materials configuration maps every product input")
  func pixelMaterialsRendererMapping() {
    var configuration = IdleScreenConfiguration.default
    configuration.creative.pattern = .pixelMaterials
    configuration.materials = .init(
      material: .mixed,
      terrainFamily: .caverns,
      seed: 0xA5,
      basinCount: 5,
      basinDepth: 11,
      minimumBasinCapacity: 64,
      channelConnectivity: 0.4,
      channelWidth: 4,
      rockRatio: 0.7,
      soilRatio: 0.3,
      emitterCount: 3,
      emitterPosition: 0.6,
      emitterWidth: 5,
      emitterRate: 4,
      gravity: 0.8,
      cellScale: 1.5,
      waterLateralFlow: 0.6,
      waterEqualization: 0.7,
      waterPressure: 0.2,
      spillRate: 0.5,
      drainRate: 0.3,
      evaporationRate: 0.1,
      obstacleDensity: 0.25,
      palette: .tidal,
      persistence: 0.9,
      phaseDurations: .init(
        quiet: 1,
        filling: 9,
        settled: 3,
        draining: 2
      ),
      regenerationCadence: 15
    )
    let identifier = DisplayTopology.PersistentDisplayIdentifier(
      rawValue: "preview"
    )
    let assignment = DisplaySceneAssignment(
      displayIdentifier: identifier,
      representativeIdentifier: identifier,
      role: .panorama,
      scene: .init(
        identity: .panorama,
        seed: 0x0F,
        epoch: 1,
        bounds: .init(x: 0, y: 0, width: 1, height: 1)
      ),
      viewport: nil,
      ownsFocalElement: true,
      boundaries: []
    )

    let rendered = configuration.rendererConfiguration(for: assignment)
    let settings = rendered.pixelMaterialsSettings

    #expect(rendered.patternRawValue == "pixelMaterials")
    #expect(settings.material == .mixed)
    #expect(settings.terrainStyle == .caverns)
    #expect(settings.seed == 0xA5)
    #expect(settings.basinCount == 5)
    #expect(settings.basinDepth == 11)
    #expect(settings.minimumBasinCapacity == 64)
    #expect(settings.channelConnectivity == 0.4)
    #expect(settings.channelWidth == 4)
    #expect(settings.rockRatio == 0.7)
    #expect(settings.soilRatio == 0.3)
    #expect(settings.emitterCount == 3)
    #expect(settings.emitterPosition == 0.6)
    #expect(settings.emitterWidth == 5)
    #expect(settings.emitterRate == 4)
    #expect(settings.gravity == 0.8)
    #expect(settings.cellScale == 1.5)
    #expect(settings.waterLateralFlow == 0.6)
    #expect(settings.waterEqualization == 0.7)
    #expect(settings.waterPressure == 0.2)
    #expect(settings.spillRate == 0.5)
    #expect(settings.drainRate == 0.3)
    #expect(settings.evaporationRate == 0.1)
    #expect(settings.obstacleDensity == 0.25)
    #expect(settings.paletteRawValue == "tidal")
    #expect(settings.persistence == 0.9)
    #expect(settings.phaseDurations.quiet == 1)
    #expect(settings.phaseDurations.filling == 9)
    #expect(settings.phaseDurations.settled == 3)
    #expect(settings.phaseDurations.draining == 2)
    #expect(settings.regenerationCadence == 15)
    #expect(rendered.sceneSeed == 0x0F)
  }

  @MainActor
  @Test("Studio material mutations normalize and persist one revision each")
  func studioMaterialMutations() {
    let model = IdleScreenAppModel(bundle: Bundle(for: TestBundleMarker.self))
    let initialRevision = model.configuration.revision

    model.updatePixelMaterial(.mixed)
    model.updatePixelMaterials { settings in
      settings.seed = 919
      settings.basinCount = 7
      settings.cellScale = 2
    }

    #expect(model.configuration.materials.material == .mixed)
    #expect(model.configuration.materials.seed == 919)
    #expect(model.configuration.materials.basinCount == 7)
    #expect(model.configuration.materials.cellScale == 2)
    #expect(model.configuration.revision == initialRevision + 2)
  }

  @MainActor
  @Test("agent controls stay in scratch storage and publish one loaded inbox")
  func scratchAgentIntegrationControls() async throws {
    let now = Date(timeIntervalSince1970: 1_786_296_300)
    let fixture = try AgentModelFixture(now: now)
    defer { fixture.removeScratchDirectory() }
    let model = fixture.model

    model.updateAgentIntegration {
      $0.codexEnabled = true
      $0.claudeEnabled = true
      $0.messageTimeout = 45
    }
    #expect(model.configuration.agentIntegration.codexEnabled)
    #expect(model.configuration.agentIntegration.claudeEnabled)
    #expect(model.configuration.agentIntegration.messageTimeout == 45)

    model.agentIntegration.testAgentSignal(for: .codex, at: now)
    #expect(await eventually { model.agentIntegration.activeAgentSignal?.provider == .codex })
    _ = try fixture.store.apply(.recordIgnored(provider: .claude), at: now)
    model.agentIntegration.refreshAgentSignals(at: now.addingTimeInterval(2))
    #expect(await eventually { model.agentIntegration.agentIgnoredEventCounts[.claude] == 1 })

    model.agentIntegration.installAgentHooks(for: .codex)
    model.agentIntegration.installAgentHooks(for: .claude)
    model.agentIntegration.refreshAgentHookInstallationStatus()
    #expect(model.agentIntegration.codexHooksInstalled)
    #expect(model.agentIntegration.claudeHooksInstalled)
    #expect(FileManager.default.fileExists(atPath: fixture.codexSettingsURL.path))
    #expect(FileManager.default.fileExists(atPath: fixture.claudeSettingsURL.path))
    #expect(fixture.codexSettingsURL.path.hasPrefix(fixture.root.path + "/"))
    #expect(fixture.claudeSettingsURL.path.hasPrefix(fixture.root.path + "/"))

    model.agentIntegration.uninstallAgentHooks(for: .codex)
    model.agentIntegration.uninstallAgentHooks(for: .claude)
    model.agentIntegration.refreshAgentHookInstallationStatus()
    #expect(!model.agentIntegration.codexHooksInstalled)
    #expect(!model.agentIntegration.claudeHooksInstalled)

    model.agentIntegration.clearAgentSignals(at: now.addingTimeInterval(3))
    #expect(await eventually { model.agentIntegration.activeAgentSignal == nil })
    #expect(model.agentIntegration.status == "All agent signals cleared.")
  }

  @MainActor
  @Test("Clear repairs a malformed agent inbox and reports success")
  func clearRepairsMalformedInbox() async throws {
    let now = Date(timeIntervalSince1970: 1_786_296_350)
    let fixture = try AgentModelFixture(now: now)
    defer { fixture.removeScratchDirectory() }
    let model = fixture.model
    let inboxURL = fixture.store.fileURL
    try FileManager.default.createDirectory(
      at: inboxURL.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    try Data("{broken".utf8).write(to: inboxURL)
    #expect(throws: (any Error).self) { try fixture.store.read(at: now) }

    model.agentIntegration.clearAgentSignals(at: now.addingTimeInterval(1))

    #expect(model.agentIntegration.status == "All agent signals cleared.")
    let repaired = try fixture.store.read(at: now.addingTimeInterval(2))
    #expect(repaired.signals.isEmpty)
  }

  @MainActor
  @Test("a failed background inbox load retries on the next polling tick")
  func agentSignalRefreshRetries() async throws {
    let now = Date(timeIntervalSince1970: 1_786_296_400)
    let signal = try testSignal(
      provider: .claude,
      eventID: "retry",
      at: now
    )
    let loader = ScriptedAgentInboxLoader(steps: [
      .failure(.expectedFailure),
      .success(
        IdleScreenAgentSignalInbox(
          revision: 8,
          updatedAt: now,
          signals: [signal],
          ignoredEventCounts: [.codex: 3]
        )),
    ])
    let fixture = try AgentModelFixture(now: now, loader: loader.load)
    defer { fixture.removeScratchDirectory() }

    #expect(
      await eventually {
        fixture.model.agentIntegration.status?.contains("unavailable") == true
      })
    fixture.model.agentIntegration.refreshAgentSignals(at: now)

    #expect(await eventually { fixture.model.agentIntegration.activeAgentSignal == signal })
    #expect(fixture.model.agentIntegration.agentIgnoredEventCounts == [.codex: 3])
    #expect(loader.callCount == 2)
  }

  @MainActor
  @Test("background inbox loading coalesces and accepts only the newest request")
  func agentSignalRefreshNewestResultWins() async throws {
    let now = Date(timeIntervalSince1970: 1_786_296_500)
    let firstSignal = try testSignal(
      provider: .codex,
      eventID: "stale",
      at: now
    )
    let newestSignal = try testSignal(
      provider: .claude,
      eventID: "newest",
      at: now
    )
    let releaseFirstLoad = DispatchSemaphore(value: 0)
    let loader = ScriptedAgentInboxLoader(steps: [
      .blocked(
        release: releaseFirstLoad,
        inbox: IdleScreenAgentSignalInbox(
          revision: 1,
          updatedAt: now,
          signals: [firstSignal]
        )
      ),
      .success(
        IdleScreenAgentSignalInbox(
          revision: 3,
          updatedAt: now.addingTimeInterval(2),
          signals: [newestSignal],
          ignoredEventCounts: [.claude: 4]
        )),
    ])
    let fixture = try AgentModelFixture(now: now, loader: loader.load)
    defer {
      releaseFirstLoad.signal()
      fixture.removeScratchDirectory()
    }
    #expect(await eventually { loader.callCount == 1 })

    fixture.model.agentIntegration.refreshAgentSignals(at: now.addingTimeInterval(1))
    fixture.model.agentIntegration.refreshAgentSignals(at: now.addingTimeInterval(2))
    releaseFirstLoad.signal()

    #expect(await eventually { fixture.model.agentIntegration.activeAgentSignal == newestSignal })
    #expect(fixture.model.agentIntegration.agentIgnoredEventCounts == [.claude: 4])
    #expect(loader.callCount == 2)
    #expect(loader.loadedDates == [now, now.addingTimeInterval(2)])
  }

  @MainActor
  @Test("clear fences a late inbox result before its forced refresh")
  func clearFencesLateAgentSignalResult() async throws {
    let now = Date(timeIntervalSince1970: 1_786_296_600)
    let staleSignal = try testSignal(
      provider: .codex,
      eventID: "before-clear",
      at: now
    )
    let releaseStaleLoad = DispatchSemaphore(value: 0)
    let releaseClearLoad = DispatchSemaphore(value: 0)
    let loader = ScriptedAgentInboxLoader(steps: [
      .blocked(
        release: releaseStaleLoad,
        inbox: IdleScreenAgentSignalInbox(
          revision: 1,
          updatedAt: now,
          signals: [staleSignal]
        )
      ),
      .blocked(
        release: releaseClearLoad,
        inbox: IdleScreenAgentSignalInbox(
          revision: 2,
          updatedAt: now.addingTimeInterval(1)
        )
      ),
    ])
    let fixture = try AgentModelFixture(now: now, loader: loader.load)
    defer {
      releaseStaleLoad.signal()
      releaseClearLoad.signal()
      fixture.removeScratchDirectory()
    }
    #expect(await eventually { loader.callCount == 1 })

    fixture.model.agentIntegration.clearAgentSignals(at: now.addingTimeInterval(1))
    releaseStaleLoad.signal()
    #expect(await eventually { loader.callCount == 2 })

    #expect(fixture.model.agentIntegration.activeAgentSignal == nil)
    releaseClearLoad.signal()
    #expect(await eventually { loader.completedCallCount == 2 })
  }

  @MainActor
  @Test("an unchanged inbox still advances the polling interval")
  func unchangedAgentSignalInboxAdvancesPolling() async throws {
    let now = Date(timeIntervalSince1970: 1_786_296_700)
    let unchangedInbox = IdleScreenAgentSignalInbox(
      revision: 4,
      updatedAt: now
    )
    let loader = ScriptedAgentInboxLoader(steps: [
      .success(unchangedInbox),
      .success(unchangedInbox),
      .success(unchangedInbox),
    ])
    let fixture = try AgentModelFixture(now: now, loader: loader.load)
    defer { fixture.removeScratchDirectory() }
    #expect(await eventually { loader.completedCallCount == 1 })

    fixture.model.agentIntegration.refreshAgentSignals(at: now.addingTimeInterval(1))
    #expect(await eventually { loader.completedCallCount == 2 })
    fixture.model.agentIntegration.refreshAgentSignals(at: now.addingTimeInterval(1.5))
    try? await Task.sleep(for: .milliseconds(50))

    #expect(loader.callCount == 2)
  }

  @MainActor
  @Test("regular ticks do not invalidate a slow read in progress")
  func regularTicksCoalesceIntoSlowRead() async throws {
    let now = Date(timeIntervalSince1970: 1_786_296_450)
    let signal = try testSignal(provider: .codex, eventID: "slow", at: now)
    let release = DispatchSemaphore(value: 0)
    let loader = ScriptedAgentInboxLoader(steps: [
      .blocked(
        release: release,
        inbox: IdleScreenAgentSignalInbox(revision: 1, updatedAt: now, signals: [signal])
      )
    ])
    let fixture = try AgentModelFixture(now: now, loader: loader.load)
    defer {
      release.signal()
      fixture.removeScratchDirectory()
    }
    #expect(await eventually { loader.callCount == 1 })

    fixture.model.agentIntegration.refreshAgentSignals()
    fixture.model.agentIntegration.refreshAgentSignals()
    release.signal()

    #expect(await eventually { fixture.model.agentIntegration.activeAgentSignal == signal })
    #expect(loader.callCount == 1)
  }

  @MainActor
  @Test("a read that finishes after a signal expired does not publish it")
  func lateReadDoesNotPublishExpiredSignal() async throws {
    let now = Date(timeIntervalSince1970: 1_786_296_460)
    let signal = try testSignal(provider: .codex, eventID: "expiring", at: now)
    let clockBox = MutableTestClock(now)
    let release = DispatchSemaphore(value: 0)
    let loader = ScriptedAgentInboxLoader(steps: [
      .blocked(
        release: release,
        inbox: IdleScreenAgentSignalInbox(revision: 1, updatedAt: now, signals: [signal])
      )
    ])
    let fixture = try AgentModelFixture(now: now, clock: clockBox.read, loader: loader.load)
    defer {
      release.signal()
      fixture.removeScratchDirectory()
    }
    #expect(await eventually { loader.callCount == 1 })

    clockBox.set(now.addingTimeInterval(120))
    release.signal()
    #expect(await eventually { loader.completedCallCount == 1 })
    try? await Task.sleep(for: .milliseconds(50))

    #expect(fixture.model.agentIntegration.activeAgentSignal == nil)
    #expect(fixture.model.agentIntegration.activeAgentSignals.isEmpty)
  }

  @MainActor
  @Test("an identical inbox republishes after a failed read")
  func identicalInboxRepublishesAfterFailure() async throws {
    let now = Date(timeIntervalSince1970: 1_786_296_470)
    let signal = try testSignal(provider: .claude, eventID: "recover", at: now)
    let inbox = IdleScreenAgentSignalInbox(revision: 5, updatedAt: now, signals: [signal])
    let loader = ScriptedAgentInboxLoader(steps: [
      .success(inbox),
      .failure(.expectedFailure),
      .success(inbox),
    ])
    let fixture = try AgentModelFixture(now: now, loader: loader.load)
    defer { fixture.removeScratchDirectory() }
    #expect(await eventually { fixture.model.agentIntegration.activeAgentSignal == signal })

    fixture.model.agentIntegration.refreshAgentSignals(at: now.addingTimeInterval(1))
    #expect(await eventually { fixture.model.agentIntegration.activeAgentSignal == nil })
    #expect(fixture.model.agentIntegration.status?.contains("unavailable") == true)

    fixture.model.agentIntegration.refreshAgentSignals(at: now.addingTimeInterval(2))
    #expect(await eventually { fixture.model.agentIntegration.activeAgentSignal == signal })
  }

  @MainActor
  @Test("hook mutations report unavailable App Group access")
  func hookMutationsRequireAppGroup() throws {
    let now = Date(timeIntervalSince1970: 1_786_296_800)
    let fixture = try AgentModelFixture(
      now: now,
      appGroupIdentifier: nil
    )
    defer { fixture.removeScratchDirectory() }

    fixture.model.agentIntegration.installAgentHooks(for: .codex)
    #expect(
      fixture.model.agentIntegration.status
        == "Hook installation unavailable until the app is signed for its App Group.")
    fixture.model.agentIntegration.uninstallAgentHooks(for: .codex)
    #expect(
      fixture.model.agentIntegration.status
        == "Hook removal unavailable until the app is signed for its App Group.")
  }

  @MainActor
  @Test("a malformed provider file does not hide the other installed provider")
  func hookStatusIsProviderIndependent() throws {
    let fixture = try AgentModelFixture(
      now: Date(timeIntervalSince1970: 1_786_296_900)
    )
    defer { fixture.removeScratchDirectory() }
    fixture.model.agentIntegration.installAgentHooks(for: .codex)
    try FileManager.default.createDirectory(
      at: fixture.claudeSettingsURL.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    try Data("{malformed".utf8).write(to: fixture.claudeSettingsURL)

    fixture.model.agentIntegration.refreshAgentHookInstallationStatus()

    #expect(fixture.model.agentIntegration.codexHooksInstalled)
    #expect(!fixture.model.agentIntegration.claudeHooksInstalled)
    #expect(
      fixture.model.agentIntegration.status?
        .contains("Claude hook status unavailable") == true
    )
  }
}

private final class TestBundleMarker {}

private enum AgentModelTestError: Error {
  case expectedFailure
  case missingScriptedResult
}

private final class MutableTestClock: @unchecked Sendable {
  private let lock = NSLock()
  private var date: Date

  init(_ date: Date) {
    self.date = date
  }

  @Sendable func read() -> Date {
    lock.withLock { date }
  }

  func set(_ newDate: Date) {
    lock.withLock { date = newDate }
  }
}

private final class ScriptedAgentInboxLoader: @unchecked Sendable {
  enum Step: Sendable {
    case success(IdleScreenAgentSignalInbox)
    case failure(AgentModelTestError)
    case blocked(
      release: DispatchSemaphore,
      inbox: IdleScreenAgentSignalInbox
    )
  }

  private let lock = NSLock()
  private var steps: [Step]
  private var dates: [Date] = []
  private var completedCount = 0

  init(steps: [Step]) {
    self.steps = steps
  }

  var callCount: Int {
    lock.withLock { dates.count }
  }

  var loadedDates: [Date] {
    lock.withLock { dates }
  }

  var completedCallCount: Int {
    lock.withLock { completedCount }
  }

  func load(
    store: IdleScreenAgentSignalStore,
    at date: Date
  ) throws -> IdleScreenAgentSignalInbox {
    let step = lock.withLock { () -> Step? in
      dates.append(date)
      return steps.isEmpty ? nil : steps.removeFirst()
    }
    defer {
      lock.withLock {
        completedCount += 1
      }
    }
    switch step {
    case .success(let inbox):
      return inbox
    case .failure(let error):
      throw error
    case .blocked(let release, let inbox):
      release.wait()
      return inbox
    case nil:
      throw AgentModelTestError.missingScriptedResult
    }
  }
}

@MainActor
private final class AgentModelFixture {
  let root: URL
  let codexSettingsURL: URL
  let claudeSettingsURL: URL
  let store: IdleScreenAgentSignalStore
  let model: IdleScreenAppModel

  init(
    now: Date,
    appGroupIdentifier: String? = "group.com.idlescreen.tests.shared",
    clock: (@Sendable () -> Date)? = nil,
    loader:
      @escaping @Sendable (
        IdleScreenAgentSignalStore,
        Date
      ) throws -> IdleScreenAgentSignalInbox = { store, date in
        try store.read(at: date)
      }
  ) throws {
    root = FileManager.default.temporaryDirectory
      .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    try FileManager.default.createDirectory(
      at: root,
      withIntermediateDirectories: true
    )
    let sharedPaths = IdleScreenSharedPaths(
      rootURL: root.appending(path: "Shared", directoryHint: .isDirectory)
    )
    codexSettingsURL = root.appending(path: "Home/.codex/hooks.json")
    claudeSettingsURL = root.appending(path: "Home/.claude/settings.json")
    store = IdleScreenAgentSignalStore(fileURL: sharedPaths.agentSignalsInboxURL)
    model = IdleScreenAppModel(
      bundle: Bundle(for: TestBundleMarker.self),
      agentIntegrationDependencies: .init(
        sharedPaths: sharedPaths,
        appGroupIdentifier: appGroupIdentifier,
        legacyConfigurationURLs: [root.appending(path: "Legacy/config.json")],
        codexHookSettingsURL: codexSettingsURL,
        claudeHookSettingsURL: claudeSettingsURL,
        agentControlExecutableURL: root.appending(path: "Helpers/idlescreenctl"),
        clock: clock ?? { now },
        loadAgentSignals: loader
      )
    )
  }

  func removeScratchDirectory() {
    try? FileManager.default.removeItem(at: root)
  }
}

private func testSignal(
  provider: IdleScreenAgentProvider,
  eventID: String,
  at date: Date
) throws -> IdleScreenAgentSignal {
  try IdleScreenAgentSignal.validated(
    provider: provider,
    sessionID: "test-session",
    eventID: eventID,
    state: .needsAttention,
    title: "Needs attention",
    message: "Scratch-only test",
    temporaryLookID: nil,
    priority: 10,
    createdAt: date,
    expiresAt: date.addingTimeInterval(60),
    acknowledgedAt: nil,
    nonce: "nonce-\(eventID)",
    validatedAt: date
  )
}

@MainActor
private func eventually(
  _ condition: @escaping @MainActor () -> Bool
) async -> Bool {
  let deadline = ContinuousClock.now.advanced(by: .seconds(2))
  while ContinuousClock.now < deadline {
    if condition() { return true }
    try? await Task.sleep(for: .milliseconds(10))
  }
  return condition()
}

@MainActor
@Suite("Companion configuration load failure")
struct ConfigurationLoadFailureTests {
  private func makeModel(
    root: URL,
    sharedPaths: IdleScreenSharedPaths
  ) -> IdleScreenAppModel {
    IdleScreenAppModel(
      bundle: Bundle(for: TestBundleMarker.self),
      agentIntegrationDependencies: .init(
        sharedPaths: sharedPaths,
        appGroupIdentifier: "group.com.idlescreen.tests.shared",
        legacyConfigurationURLs: [root.appending(path: "Legacy/config.json")],
        codexHookSettingsURL: root.appending(path: "Home/.codex/hooks.json"),
        claudeHookSettingsURL: root.appending(path: "Home/.claude/settings.json"),
        agentControlExecutableURL: root.appending(path: "Helpers/idlescreenctl"),
        clock: { Date(timeIntervalSince1970: 1_800_000_000) },
        loadAgentSignals: { store, date in try store.read(at: date) }
      )
    )
  }

  private func scratch() throws -> (root: URL, paths: IdleScreenSharedPaths) {
    let root = FileManager.default.temporaryDirectory
      .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    let paths = IdleScreenSharedPaths(
      rootURL: root.appending(path: "Shared", directoryHint: .isDirectory)
    )
    try FileManager.default.createDirectory(
      at: paths.configurationURL.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    return (root, paths)
  }

  private func assertEditsNeverOverwrite(original: Data, name: String) throws {
    let (root, paths) = try scratch()
    defer { try? FileManager.default.removeItem(at: root) }
    try original.write(to: paths.configurationURL)

    let model = makeModel(root: root, sharedPaths: paths)
    #expect(model.configurationLoadFailure != nil, "\(name)")
    #expect(try Data(contentsOf: paths.configurationURL) == original, "\(name) after init")

    let failure = model.configurationLoadFailure
    for seed: UInt64 in [11, 12, 13] {
      model.lastError = nil
      model.updatePixelMaterials { $0.seed = seed }
      #expect(model.configuration.materials.seed != seed, "\(name) edit undone")
      #expect(model.lastError == failure, "\(name) surfaces the retained error")
      #expect(try Data(contentsOf: paths.configurationURL) == original, "\(name) after edits")
    }
    #expect(model.configurationLoadFailure == failure)
  }

  @Test("Malformed configuration is never overwritten by edits")
  func malformedConfigurationSurvivesEdits() throws {
    try assertEditsNeverOverwrite(
      original: Data("{ not json at all".utf8),
      name: "malformed"
    )
  }

  @Test("Future-schema configuration is never overwritten by edits")
  func futureSchemaConfigurationSurvivesEdits() throws {
    var future = IdleScreenConfiguration.default
    future.schemaVersion = IdleScreenConfiguration.currentSchemaVersion + 1
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let data = try encoder.encode(future)
    try assertEditsNeverOverwrite(original: data, name: "future schema")
  }

  @Test("Missing configuration initializes and persists normally")
  func missingConfigurationPersists() throws {
    let (root, paths) = try scratch()
    defer { try? FileManager.default.removeItem(at: root) }
    let model = makeModel(root: root, sharedPaths: paths)
    #expect(model.configurationLoadFailure == nil)
    #expect(FileManager.default.fileExists(atPath: paths.configurationURL.path))

    let before = model.configuration.revision
    model.updatePixelMaterial(.mixed)
    let stored = try IdleScreenConfigurationStore(fileURL: paths.configurationURL).read()
    #expect(stored?.materials.material == .mixed)
    #expect(stored?.revision == before &+ 1)
  }

  @Test("Supported existing configuration persists edits")
  func supportedConfigurationPersists() throws {
    let (root, paths) = try scratch()
    defer { try? FileManager.default.removeItem(at: root) }
    try IdleScreenConfigurationStore(fileURL: paths.configurationURL).write(.default)

    let model = makeModel(root: root, sharedPaths: paths)
    #expect(model.configurationLoadFailure == nil)
    model.updatePixelMaterial(.mixed)
    let stored = try IdleScreenConfigurationStore(fileURL: paths.configurationURL).read()
    #expect(stored?.materials.material == .mixed)
  }
}

@MainActor
@Suite("Companion save failures")
struct SaveFailureTests {
  private func scratchModel(
    prepare: (IdleScreenSharedPaths) throws -> Void = { _ in }
  ) throws -> (
    root: URL, paths: IdleScreenSharedPaths, model: IdleScreenAppModel
  ) {
    let root = FileManager.default.temporaryDirectory
      .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    let paths = IdleScreenSharedPaths(
      rootURL: root.appending(path: "Shared", directoryHint: .isDirectory))
    try prepare(paths)
    let model = IdleScreenAppModel(
      bundle: Bundle(for: TestBundleMarker.self),
      agentIntegrationDependencies: .init(
        sharedPaths: paths,
        appGroupIdentifier: "group.com.idlescreen.tests.shared",
        legacyConfigurationURLs: [root.appending(path: "Legacy/config.json")],
        codexHookSettingsURL: root.appending(path: "Home/.codex/hooks.json"),
        claudeHookSettingsURL: root.appending(path: "Home/.claude/settings.json"),
        agentControlExecutableURL: root.appending(path: "Helpers/idlescreenctl"),
        clock: { Date(timeIntervalSince1970: 1_800_000_000) },
        loadAgentSignals: { store, date in try store.read(at: date) }
      )
    )
    return (root, paths, model)
  }

  /// A non-empty directory where the file belongs makes every write fail.
  private func blockWrites(_ paths: IdleScreenSharedPaths) throws {
    try FileManager.default.removeItem(at: paths.configurationURL)
    try FileManager.default.createDirectory(
      at: paths.configurationURL.appending(path: "blocker"), withIntermediateDirectories: true)
  }

  @Test("a failed save at launch is reported until a save succeeds")
  func launchSaveFailure() throws {
    func setPermissions(_ mode: Int, _ url: URL) throws {
      try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
    }
    let (root, paths, model) = try scratchModel { paths in
      try FileManager.default.createDirectory(at: paths.rootURL, withIntermediateDirectories: true)
      try setPermissions(0o500, paths.rootURL)
    }
    defer {
      try? setPermissions(0o700, paths.rootURL)
      try? FileManager.default.removeItem(at: root)
    }
    let failure = try #require(model.configurationSaveFailure)
    #expect(model.saveFailedAtLaunch)
    model.lastError = nil
    #expect(model.reportedError == failure)
    #expect(model.errorBeyondSaveNotice == nil)

    model.updatePixelMaterial(.mixed)
    #expect(model.configurationSaveFailure != nil)
    #expect(!model.saveFailedAtLaunch)

    try setPermissions(0o700, paths.rootURL)
    model.updatePixelMaterial(.mixed)
    #expect(model.configurationSaveFailure == nil)
    #expect(!model.saveFailedAtLaunch)
    #expect(model.reportedError == nil)
  }

  @Test("a failed save puts the last saved settings back")
  func failedSaveRollsBack() throws {
    let (root, paths, model) = try scratchModel()
    defer { try? FileManager.default.removeItem(at: root) }
    model.updatePixelMaterial(.mixed)
    let saved = model.configuration
    try blockWrites(paths)

    model.updatePixelMaterials { $0.seed = 77 }
    #expect(model.configuration == saved)
    _ = model.saveCurrentLook(named: "Night")
    #expect(model.configuration == saved)
    model.updateDisplayQuietTreatment(.black)
    #expect(model.configuration == saved)
  }

  @Test("the failure stays through a refresh and clears on the next successful save")
  func failureClearsOnlyOnSave() throws {
    let (root, paths, model) = try scratchModel()
    defer { try? FileManager.default.removeItem(at: root) }
    #expect(model.saveCurrentLook(named: "Night"))
    #expect(model.configurationSaveFailure == nil)
    let look = try #require(model.configuration.savedLooks.first)
    let saved = model.configuration
    try blockWrites(paths)

    #expect(!model.saveCurrentLook(named: "Day"))
    #expect(!model.applySavedLook(id: look.id))
    #expect(!model.replaceSavedLook(id: look.id))
    #expect(!model.renameSavedLook(id: look.id, to: "Dusk"))
    #expect(!model.removeSavedLook(id: look.id))
    var edited = saved
    edited.appearance.contrast = 0.9
    let visual = SaverVisual(edited)
    #expect(!model.applyVisual(visual))
    #expect(!model.storeLook(visual, name: "Dawn"))
    #expect(model.lookRejection == nil)
    #expect(model.configuration == saved)
    let failure = try #require(model.configurationSaveFailure)

    model.refresh()
    model.lastError = nil
    #expect(model.configurationSaveFailure == failure)

    try FileManager.default.removeItem(at: paths.configurationURL)
    #expect(model.renameSavedLook(id: look.id, to: "Dusk"))
    #expect(model.configurationSaveFailure == nil)
    let stored = try IdleScreenConfigurationStore(fileURL: paths.configurationURL).read()
    #expect(stored?.savedLooks.map(\.name) == ["Dusk"])
    #expect(stored?.revision == saved.revision &+ 1)
  }

  @Test("a look that's turned down keeps its own reason")
  func rejectedLookKeepsItsReason() throws {
    let (root, _, model) = try scratchModel()
    defer { try? FileManager.default.removeItem(at: root) }
    #expect(!model.storeLook(SaverVisual(model.configuration), name: " "))
    #expect(model.lookRejection == "Enter a name for this Saved Look.")
    #expect(model.storeLook(SaverVisual(model.configuration), name: "Night"))
    #expect(model.lookRejection == nil)
  }

  @Test("with no shared container a change stays in memory and isn't reported as saved")
  func developmentBuildKeepsTheChange() {
    let root = FileManager.default.temporaryDirectory
      .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    let model = IdleScreenAppModel(
      bundle: Bundle(for: TestBundleMarker.self),
      agentIntegrationDependencies: .init(
        sharedPaths: nil,
        appGroupIdentifier: nil,
        legacyConfigurationURLs: [],
        codexHookSettingsURL: root.appending(path: "Home/.codex/hooks.json"),
        claudeHookSettingsURL: root.appending(path: "Home/.claude/settings.json"),
        agentControlExecutableURL: root.appending(path: "Helpers/idlescreenctl"),
        clock: { Date(timeIntervalSince1970: 1_800_000_000) },
        loadAgentSignals: { store, date in try store.read(at: date) }
      )
    )
    #expect(!model.saveCurrentLook(named: "Night"))
    #expect(model.configuration.savedLooks.map(\.name) == ["Night"])
    #expect(model.lastError?.contains("until the app is signed") == true)
    #expect(model.configurationSaveFailure == nil)
    #expect(!model.applyVisual(SaverVisual(.default)))
  }

  @Test("a saver action that can't start stays reported through a refresh")
  func saverActionFailureSurvivesRefresh() throws {
    let (root, _, model) = try scratchModel()
    defer { try? FileManager.default.removeItem(at: root) }
    // The test bundle embeds no screen saver, so every action stops at its guard.
    try #require(!model.isExtensionEmbedded)
    for action in [model.startScreenSaver, model.registerExtension, model.forceRepairExtension] {
      model.lastError = nil
      action()
      #expect(model.saverActionError?.contains("missing from this app build") == true)
      model.refresh()
      #expect(model.saverActionError != nil)
    }
  }

  @Test("a failed screen saver action is still reported after a status check clears lastError")
  func saverFailureOutlivesStatusCheck() throws {
    let (root, paths, model) = try scratchModel()
    defer { try? FileManager.default.removeItem(at: root) }
    #expect(model.reportedError == nil)
    model.startScreenSaver()
    let failure = try #require(model.saverActionError)
    model.refresh()
    model.lastError = nil
    #expect(model.reportedError == failure)
    #expect(model.errorBeyondSaveNotice == failure)
    model.lastError = "something newer"
    #expect(model.reportedError == "something newer")
    // A failure the save notice states gives way to the action that failed.
    try blockWrites(paths)
    model.updatePixelMaterial(.mixed)
    #expect(model.lastError == model.configurationSaveFailure)
    #expect(model.errorBeyondSaveNotice == failure)
  }

  @Test("a failed save is still reported after a status check clears lastError")
  func saveFailureOutlivesStatusCheck() throws {
    let (root, paths, model) = try scratchModel()
    defer { try? FileManager.default.removeItem(at: root) }
    try blockWrites(paths)
    model.updatePixelMaterial(.mixed)
    let failure = try #require(model.configurationSaveFailure)
    model.lastError = nil
    #expect(model.reportedError == failure)
    #expect(model.errorBeyondSaveNotice == nil)
    model.startScreenSaver()
    let action = try #require(model.saverActionError)
    model.lastError = nil
    #expect(model.reportedError == action)
  }

  @Test("Setup still shows a failed register action after a status check")
  func setupKeepsActionFailure() throws {
    let (root, _, model) = try scratchModel()
    defer { try? FileManager.default.removeItem(at: root) }
    // The test bundle embeds no screen saver, so registering stops at its guard.
    try #require(!model.isExtensionEmbedded)
    #expect(model.setupError == nil)
    model.registerExtension()
    let failure = try #require(model.saverActionError)
    // The model has no clients here, so hand it the answer a ready check would bring back.
    let url = root.appending(path: "IdleScreenScreenSaver.appex")
    model.finishRefresh(
      .refreshed(
        registration: .init(
          registration: .init(isRegistered: true, version: nil, path: url.path), extensionAt: url),
        selection: .init(expectedBundleIdentifier: "saver", providers: ["saver"])),
      check: model.saverChecks.checkStarted())
    #expect(model.lastError == nil)
    #expect(model.hasFreshSaverStatus)
    #expect(model.setupError == failure)
    model.lastError = "something newer"
    #expect(model.setupError == "something newer")
  }

  @Test("Setup doesn't show a failed save once lastError clears")
  func setupLeavesOutSaveFailure() throws {
    let (root, paths, model) = try scratchModel()
    defer { try? FileManager.default.removeItem(at: root) }
    try blockWrites(paths)
    model.updatePixelMaterial(.mixed)
    try #require(model.configurationSaveFailure != nil)
    model.lastError = nil
    #expect(model.setupError == nil)
  }

  @Test("the error under the save notice is only repeated when it's a different one")
  func errorBeyondSaveNotice() throws {
    let (root, paths, model) = try scratchModel()
    defer { try? FileManager.default.removeItem(at: root) }
    #expect(model.errorBeyondSaveNotice == nil)
    try blockWrites(paths)
    model.updatePixelMaterial(.mixed)
    #expect(model.lastError != nil)
    #expect(model.errorBeyondSaveNotice == nil)
    model.lastError = "something else"
    #expect(model.errorBeyondSaveNotice == "something else")
  }

  @Test("a rename that's turned down keeps its own reason, and a failed save doesn't")
  func rejectedRenameKeepsItsReason() throws {
    let (root, paths, model) = try scratchModel()
    defer { try? FileManager.default.removeItem(at: root) }
    #expect(model.saveCurrentLook(named: "Night"))
    let look = try #require(model.configuration.savedLooks.first)
    #expect(!model.renameSavedLook(id: look.id, to: " "))
    #expect(model.lookRejection == "Enter a name for this Saved Look.")
    try blockWrites(paths)
    #expect(!model.renameSavedLook(id: look.id, to: "Dusk"))
    #expect(model.lookRejection == nil)
  }

  @Test("an old action failure clears only when the screen saver becomes ready")
  func saverFixedElsewhere() {
    let fixed = IdleScreenAppModel.isFixedElsewhere(wasReady:isReady:)
    #expect(fixed(false, true))
    #expect(!fixed(true, true))
    #expect(!fixed(true, false))
    #expect(!fixed(false, false))
  }

  /// What each check does when nothing else happens while it runs.
  private func checks(_ answers: [Bool?]) -> [IdleScreenAppModel.SaverCheckHistory.CheckResult] {
    var history = IdleScreenAppModel.SaverCheckHistory()
    return answers.map { history.checkFinished(history.checkStarted(), isReady: $0) }
  }

  @Test("the first ready answer keeps an action failure")
  func firstReadyAnswerKeepsFailure() {
    #expect(checks([true]).map(\.clearsActionError) == [false])
  }

  @Test("a confirmed change from not ready to ready clears an action failure")
  func becomingReadyClearsFailure() {
    #expect(checks([false, true]).map(\.clearsActionError) == [false, true])
  }

  @Test("a screen saver that was ready all along keeps an action failure")
  func alwaysReadyKeepsFailure() {
    #expect(checks([true, true]).map(\.clearsActionError) == [false, false])
  }

  @Test("a failed status check doesn't make the screen saver look newly fixed")
  func readinessSurvivesFailedCheck() {
    #expect(checks([true, nil, true]).map(\.clearsActionError) == [false, false, false])
    #expect(checks([false, nil, true]).map(\.clearsActionError) == [false, false, true])
    #expect(checks([nil]) == [.init(appliesStatus: true, clearsActionError: false)])
  }

  @Test("a failure during a check is kept, even with the same text as the one before it")
  func newerActionFailureSurvivesCheck() {
    var history = IdleScreenAppModel.SaverCheckHistory()
    _ = history.checkFinished(history.checkStarted(), isReady: false)
    history.actionFinished(isReady: nil)
    let check = history.checkStarted()
    history.actionFinished(isReady: nil)
    #expect(
      history.checkFinished(check, isReady: true)
        == .init(appliesStatus: true, clearsActionError: false))
  }

  @Test("a check that an action answered during is skipped and records nothing")
  func overlappedCheckIsSkipped() {
    for stale: Bool? in [false, true, nil] {
      var history = IdleScreenAppModel.SaverCheckHistory()
      let check = history.checkStarted()
      history.actionFinished(isReady: true)
      #expect(
        history.checkFinished(check, isReady: stale)
          == .init(appliesStatus: false, clearsActionError: false))
      #expect(
        history.checkFinished(history.checkStarted(), isReady: true)
          == .init(appliesStatus: true, clearsActionError: false))
    }
  }

  @Test("a status check is pending until one has come back")
  func saverCheckPending() {
    let pending = IdleScreenAppModel.isSaverCheckPending(isRefreshing:hasFinishedRefresh:)
    #expect(pending(false, false))
    #expect(pending(true, false))
    #expect(pending(true, true))
    #expect(!pending(false, true))
  }

  @Test(
    "the live status reads Missing with no screen saver, and Couldn't check after an unanswered check"
  )
  func liveSaverStatus() throws {
    let root = FileManager.default.temporaryDirectory
      .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    // An app with an extension that has no identifier: present, but macOS can't be asked about it.
    let app = root.appending(path: "Scratch.app", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(
      at: app.appending(path: "Contents/PlugIns/IdleScreenScreenSaver.appex"),
      withIntermediateDirectories: true)
    let cameraClient = IdleScreenCompanionCameraClient(
      infoDictionary: [:],
      effects: IdleScreenCompanionCameraEffects(
        readServiceRegistration: { .enabled },
        registerAgent: { .enabled },
        openRepairSurface: { _ in true },
        bootstrapPreview: { _ in
          IdleScreenCompanionCameraBootstrap(status: .missingConfiguration, runtime: nil)
        },
        connectControl: { _, _ in nil }
      ),
      scheduler: IdleScreenCompanionCameraTaskScheduler()
    )
    func state(_ bundle: Bundle) -> StatusSaverState {
      let model = IdleScreenAppModel(
        bundle: bundle,
        agentIntegrationDependencies: .init(
          sharedPaths: nil,
          appGroupIdentifier: nil,
          legacyConfigurationURLs: [],
          codexHookSettingsURL: root.appending(path: "Home/.codex/hooks.json"),
          claudeHookSettingsURL: root.appending(path: "Home/.claude/settings.json"),
          agentControlExecutableURL: root.appending(path: "Helpers/idlescreenctl"),
          clock: { Date(timeIntervalSince1970: 1_800_000_000) },
          loadAgentSignals: { store, date in try store.read(at: date) }
        )
      )
      #expect(model.hasFinishedRefresh)
      return StatusSaverState.resolve(
        .live(model: model, cameraClient: cameraClient, setupCompleted: true))
    }
    #expect(state(Bundle(for: TestBundleMarker.self)) == .missing)
    #expect(state(try #require(Bundle(url: app))) == .unavailable)
  }

  @Test("Settings names a load failure ahead of a save failure")
  func settingsSaveProblem() {
    #expect(SettingsSaveProblem(loadFailure: nil, saveFailure: nil) == nil)
    #expect(SettingsSaveProblem(loadFailure: "a", saveFailure: "b") == .unreadableSettings)
    let unsaved = SettingsSaveProblem(loadFailure: nil, saveFailure: "b")
    #expect(
      unsaved?.message
        == "IdleScreen couldn't save that change. Your previous settings are still in place.")
    let atLaunch = SettingsSaveProblem(loadFailure: nil, saveFailure: "b", atLaunch: true)
    #expect(
      atLaunch?.message
        == "IdleScreen couldn't save your settings. Changes may not last after you quit.")
    #expect(
      SettingsSaveProblem(loadFailure: "a", saveFailure: "b", atLaunch: true) == .unreadableSettings
    )
    #expect(SettingsSaveProblem(loadFailure: nil, saveFailure: nil, atLaunch: true) == nil)
  }
}

@MainActor
@Suite("Companion failure wording")
struct FailureWordingTests {
  @Test("a hook settings file IdleScreen can't use is named with the next step")
  func hookErrors() throws {
    let fixture = try AgentModelFixture(now: Date())
    defer { fixture.removeScratchDirectory() }
    let controller = fixture.model.agentIntegration
    for url in [fixture.codexSettingsURL, fixture.claudeSettingsURL] {
      try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    }
    try Data("{".utf8).write(to: fixture.codexSettingsURL)

    controller.refreshAgentHookInstallationStatus()
    #expect(
      controller.status
        == "Codex hook status unavailable: Couldn't read ~/.codex/hooks.json. Fix its JSON, then try again."
    )
    controller.installAgentHooks(for: .codex)
    #expect(
      controller.status
        == "Hook installation failed: Couldn't read ~/.codex/hooks.json. Fix its JSON, then try again."
    )
    #expect(IntegrationsView.statusKind(controller.status ?? "") == .error)

    try FileManager.default.createSymbolicLink(
      at: fixture.claudeSettingsURL,
      withDestinationURL: fixture.root.appending(path: "Home/nowhere.json"))
    controller.uninstallAgentHooks(for: .claude)
    #expect(
      controller.status
        == "Hook removal failed: Couldn't follow the link at ~/.claude/settings.json. Fix it, then try again."
    )
  }

  @Test("the tank screen keeps specific messages and hides internal ones")
  func tankErrors() {
    typealias Surface = IdleScreenAquariumWebSurface
    let message = IdleScreenPlantedTankEditor.userMessage(for:)
    let generic = "Something went wrong in the tank. Choose Reopen tank."
    let internalErrors: [any Error] = [
      Surface.SurfaceError.invalidState, Surface.SurfaceError.stopped,
      Surface.SurfaceError.invalidLocalResource,
      Surface.SurfaceError.runtimeUnavailable("scene did not initialize"),
      Surface.EditorError.invalidResponse,
      DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "bad")),
    ]
    for error in internalErrors {
      #expect(message(error) == generic, "\(error)")
    }
    #expect(message(Surface.EditorError.rejected("No clear place.")) == "No clear place.")
    #expect(
      message(IdleScreenPlantedTankStore.StoreError.busy)
        == "Another app is saving this tank. Choose Reopen tank, then repeat the change.")
    #expect(
      message(IdleScreenPlantedTankStore.StoreError.tooLarge)
        == "This tank is too big to save. Remove some items and try again.")
    #expect(
      message(IdleScreenPlantedTankStore.StoreError.savedFileTooLarge)
        == "The saved tank is too big to open. IdleScreen left the file alone. Move it somewhere else, then choose Reopen tank to start a new tank."
    )
    let denied = POSIXError(.EACCES)
    #expect(message(denied) == denied.localizedDescription)
    let full = CocoaError(.fileWriteOutOfSpace)
    #expect(message(full) == full.localizedDescription)
  }

  @Test("a failed shrimp follow never points at a Reopen tank button it doesn't have")
  func followErrors() {
    typealias Surface = IdleScreenAquariumWebSurface
    let message = IdleScreenPlantedTankEditor.followMessage(for:)
    #expect(message(Surface.SurfaceError.stopped) == "Couldn't change the view. Try again.")
    #expect(
      message(Surface.EditorError.invalidResponse) == "Couldn't change the view. Try again.")
    #expect(
      message(Surface.EditorError.rejected("Shrimp unavailable in this view."))
        == "Shrimp unavailable in this view.")
  }

  @Test("finishing setup lands on the gallery")
  func showGallery() {
    let navigation = IdleScreenCompanionNavigation()
    var opened = 0
    navigation.openMainWindow = { opened += 1 }
    navigation.destination = .aquarium
    navigation.workspace.open(.camera, active: .default)
    navigation.showGallery()
    #expect(navigation.destination == .studio)
    #expect(navigation.workspace.entry == nil)
    #expect(opened == 1)
  }
}

private final class SuspendedHealthLoader: @unchecked Sendable {
  private let lock = NSLock()
  private let release = DispatchSemaphore(value: 0)
  private var calls = 0
  private var firstEntered = false

  var callCount: Int { lock.withLock { calls } }
  var hasEntered: Bool { lock.withLock { firstEntered } }

  func resume() { release.signal() }

  /// The first call blocks until `resume()`; later calls return at once.
  func load(
    snapshots: [IdleScreenAppModel.ProcessHealthSnapshot]
  ) -> IdleScreenAppModel.ProcessHealthSnapshot {
    let index = lock.withLock { () -> Int in
      calls += 1
      if calls == 1 { firstEntered = true }
      return calls - 1
    }
    if index == 0 { release.wait() }
    return snapshots[min(index, snapshots.count - 1)]
  }
}

@MainActor
@Suite("Companion process health refresh")
struct ProcessHealthRefreshTests {
  private func report(_ pid: Int32, at seconds: TimeInterval) -> IdleScreenProcessHealth {
    IdleScreenProcessHealth(
      process: .cameraAgent,
      processIdentifier: pid,
      lifecycle: .attached,
      build: .init(version: "0.1", buildNumber: "1", bundleIdentifier: "com.idlescreen.tests"),
      updatedAt: Date(timeIntervalSince1970: seconds),
      issue: nil
    )
  }

  @Test("a suspended loader leaves the main actor free and stale results never win")
  func suspendedLoaderCoalescesAndKeepsNewest() async throws {
    let root = FileManager.default.temporaryDirectory
      .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    let older = IdleScreenAppModel.ProcessHealthSnapshot(
      reports: [report(1, at: 1)], liveReportIdentifiers: [])
    let newer = IdleScreenAppModel.ProcessHealthSnapshot(
      reports: [report(2, at: 2)], liveReportIdentifiers: [report(2, at: 2).reportIdentifier])
    let loader = SuspendedHealthLoader()
    let model = IdleScreenAppModel(
      bundle: Bundle(for: TestBundleMarker.self),
      agentIntegrationDependencies: .init(
        sharedPaths: IdleScreenSharedPaths(rootURL: root.appending(path: "Shared")),
        appGroupIdentifier: "group.com.idlescreen.tests.shared",
        legacyConfigurationURLs: [root.appending(path: "Legacy/config.json")],
        codexHookSettingsURL: root.appending(path: "Home/.codex/hooks.json"),
        claudeHookSettingsURL: root.appending(path: "Home/.claude/settings.json"),
        agentControlExecutableURL: root.appending(path: "Helpers/idlescreenctl"),
        clock: { Date(timeIntervalSince1970: 1_800_000_000) },
        loadAgentSignals: { store, date in try store.read(at: date) },
        loadProcessHealth: { _ in loader.load(snapshots: [older, newer]) }
      )
    )

    // Init started the first (suspended) pass.
    #expect(await eventually { loader.hasEntered })

    // The main actor still runs while the loader is blocked, and overlapping
    // refreshes coalesce rather than starting more loads.
    model.refreshProcessHealth()
    model.refreshProcessHealth()
    model.refreshProcessHealth()
    model.updatePixelMaterials { $0.seed = 4242 }
    #expect(model.configuration.materials.seed == 4242)
    #expect(model.processHealth.isEmpty)
    #expect(loader.callCount == 1)

    loader.resume()
    // The first pass publishes, then the single coalesced follow-up replaces it.
    #expect(await eventually { model.processHealth.map(\.processIdentifier) == [2] })
    #expect(model.isProcessReportLive(report(2, at: 2)))
    // The coalesced follow-up makes the second load. Coalescing itself is
    // pinned above (three calls while in flight, one load). The model's own
    // health publishes also refresh once their background writes complete, and
    // on a slow runner those land after the follow-up, so the total isn't fixed.
    #expect(loader.callCount >= 2)

    // No later write may bring the older snapshot back.
    try await Task.sleep(for: .milliseconds(100))
    #expect(model.processHealth.map(\.processIdentifier) == [2])
  }
}

@Suite("Gallery drafts")
@MainActor
struct SaverWorkspaceTests {
  @Test func cameraSetupAndDraftSelection() {
    let nav = IdleScreenCompanionNavigation()
    nav.showSetup(fromCamera: true)
    #expect(nav.setupSession.autoSkipEvaluated)
    #expect(!nav.setupSession.cameraSkipped)
    nav.workspace.open(.camera, active: .default)
    var pinned = IdleScreenConfiguration.default
    pinned.camera.selection = .device(uniqueID: "external")
    #expect(nav.workspace.requiresCameraApply(pinned))
    nav.workspace.updatePreferredCamera("external")
    #expect(nav.workspace.requiresCameraApply(.default))
    #expect(!nav.workspace.requiresCameraApply(nav.workspace.configuration))
  }

  @Test func everyTileIsReadOnlyUntilUse() throws {
    let fixture = try AgentModelFixture(now: Date())
    defer { fixture.removeScratchDirectory() }
    let model = fixture.model
    let nav = IdleScreenCompanionNavigation()
    let workspace = nav.workspace
    let initial = model.configuration
    let tiles = SaverGallery.scenes + SaverGallery.patterns + SaverGallery.special
    #expect(tiles.count == 24)
    #expect(Set(tiles.map(\.id)).count == 24)
    for tile in tiles {
      workspace.open(tile, active: initial)
      #expect(workspace.configuration.saver == tile)
      #expect(!workspace.hasDraft(tile))
      #expect(nav.cameraPreviewPaused)
      workspace.close()
    }
    #expect(model.configuration == initial)
    #expect(!workspace.canUndo)
  }

  @Test func interruptedCommitRecoversOnlyMatchingVisualAndRevision() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    var active = IdleScreenConfiguration.default
    active.source = .camera
    active.revision = 7
    let visual = try JSONSerialization.jsonObject(with: JSONEncoder().encode(SaverVisual(active)))
    let pending: [String: Any] = [
      "revision": 7, "visual": visual,
      "library": ["drafts": ["camera": visual], "applied": [:]],
    ]
    for revision in [6, 8, 7] {
      active.revision = UInt64(revision)
      defaults.set(
        try JSONSerialization.data(withJSONObject: pending),
        forKey: "studio.saverLibrary.v1.pending")
      let workspace = SaverWorkspace(preferences: defaults)
      workspace.recoverPendingCommit(active: active)
      active.agentIntegration.codexEnabled.toggle()
      active.revision += 1
      workspace.open(.camera, active: active)
      #expect(workspace.hasDraft(.camera) == (revision == 7))
      #expect(SaverWorkspace(preferences: defaults).hasDraft(.camera) == (revision == 7))
      #expect(defaults.data(forKey: "studio.saverLibrary.v1.pending") == nil)
    }
  }

  @Test func durableDraftAndSingleCommitPreserveOtherSettings() throws {
    let fixture = try AgentModelFixture(now: Date())
    defer { fixture.removeScratchDirectory() }
    let model = fixture.model
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let initial = model.configuration
    let workspace = SaverWorkspace(preferences: defaults)
    workspace.open(.pattern(.demoScroller), active: initial)
    workspace.updateCreativeScrollerPhrase("Hello")
    workspace.close()
    #expect(model.configuration == initial)
    let restored = SaverWorkspace(preferences: defaults)
    restored.open(.pattern(.demoScroller), active: initial)
    #expect(restored.configuration.creative.settings.scrollerPhrase == "HELLO")
    model.updateDisplayPolicy(.focusDisplay)
    let before = model.configuration
    restored.apply(to: model)
    #expect(model.configuration.revision == before.revision + 1)
    #expect(model.configuration.display == before.display)
    #expect(model.configuration.saver == .pattern(.demoScroller))
    restored.apply(to: model)
    #expect(model.configuration.revision == before.revision + 1)
    restored.undo(in: model)
    #expect(model.configuration.saver == initial.saver)
    #expect(restored.hasDraft(.pattern(.demoScroller)))
    restored.discard()
    #expect(!restored.hasDraft(.pattern(.demoScroller)))
  }

  @Test("drafts, undo, Apply, Looks and reset carry the Auto Cycle choice")
  func autoCycleChoiceDraft() throws {
    let fixture = try AgentModelFixture(now: Date())
    defer { fixture.removeScratchDirectory() }
    let model = fixture.model
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let workspace = SaverWorkspace(preferences: defaults)
    workspace.open(.pattern(.autoCycle), active: model.configuration)
    workspace.updateCreativeAutoCyclePattern(.perlin, included: false)
    workspace.updateCreativeAutoCyclePattern(.plasma, included: false)
    #expect(workspace.hasDraft(.pattern(.autoCycle)))
    workspace.undo(in: model)
    #expect(workspace.configuration.creative.settings.autoCycleExcludedPatterns == ["perlin"])

    let restored = SaverWorkspace(preferences: defaults)
    restored.open(.pattern(.autoCycle), active: model.configuration)
    #expect(restored.configuration.creative.settings.autoCycleExcludedPatterns == ["perlin"])
    #expect(model.storeLook(SaverVisual(restored.configuration), name: "No Perlin"))
    restored.apply(to: model)
    #expect(model.configuration.creative.settings.autoCycleExcludedPatterns == ["perlin"])

    restored.includeAllAutoCyclePatterns()
    #expect(restored.hasDraft(.pattern(.autoCycle)))
    let look = try #require(model.configuration.savedLooks.first)
    restored.load(look)
    #expect(restored.configuration.creative.settings.autoCycleExcludedPatterns == ["perlin"])
    #expect(!restored.hasDraft(.pattern(.autoCycle)))
    restored.resetCreativeSettings()
    #expect(restored.configuration.creative.settings.autoCycleExcludedPatterns.isEmpty)
  }

  @Test func looksAndDeviceChoicesStaySeparate() throws {
    let fixture = try AgentModelFixture(now: Date())
    defer { fixture.removeScratchDirectory() }
    let model = fixture.model
    let initial = model.configuration
    let workspace = SaverWorkspace()
    workspace.open(.camera, active: initial)
    workspace.updateCameraStyle(.relief)
    workspace.updateCameraMirroring(!initial.camera.isMirrored)
    #expect(model.storeLook(SaverVisual(workspace.configuration), name: "Relief"))
    #expect(SaverVisual(model.configuration) == SaverVisual(initial))
    let look = try #require(model.configuration.savedLooks.first)
    workspace.discard()
    workspace.load(look)
    #expect(workspace.configuration.camera == initial.camera)
    #expect(workspace.configuration.creative.cameraStyle == .relief)
    #expect(model.configuration.saver == initial.saver)
    workspace.apply(to: model)
    #expect(model.configuration.source == .camera)
    #expect(model.configuration.savedLooks == [look])
    workspace.updateCameraStyle(.negative)
    #expect(model.configuration.creative.cameraStyle == .relief)
    workspace.undo(in: model)
    #expect(!workspace.hasDraft(.camera))
    #expect(model.configuration.creative.cameraStyle == .relief)
  }
}

@MainActor
@Suite("Outer edges setting")
struct OuterEdgesSettingTests {
  @Test("a saved Off-world shows as Drain and looking at it doesn't rewrite it")
  func savedOffWorldShowsAsDrain() throws {
    #expect(DisplayOuterBoundaryBehavior.wall.settingsChoice == .wall)
    #expect(DisplayOuterBoundaryBehavior.drain.settingsChoice == .drain)
    #expect(DisplayOuterBoundaryBehavior.offWorld.settingsChoice == .drain)

    let root = FileManager.default.temporaryDirectory
      .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    let paths = IdleScreenSharedPaths(
      rootURL: root.appending(path: "Shared", directoryHint: .isDirectory))
    var saved = IdleScreenConfiguration.default
    saved.display = DisplaySceneSettings(policy: .panorama, outerBoundaryBehavior: .offWorld)
    try IdleScreenConfigurationStore(fileURL: paths.configurationURL).write(saved)
    let bytes = try Data(contentsOf: paths.configurationURL)
    let model = IdleScreenAppModel(
      bundle: Bundle(for: TestBundleMarker.self),
      agentIntegrationDependencies: .init(
        sharedPaths: paths,
        appGroupIdentifier: "group.com.idlescreen.tests.shared",
        legacyConfigurationURLs: [],
        codexHookSettingsURL: root.appending(path: "Home/.codex/hooks.json"),
        claudeHookSettingsURL: root.appending(path: "Home/.claude/settings.json"),
        agentControlExecutableURL: root.appending(path: "Helpers/idlescreenctl"),
        clock: { Date(timeIntervalSince1970: 1_800_000_000) },
        loadAgentSignals: { store, date in try store.read(at: date) }
      )
    )

    let size = NSSize(width: 980, height: 660)
    let view = NSHostingView(
      rootView: DisplaysView()
        .environment(model)
        .environment(IdleScreenCompanionNavigation())
        .environment(
          DisplaySceneCoordinator(
            notificationCenter: NotificationCenter(),
            notificationName: .init("idlescreen-outer-edges-test"),
            readTopology: { try DisplayTopology(displays: []) })
        )
        .frame(width: size.width, height: size.height))
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: size), styleMask: [], backing: .buffered,
      defer: false)
    window.contentView = view
    view.setFrameSize(size)
    view.layoutSubtreeIfNeeded()

    #expect(model.configuration.display.outerBoundaryBehavior == .offWorld)
    #expect(try Data(contentsOf: paths.configurationURL) == bytes)
  }
}

extension SaveFailureTests {
  private func time(_ hour: Int, _ minute: Int) throws -> Date {
    try #require(Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()))
  }

  private func datePickers(in view: NSView) -> [NSDatePicker] {
    (view as? NSDatePicker).map { [$0] } ?? view.subviews.flatMap { datePickers(in: $0) }
  }

  @Test("the Dim at night toggle and times save at once")
  func dimAtNightSaves() throws {
    let (root, paths, model) = try scratchModel()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = IdleScreenConfigurationStore(fileURL: paths.configurationURL)
    let enabled = DisplaysView.dimEnabledBinding(model)
    #expect(!enabled.wrappedValue)

    enabled.wrappedValue = true
    #expect(try store.read()?.dimWindow == .init(startMinute: 1_320, endMinute: 420))
    DisplaysView.dimTimeBinding(model, isStart: true).wrappedValue = try time(21, 30)
    #expect(try store.read()?.dimWindow == .init(startMinute: 1_290, endMinute: 420))
    DisplaysView.dimTimeBinding(model, isStart: false).wrappedValue = try time(6, 15)
    #expect(try store.read()?.dimWindow == .init(startMinute: 1_290, endMinute: 375))

    model.updateDisplayQuietTreatment(.black)
    #expect(model.saveCurrentLook(named: "Night"))
    #expect(try store.read()?.dimWindow == .init(startMinute: 1_290, endMinute: 375))

    enabled.wrappedValue = false
    let stored = try #require(try store.read())
    #expect(stored.dimWindow == nil)
  }

  @Test("the Show clock toggle saves at once, and Saved Looks leave it alone")
  func showClockSaves() throws {
    let (root, paths, model) = try scratchModel()
    defer { try? FileManager.default.removeItem(at: root) }
    let store = IdleScreenConfigurationStore(fileURL: paths.configurationURL)
    let shown = DisplaysView.clockBinding(model)
    #expect(!shown.wrappedValue)

    shown.wrappedValue = true
    #expect(try store.read()?.showsClock == true)
    #expect(model.saveCurrentLook(named: "Desk"))
    #expect(try store.read()?.showsClock == true)

    shown.wrappedValue = false
    #expect(try store.read()?.showsClock == false)
  }

  @Test("a Show clock change that can't be saved is undone and reported")
  func showClockFailedSave() throws {
    let (root, paths, model) = try scratchModel()
    defer { try? FileManager.default.removeItem(at: root) }
    try blockWrites(paths)
    let saved = model.configuration

    DisplaysView.clockBinding(model).wrappedValue = true
    #expect(model.configuration == saved)
    #expect(model.configurationSaveFailure != nil)
  }

  @Test("the panel shows its two time pickers only when on, and they write their own end")
  func dimAtNightPickers() throws {
    let (root, _, model) = try scratchModel()
    defer { try? FileManager.default.removeItem(at: root) }
    func host() throws -> (NSWindow, [NSDatePicker]) {
      let size = NSSize(width: 980, height: 900)
      let view = NSHostingView(
        rootView: DisplaysView()
          .environment(model)
          .environment(IdleScreenCompanionNavigation())
          .environment(
            DisplaySceneCoordinator(
              notificationCenter: NotificationCenter(),
              notificationName: .init("idlescreen-dim-settings-test"),
              readTopology: { try DisplayTopology(displays: []) })
          )
          .frame(width: size.width, height: size.height))
      let window = NSWindow(
        contentRect: NSRect(origin: .zero, size: size), styleMask: [], backing: .buffered,
        defer: false)
      window.contentView = view
      view.setFrameSize(size)
      view.layoutSubtreeIfNeeded()
      return (window, datePickers(in: view))
    }

    #expect(try host().1.isEmpty)
    model.updateDimWindow(.init(startMinute: 1_320, endMinute: 420))
    let (window, pickers) = try host()
    defer { window.contentView = nil }
    #expect(pickers.count == 2)
    let start = try #require(
      pickers.first { Calendar.current.component(.hour, from: $0.dateValue) == 22 })
    start.dateValue = try time(20, 45)
    start.sendAction(start.action, to: start.target)
    #expect(model.configuration.dimWindow == .init(startMinute: 1_245, endMinute: 420))
  }

  @Test("a Dim at night change that can't be saved is undone and reported")
  func dimAtNightFailedSave() throws {
    let (root, paths, model) = try scratchModel()
    defer { try? FileManager.default.removeItem(at: root) }
    try blockWrites(paths)
    let saved = model.configuration

    DisplaysView.dimEnabledBinding(model).wrappedValue = true
    #expect(model.configuration == saved)
    #expect(model.configuration.dimWindow == nil)
    #expect(model.configurationSaveFailure != nil)
  }
}
