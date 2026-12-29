import AppKit
import IdleScreenCamera
import IdleScreenCore
import IdleScreenDisplay
import SwiftUI
import Testing

/// Offscreen renders of the three settings pages in light and dark. Glass and sheets cannot draw offscreen, so these pages stay
/// on opaque surfaces. Set `IDLESCREEN_RENDER_DIR` to write the PNGs for review; without it nothing touches the disk.
@MainActor
@Suite("Design language renders")
struct DesignLanguageRenderTests {
  private enum Page: String, CaseIterable {
    case displays
    case integrations
    case status

    var collapsedHeight: CGFloat {
      switch self {
      case .displays: 900
      case .integrations: 1_500
      case .status: 1_300
      }
    }
  }

  @Test(
    "the companion window has a minimum but no content-derived maximum",
    arguments: Destination.allCases)
  func companionWindowCanResizeNormally(destination: Destination) throws {
    let harness = try RenderHarness()
    defer { harness.removeScratchDirectory() }
    harness.navigation.destination = destination
    harness.navigation.isSetupDeferred = true
    let window = IdleScreenAppDelegate.makeMainWindow(
      rootView:
        ContentView().environment(harness.model).environment(harness.cameraClient)
        .environment(harness.navigation).environment(harness.coordinator))
    window.contentAspectRatio = CGSize(width: 16, height: 9)
    IdleScreenAppDelegate.configureMainWindowResizing(window)
    #expect(window.contentResizeIncrements == CGSize(width: 1, height: 1))
    window.contentView?.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    #expect(window.styleMask.contains(.resizable))
    // AppKit recomputes contentMinSize from the hosting view on every layout pass, so the
    // 900x600 floor is enforced by windowWillResize through the geometry clamp instead.
    let clamped = IdleScreenPreviewWindowGeometry.constrainedContentSize(
      proposed: CGSize(width: 500, height: 300), current: CGSize(width: 1_180, height: 780),
      previewAspectRatio: 16.0 / 9)
    #expect(clamped.width >= 900 && clamped.height >= 600)
    #expect(window.contentMinSize == CGSize(width: 900, height: 600))
    #expect(window.contentMaxSize.width > 10_000 && window.contentMaxSize.height > 10_000)
    for size in [CGSize(width: 1600, height: 1000), CGSize(width: 1050, height: 720)] {
      window.setContentSize(size)
      window.contentView?.layoutSubtreeIfNeeded()
      let content = window.contentRect(forFrameRect: window.frame).size
      #expect(abs(content.width - size.width) < 1 && abs(content.height - size.height) < 1)
    }
    #expect(!window.isVisible)
  }

  private static let width: CGFloat = 980

  @Test(
    "each workbench page renders in light and dark, and Details changes its content"
  )
  func pagesRender() throws {
    let harness = try RenderHarness()
    defer { harness.removeScratchDirectory() }

    for page in Page.allCases {
      for dark in [false, true] {
        // Same tall canvas for both, so the only difference is what Details adds.
        let size = NSSize(
          width: Self.width,
          height: page == .status ? page.collapsedHeight : page.collapsedHeight + 900)
        let collapsed = try harness.render(
          page: page, dark: dark, detailsExpanded: false, size: size)
        let expanded = try harness.render(page: page, dark: dark, detailsExpanded: true, size: size)
        let name = "\(page.rawValue)-\(dark ? "dark" : "light")"
        #expect(Self.hasVisibleContent(collapsed), "\(name) rendered a blank image")
        #expect(
          Self.differingFraction(collapsed, expanded) > 0.005,
          "\(name): detailsInitiallyExpanded changed nothing"
        )
        try Self.save(collapsed, name: name)
        try Self.save(expanded, name: "\(name)-details")
      }
    }
  }

  @Test("each page renders at the 1900x950 window and the minimum window")
  func pagesRenderAtWindowSizes() throws {
    let harness = try RenderHarness()
    defer { harness.removeScratchDirectory() }
    // Workbench pages use the entire content area below the toolbar.
    let sizes: [(String, NSSize)] = [
      ("1900x950", NSSize(width: 1_900, height: 862)),
      ("min", NSSize(width: 900, height: 512)),
    ]
    for page in Page.allCases {
      for (sizeName, size) in sizes {
        let bitmap = try harness.render(
          page: page, dark: false, detailsExpanded: false, size: size)
        #expect(Self.hasVisibleContent(bitmap), "\(page.rawValue) \(sizeName) rendered blank")
        try Self.save(bitmap, name: "page-\(page.rawValue)-\(sizeName)")
      }
    }
  }

  @Test("light and dark renders differ, so the pages follow the appearance")
  func appearanceChangesPixels() throws {
    let harness = try RenderHarness()
    defer { harness.removeScratchDirectory() }
    let size = NSSize(width: Self.width, height: Page.status.collapsedHeight)
    let light = try harness.render(page: .status, dark: false, detailsExpanded: false, size: size)
    let dark = try harness.render(page: .status, dark: true, detailsExpanded: false, size: size)
    #expect(Self.averageLuma(light) > Self.averageLuma(dark) + 0.25)
  }

  @Test("Displays renders Dim at night off, on and with equal times in light and dark")
  func dimAtNightRenders() throws {
    let harness = try RenderHarness()
    defer { harness.removeScratchDirectory() }
    let size = NSSize(width: Self.width, height: Page.displays.collapsedHeight)
    let states: [(String, IdleScreenDailyWindow?)] = [
      ("off", nil),
      ("on", .init(startMinute: 1_320, endMinute: 420)),
      ("equal", .init(startMinute: 1_320, endMinute: 1_320)),
    ]
    for dark in [false, true] {
      var bitmaps: [NSBitmapImageRep] = []
      for (state, window) in states {
        harness.model.configuration.dimWindow = window
        let bitmap = try harness.render(
          page: .displays, dark: dark, detailsExpanded: false, size: size)
        try Self.save(bitmap, name: "dim-\(state)-\(dark ? "dark" : "light")")
        bitmaps.append(bitmap)
      }
      #expect(Self.differingFraction(bitmaps[0], bitmaps[1]) > 0.001)
      #expect(Self.differingFraction(bitmaps[1], bitmaps[2]) > 0.0001)
    }
  }

  @Test("Displays renders Show clock off and on in light and dark")
  func showClockRenders() throws {
    let harness = try RenderHarness()
    defer { harness.removeScratchDirectory() }
    let size = NSSize(width: Self.width, height: Page.displays.collapsedHeight)
    for dark in [false, true] {
      var bitmaps: [NSBitmapImageRep] = []
      for shows in [false, true] {
        harness.model.configuration.showsClock = shows
        let bitmap = try harness.render(
          page: .displays, dark: dark, detailsExpanded: false, size: size)
        try Self.save(bitmap, name: "clock-\(shows ? "on" : "off")-\(dark ? "dark" : "light")")
        bitmaps.append(bitmap)
      }
      #expect(Self.differingFraction(bitmaps[0], bitmaps[1]) > 0.001)
    }
  }

  @Test("an action failure shows a notice outside Details")
  func integrationsFailureNoticeIsVisible() throws {
    let harness = try RenderHarness()
    defer { harness.removeScratchDirectory() }
    let size = NSSize(width: Self.width, height: Page.integrations.collapsedHeight)
    let plain = try harness.render(
      page: .integrations, dark: false, detailsExpanded: false, size: size)
    harness.model.agentIntegration.status = "Hook installation failed: permission denied"
    let failed = try harness.render(
      page: .integrations, dark: false, detailsExpanded: false, size: size)
    #expect(Self.differingFraction(plain, failed) > 0.005)
    #expect(IntegrationsView.statusKind("Hook installation failed: x") == .error)
    #expect(IntegrationsView.statusKind("Agent signal inbox unavailable: x") == .error)
    #expect(IntegrationsView.statusKind("Test signal sent.") == .ok)
    try Self.save(failed, name: "integrations-failure-light")
  }

  @Test("the entire workbench follows the system window appearance", arguments: [false, true])
  func studioWindowFollowsSystem(dark: Bool) throws {
    let application = NSApplication.shared
    let previousAppearance = application.appearance
    application.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    defer { application.appearance = previousAppearance }
    #expect(ContentView.windowAppearance(for: .studio) == nil)
    #expect(ContentView.windowAppearance(for: .studio, showsSetup: true) == nil)
    for destination in [Destination.displays, .integrations, .status] {
      #expect(ContentView.windowAppearance(for: destination) == nil)
    }

    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [], backing: .buffered,
      defer: false)
    window.appearance = application.appearance
    #expect(window.effectiveAppearance.isDarkAqua == dark)
    let host = NSHostingView(
      rootView: Color.clear.windowAppearance(ContentView.windowAppearance(for: .studio)))
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    #expect(window.appearance == nil)
    #expect(window.effectiveAppearance.isDarkAqua == dark)
    #expect(host.effectiveAppearance.isDarkAqua == dark)

  }

  @Test("the workbench chrome stays light under a light system appearance")
  func studioChromeFollowsLightSystem() throws {
    let application = NSApplication.shared
    let previousAppearance = application.appearance
    application.appearance = NSAppearance(named: .aqua)
    defer { application.appearance = previousAppearance }
    let harness = try RenderHarness()
    defer { harness.removeScratchDirectory() }
    harness.navigation.destination = .studio
    // Otherwise Studio shows setup, which follows the system.
    harness.navigation.isSetupDeferred = true
    let size = NSSize(width: 1_200, height: 800)
    let view = NSHostingView(
      rootView: AnyView(
        ContentView()
          .environment(harness.model)
          .environment(harness.cameraClient)
          .environment(harness.navigation)
          .environment(harness.coordinator)
          .frame(width: size.width, height: size.height)
      )
    )
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: size), styleMask: [], backing: .buffered,
      defer: false)
    window.appearance = NSAppearance(named: .aqua)
    window.contentView = view
    view.setFrameSize(size)
    view.layoutSubtreeIfNeeded()
    #expect(!window.effectiveAppearance.isDarkAqua)
    let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: bitmap)
    let toolbarPixel = try #require(
      bitmap.colorAt(x: bitmap.pixelsWide / 4, y: 8)?.usingColorSpace(.sRGB))
    #expect(toolbarPixel.redComponent > 0.8)
    #expect(toolbarPixel.greenComponent > 0.8)
    #expect(toolbarPixel.blueComponent > 0.8)
    try Self.save(bitmap, name: "studio-under-light-system")

    harness.navigation.destination = .status
    view.layoutSubtreeIfNeeded()
    let deadline = Date().addingTimeInterval(2)
    while window.appearance != nil && Date() < deadline {
      RunLoop.current.run(until: Date().addingTimeInterval(0.02))
    }
    // Assert the window follows the system, independently of the host appearance.
    #expect(window.appearance == nil)
  }

  /// The Studio controls: the compact dock, the expanded dock for each saver kind, and the Pixel Materials dock with Advanced open.
  private enum StudioScene: String, CaseIterable {
    case compact
    case expandedProcedural = "expanded-procedural"
    case expandedCamera = "expanded-camera"
    case expandedPixelMaterials = "expanded-pixel-materials"
    case expandedPixelMaterialsAdvanced = "expanded-pixel-materials-advanced"
  }

  @Test(
    "the scene inspector renders each source and its advanced controls"
  )
  func studioControlsRender() throws {
    var bitmaps: [StudioScene: NSBitmapImageRep] = [:]
    for scene in StudioScene.allCases {
      let harness = try RenderHarness()
      defer { harness.removeScratchDirectory() }
      let bitmap = try harness.renderStudio(
        scene: scene.rawValue, size: NSSize(width: 1_200, height: 820))
      #expect(Self.hasVisibleContent(bitmap), "\(scene.rawValue) rendered a blank image")
      #expect(Self.averageLuma(bitmap) < 0.5, "\(scene.rawValue): dark workbench must stay dark")
      bitmaps[scene] = bitmap
      try Self.save(bitmap, name: "studio-\(scene.rawValue)")
    }
    let compact = try #require(bitmaps[.compact])
    let procedural = try #require(bitmaps[.expandedProcedural])
    let camera = try #require(bitmaps[.expandedCamera])
    let materials = try #require(bitmaps[.expandedPixelMaterials])
    let advanced = try #require(bitmaps[.expandedPixelMaterialsAdvanced])
    #expect(Self.differingFraction(compact, procedural) > 0.005)
    #expect(Self.differingFraction(procedural, camera) > 0.005)
    #expect(Self.differingFraction(procedural, materials) > 0.005)
    #expect(Self.differingFraction(materials, advanced) > 0.005, "opening Advanced changed nothing")
  }

  @Test("Auto Cycle's patterns render with all, some and one on in light and dark")
  func autoCyclePatternRenders() throws {
    let all = IdleScreenCreativePattern.patterns
    let states: [(String, [IdleScreenCreativePattern])] = [
      ("all", []), ("some", [.perlin, .fireEffect, .aurora]),
      ("one", all.filter { $0 != .plasma }),
    ]
    // The minimum window, where the inspector scrolls, and one tall enough to show all of it.
    let sizes = [
      ("compact", NSSize(width: 900, height: 600)),
      ("expanded", NSSize(width: 1_200, height: 1_300)),
    ]
    for (sizeName, size) in sizes {
      for light in [false, true] {
        var bitmaps: [NSBitmapImageRep] = []
        for (state, off) in states {
          let harness = try RenderHarness()
          defer { harness.removeScratchDirectory() }
          for pattern in off {
            harness.model.updateCreativeAutoCyclePattern(pattern, included: false)
          }
          let bitmap = try harness.renderStudio(
            scene: "auto-cycle", size: size, systemLight: light)
          try Self.save(
            bitmap, name: "cycle-\(sizeName)-\(state)-\(light ? "light" : "dark")")
          bitmaps.append(bitmap)
        }
        #expect(Self.differingFraction(bitmaps[0], bitmaps[1]) > 0.0001)
        #expect(Self.differingFraction(bitmaps[1], bitmaps[2]) > 0.0001)
      }
    }
  }

  @Test("only the last pattern on is locked")
  func lastPatternCheckboxIsLocked() {
    #expect(StudioCyclePatterns.isLocked(.plasma, chosen: [.plasma]))
    #expect(!StudioCyclePatterns.isLocked(.warp, chosen: [.plasma]))
    #expect(!StudioCyclePatterns.isLocked(.plasma, chosen: [.plasma, .warp]))
  }

  @Test("the compact scene controls render in a tall workbench")
  func studioChooserShowsMoreTiles() throws {
    let harness = try RenderHarness()
    defer { harness.removeScratchDirectory() }
    let bitmap = try harness.renderStudio(
      scene: "compact", size: NSSize(width: 1_200, height: 1_900))
    #expect(Self.hasVisibleContent(bitmap), "the tall chooser rendered a blank image")
    #expect(Self.averageLuma(bitmap) < 0.5)
    try Self.save(bitmap, name: "studio-chooser-tall")
  }

  @Test("scene controls follow the window appearance around the dark preview")
  func studioControlsIgnoreSystemAppearance() throws {
    let harness = try RenderHarness()
    defer { harness.removeScratchDirectory() }
    let size = NSSize(width: 1_200, height: 820)
    let dark = try harness.renderStudio(scene: "expanded-pixel-materials-advanced", size: size)
    let underLight = try harness.renderStudio(
      scene: "expanded-pixel-materials-advanced", size: size, systemLight: true)
    let lightInspector = try #require(
      underLight.colorAt(x: underLight.pixelsWide - 8, y: 40)?.usingColorSpace(.sRGB))
    let darkInspector = try #require(
      dark.colorAt(x: dark.pixelsWide - 8, y: 40)?.usingColorSpace(.sRGB))
    #expect(lightInspector.redComponent > 0.8)
    #expect(darkInspector.redComponent < 0.3)
  }

  @Test("the palette resolves from the appearance it is given, with no workspace state")
  func paletteFollowsAppearance() throws {
    let light = try #require(NSAppearance(named: .aqua))
    let dark = try #require(NSAppearance(named: .darkAqua))
    #expect(!light.isDarkAqua && !light.isHighContrast)
    #expect(dark.isDarkAqua && !dark.isHighContrast)
    func resolve(_ color: NSColor, _ appearance: NSAppearance) -> NSColor {
      var out = color
      appearance.performAsCurrentDrawingAppearance { out = color.usingColorSpace(.sRGB) ?? color }
      return out
    }
    #expect(resolve(DesignPalette.NS.ink2, light) != resolve(DesignPalette.NS.ink2, dark))
  }

  @Test(
    "the tank's secondary and error text clear 4.5:1 on the surface",
    arguments: [NSAppearance.Name.aqua, .darkAqua])
  func tankTextContrast(name: NSAppearance.Name) throws {
    let appearance = try #require(NSAppearance(named: name))
    func luminance(_ color: NSColor) -> Double {
      var resolved = color
      appearance.performAsCurrentDrawingAppearance {
        resolved = color.usingColorSpace(.sRGB) ?? color
      }
      let parts = [resolved.redComponent, resolved.greenComponent, resolved.blueComponent].map {
        $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4)
      }
      return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
    }
    let ground = luminance(DesignPalette.NS.surface)
    for (label, color) in [("ink2", DesignPalette.NS.ink2), ("danger", DesignPalette.NS.danger)] {
      let text = luminance(color)
      let ratio = (max(text, ground) + 0.05) / (min(text, ground) + 0.05)
      #expect(ratio >= 4.5, "\(label): \(ratio)")
    }
  }

  @Test("every Aqua variant resolves through bestMatch, never by name alone")
  func appearanceVariantsResolveThroughBestMatch() throws {
    #expect(try #require(NSAppearance(named: .aqua)).variant == .aqua)
    #expect(try #require(NSAppearance(named: .darkAqua)).variant == .darkAqua)
    for name in NSAppearance.variants {
      let appearance = try #require(NSAppearance(named: name))
      let variant = appearance.variant
      #expect(variant == appearance.bestMatch(from: NSAppearance.variants))
      #expect(variant != nil)
      let high =
        variant == .accessibilityHighContrastAqua || variant == .accessibilityHighContrastDarkAqua
      #expect(appearance.isHighContrast == high)
      let dark = variant == .darkAqua || variant == .accessibilityHighContrastDarkAqua
      #expect(appearance.isDarkAqua == dark)
    }
  }

  @Test("the renderer status reads on its dark ground in a light appearance")
  func rendererStatusStaysDark() throws {
    let size = NSSize(width: 480, height: 270)
    var bitmaps: [Bool: NSBitmapImageRep] = [:]
    for dark in [false, true] {
      let view = NSHostingView(
        rootView: IdleScreenRendererStatusView(
          title: "Metal preview unavailable",
          message: IdleScreenRendererStatusView.failedMessage,
          systemImage: "exclamationmark.triangle.fill"
        )
        .frame(width: size.width, height: size.height)
        .environment(\.colorScheme, dark ? .dark : .light))
      let window = NSWindow(
        contentRect: NSRect(origin: .zero, size: size), styleMask: [], backing: .buffered,
        defer: false)
      window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      window.contentView = view
      view.setFrameSize(size)
      view.layoutSubtreeIfNeeded()
      let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
      view.cacheDisplay(in: view.bounds, to: bitmap)
      try Self.save(bitmap, name: "renderer-failed-\(dark ? "dark" : "light")")
      bitmaps[dark] = bitmap
    }
    let light = try #require(bitmaps[false])
    #expect(Self.differingFraction(light, try #require(bitmaps[true])) == 0)
    // The title is near white on a near black ground; light-mode ink would leave nothing bright.
    var brightest = 0.0
    for y in 0..<light.pixelsHigh {
      for x in 0..<light.pixelsWide {
        guard let color = light.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
        brightest = max(brightest, Double(color.greenComponent))
      }
    }
    #expect(brightest > 0.85)
    #expect(Self.averageLuma(light) < 0.25)
  }

  @Test("setup is only called unfinished when a check says so")
  func saverSetupStates() {
    func state(_ fresh: Bool, _ pending: Bool, _ current: Bool, _ selected: Bool?)
      -> SaverSetupState
    {
      SaverSetupState(
        hasFreshStatus: fresh, isCheckPending: pending, isCurrentBuild: current,
        isSelectedEverywhere: selected)
    }
    #expect(state(false, true, false, nil) == .checking)
    #expect(state(false, false, false, nil) == .unavailable)
    #expect(state(true, false, true, true) == .ready)
    #expect(state(true, false, true, false) == .notSelected)
    #expect(state(true, false, false, false) == .notRegistered)
    // A later check keeps the last answer on screen instead of flickering to Checking.
    #expect(state(false, true, true, true) == .ready)
    #expect(state(false, true, true, false) == .notSelected)
    #expect(state(false, true, false, false) == .notRegistered)
    // A failed one doesn't.
    #expect(state(false, false, true, true) == .unavailable)
  }

  @Test("the setup state reads the model's check")
  func saverSetupStateFromModel() throws {
    let harness = try RenderHarness()
    defer { harness.removeScratchDirectory() }
    let model = harness.model
    // The test bundle embeds no screen saver, so the launch check finishes without an answer.
    #expect(SaverSetupState(model: model) == .unavailable)
    model.isRefreshing = true
    #expect(SaverSetupState(model: model) == .checking)
    model.isRefreshing = false
    model.hasFreshSaverStatus = true
    model.selection = .init(expectedBundleIdentifier: "saver", providers: ["other"])
    #expect(SaverSetupState(model: model) == .notRegistered)
    model.hasFreshSaverStatus = false
    model.isRefreshing = true
    #expect(SaverSetupState(model: model) == .notRegistered)
  }

  @Test("the setup button opens setup itself, or Diagnostics when the check failed")
  func saverSetupActions() {
    #expect(SaverSetupState.checking.actionTitle == nil)
    #expect(SaverSetupState.checking.statusText == "Checking…")
    #expect(SaverSetupState.unavailable.statusText == "Couldn't check")
    #expect(SaverSetupState.unavailable.actionTitle == "Open Diagnostics")
    #expect(SaverSetupState.ready.actionTitle == nil)
    for state in [SaverSetupState.notSelected, .notRegistered] {
      #expect(state.actionTitle == "Finish Mac Setup")
      let navigation = IdleScreenCompanionNavigation()
      var opened = 0
      navigation.openPreferences = { opened += 1 }
      navigation.settingsTab = .diagnostics
      state.perform(in: navigation)
      // The sheet hangs off General in Settings, so that has to be open with it.
      #expect(navigation.showingSetup)
      #expect(navigation.settingsTab == .general && opened == 1)
    }
    let navigation = IdleScreenCompanionNavigation()
    SaverSetupState.unavailable.perform(in: navigation)
    #expect(navigation.settingsTab == .diagnostics && !navigation.showingSetup)
  }

  @Test("General and the gallery render each setup state in light and dark")
  func saverSetupStatesRender() throws {
    let harness = try RenderHarness()
    defer { harness.removeScratchDirectory() }
    let states: [SaverSetupState] = [
      .checking, .unavailable, .notRegistered, .notSelected, .ready,
    ]
    for dark in [false, true] {
      var general: Set<Data> = []
      var gallery: Set<Data> = []
      for state in states {
        let settings = try harness.render(
          AnyView(CompanionSettings(setupStateOverride: state)), dark: dark,
          size: NSSize(width: 980, height: 660))
        // Tall and wide enough for the gallery's full current-saver card.
        let tiles = try harness.render(
          AnyView(SaverGallery(setupStateOverride: state)), dark: dark,
          size: NSSize(width: 1_100, height: 760))
        let suffix = "\(state)-\(dark ? "dark" : "light")"
        try Self.save(settings, name: "general-\(suffix)")
        try Self.save(tiles, name: "gallery-\(suffix)")
        general.insert(try #require(settings.tiffRepresentation))
        gallery.insert(try #require(tiles.tiffRepresentation))
      }
      #expect(general.count == states.count, "two General states look the same")
      // The gallery words "not registered" and "not selected" the same way.
      #expect(gallery.count == states.count - 1, "two gallery states look the same")
    }
  }

  @Test("one saved look is singular")
  func savedLooksValue() {
    #expect(SaverGallery.savedLooksValue(1) == "1 saved look")
    #expect(SaverGallery.savedLooksValue(2) == "2 saved looks")
  }

  private static func hasVisibleContent(_ bitmap: NSBitmapImageRep) -> Bool {
    guard let first = bitmap.colorAt(x: 0, y: 0) else { return false }
    let stepX = max(1, bitmap.pixelsWide / 40)
    let stepY = max(1, bitmap.pixelsHigh / 40)
    for y in stride(from: 0, to: bitmap.pixelsHigh, by: stepY) {
      for x in stride(from: 0, to: bitmap.pixelsWide, by: stepX) {
        if let color = bitmap.colorAt(x: x, y: y), color != first { return true }
      }
    }
    return false
  }

  /// Fraction of sampled pixels that differ between two same-sized renders.
  private static func differingFraction(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Double {
    var different = 0.0
    var total = 0.0
    for y in stride(from: 0, to: min(a.pixelsHigh, b.pixelsHigh), by: 3) {
      for x in stride(from: 0, to: min(a.pixelsWide, b.pixelsWide), by: 3) {
        total += 1
        if a.colorAt(x: x, y: y) != b.colorAt(x: x, y: y) { different += 1 }
      }
    }
    return total == 0 ? 0 : different / total
  }

  /// The lowest row holding anything other than the page ground.
  private static func contentBottom(_ bitmap: NSBitmapImageRep) -> Int {
    guard let ground = bitmap.colorAt(x: 2, y: 2) else { return 0 }
    for y in stride(from: bitmap.pixelsHigh - 1, through: 0, by: -1) {
      for x in stride(from: 0, to: bitmap.pixelsWide, by: 4)
      where bitmap.colorAt(x: x, y: y) != ground {
        return y
      }
    }
    return 0
  }

  private static func averageLuma(_ bitmap: NSBitmapImageRep) -> Double {
    var total = 0.0
    var count = 0.0
    for y in stride(from: 0, to: bitmap.pixelsHigh, by: max(1, bitmap.pixelsHigh / 30)) {
      for x in stride(from: 0, to: bitmap.pixelsWide, by: max(1, bitmap.pixelsWide / 30)) {
        guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
        total +=
          0.2126 * color.redComponent + 0.7152 * color.greenComponent + 0.0722 * color.blueComponent
        count += 1
      }
    }
    return count == 0 ? 0 : total / count
  }

  @Test("Camera and gallery fit the minimum window", arguments: [false, true])
  func cameraLayout(inspector: Bool) throws {
    let harness = try RenderHarness()
    defer { harness.removeScratchDirectory() }
    harness.navigation.isSetupDeferred = true
    harness.navigation.destination = .studio
    harness.navigation.isSceneInspectorVisible = inspector
    harness.navigation.cameraPreviewPaused = true
    harness.model.configuration.source = .camera
    if inspector { harness.navigation.workspace.open(.camera, active: harness.model.configuration) }
    let controller = NSHostingController(
      rootView: ContentView()
        .environment(harness.model).environment(harness.cameraClient)
        .environment(harness.navigation).environment(harness.coordinator)
    )
    let size = NSSize(width: 900, height: 600)
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: size), styleMask: [], backing: .buffered,
      defer: false)
    let host = controller.view
    window.contentView = host
    host.setFrameSize(size)
    host.layoutSubtreeIfNeeded()
    let fitted = controller.sizeThatFits(in: size)
    #expect(fitted.width <= size.width)
    #expect(fitted.height <= size.height)
    let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
    host.cacheDisplay(in: host.bounds, to: bitmap)
    #expect(Self.hasVisibleContent(bitmap))
    #expect(!harness.cameraClient.isPreviewLeaseRequested)
    try Self.save(bitmap, name: inspector ? "camera-more" : "camera")
  }

  @Test(
    "all workbench pages fit the default and minimum windows in both appearances",
    arguments: Destination.allCases)
  func workbenchShellRenders(destination: Destination) throws {
    let harness = try RenderHarness()
    defer { harness.removeScratchDirectory() }
    harness.navigation.isSetupDeferred = true
    for size in [NSSize(width: 1_180, height: 780), NSSize(width: 900, height: 600)] {
      for dark in [false, true] {
        harness.navigation.destination = destination
        let host = NSHostingView(
          rootView:
            ContentView()
            .environment(harness.model).environment(harness.cameraClient)
            .environment(harness.navigation).environment(harness.coordinator)
            .environment(\.colorScheme, dark ? .dark : .light)
            .frame(width: size.width, height: size.height)
        )
        let window = NSWindow(
          contentRect: NSRect(origin: .zero, size: size), styleMask: [], backing: .buffered,
          defer: false)
        window.contentView = host
        host.setFrameSize(size)
        host.layoutSubtreeIfNeeded()
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        #expect(Self.hasVisibleContent(bitmap))
        #expect(!window.isVisible)
        try Self.save(
          bitmap,
          name:
            "workbench-\(destination.rawValue.lowercased())-\(Int(size.width))-\(dark ? "dark" : "light")"
        )
      }
    }
  }

  private static func save(_ bitmap: NSBitmapImageRep, name: String) throws {
    guard let directory = ProcessInfo.processInfo.environment["IDLESCREEN_RENDER_DIR"],
      !directory.isEmpty
    else { return }
    let url = URL(fileURLWithPath: directory, isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    let png = try #require(bitmap.representation(using: .png, properties: [:]))
    try png.write(to: url.appending(path: "\(name).png"))
  }

  /// Everything a page needs, built over a scratch directory so no render reads or writes the real hook or shared files.
  @MainActor
  private struct RenderHarness {
    let root: URL
    let model: IdleScreenAppModel
    let navigation: IdleScreenCompanionNavigation
    let coordinator: DisplaySceneCoordinator
    let cameraClient: IdleScreenCompanionCameraClient

    init() throws {
      root = FileManager.default.temporaryDirectory
        .appending(path: "idlescreen-render-\(UUID().uuidString)", directoryHint: .isDirectory)
      try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
      model = IdleScreenAppModel(
        bundle: Bundle(for: RenderBundleMarker.self),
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
      navigation = IdleScreenCompanionNavigation()

      let topology = try DisplayTopology(displays: [
        Self.display("primary", x: 0, width: 2_560, height: 1_440, isPrimary: true),
        Self.display("right", x: 2_560, width: 1_920, height: 1_080, isPrimary: false),
      ])
      coordinator = DisplaySceneCoordinator(
        notificationCenter: NotificationCenter(),
        notificationName: .init("idlescreen-render-test"),
        readTopology: { topology }
      )
      _ = coordinator.attach(settings: model.configuration.display, configurationRevision: 1)
      navigation.previewDisplayIdentifier = topology.displays.first?.persistentIdentifier

      cameraClient = IdleScreenCompanionCameraClient(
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
    }

    func removeScratchDirectory() {
      try? FileManager.default.removeItem(at: root)
    }

    func render(
      page: Page,
      dark: Bool,
      detailsExpanded: Bool,
      size: NSSize
    ) throws -> NSBitmapImageRep {
      let content: AnyView
      switch page {
      case .displays: content = AnyView(DisplaysView(detailsInitiallyExpanded: detailsExpanded))
      case .integrations:
        content = AnyView(IntegrationsView(detailsInitiallyExpanded: detailsExpanded))
      case .status: content = AnyView(StatusView(detailsInitiallyExpanded: detailsExpanded))
      }
      let view = NSHostingView(
        rootView: AnyView(
          content
            .environment(model)
            .environment(cameraClient)
            .environment(navigation)
            .environment(coordinator)
            .frame(width: size.width, height: size.height)
            .environment(\.colorScheme, dark ? .dark : .light)
        )
      )
      let window = NSWindow(
        contentRect: NSRect(origin: .zero, size: size), styleMask: [], backing: .buffered,
        defer: false)
      window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      window.contentView = view
      view.setFrameSize(size)
      view.layoutSubtreeIfNeeded()
      let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
      view.cacheDisplay(in: view.bounds, to: bitmap)
      #expect(!window.isVisible)
      return bitmap
    }

    func render(_ content: AnyView, dark: Bool, size: NSSize) throws -> NSBitmapImageRep {
      let view = NSHostingView(
        rootView: AnyView(
          content
            .environment(model)
            .environment(cameraClient)
            .environment(navigation)
            .environment(coordinator)
            .frame(width: size.width, height: size.height)
            .environment(\.colorScheme, dark ? .dark : .light)
        )
      )
      let window = NSWindow(
        contentRect: NSRect(origin: .zero, size: size), styleMask: [], backing: .buffered,
        defer: false)
      window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      window.contentView = view
      view.setFrameSize(size)
      view.layoutSubtreeIfNeeded()
      let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
      view.cacheDisplay(in: view.bounds, to: bitmap)
      #expect(!window.isVisible)
      return bitmap
    }

    func renderStudio(scene: String, size: NSSize, systemLight: Bool = false) throws
      -> NSBitmapImageRep
    {
      navigation.isSetupDeferred = true
      model.updateSource(scene == "expanded-camera" ? .camera : .generative)
      model.updateCreativePattern(
        scene == "auto-cycle"
          ? .autoCycle : scene.contains("pixel-materials") ? .pixelMaterials : .perlin)
      navigation.isSceneInspectorVisible = scene != "compact"
      navigation.workspace.open(model.configuration.saver, active: model.configuration)
      let content =
        scene == "compact"
        ? AnyView(SaverGallery())
        : AnyView(
          StudioView(
            pixelAdvancedInitiallyExpanded: scene.hasSuffix("advanced")))
      let view = NSHostingView(
        rootView: AnyView(
          content
            .environment(model)
            .environment(cameraClient)
            .environment(navigation)
            .environment(coordinator)
            .frame(width: size.width, height: size.height)
            .environment(\.colorScheme, systemLight ? .light : .dark)
        )
      )
      let window = NSWindow(
        contentRect: NSRect(origin: .zero, size: size), styleMask: [], backing: .buffered,
        defer: false)
      window.appearance = NSAppearance(named: systemLight ? .aqua : .darkAqua)
      window.contentView = view
      view.setFrameSize(size)
      view.layoutSubtreeIfNeeded()
      let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
      view.cacheDisplay(in: view.bounds, to: bitmap)
      return bitmap
    }

    private static func display(
      _ identifier: String,
      x: Double,
      width: Double,
      height: Double,
      isPrimary: Bool
    ) -> DisplayTopology.Display {
      .init(
        persistentIdentifier: .init(rawValue: identifier),
        logicalFrame: .init(x: x, y: 0, width: width, height: height),
        nativePixelSize: .init(width: Int(width), height: Int(height)),
        backingScale: 1,
        rotationDegrees: 0,
        refreshRateRange: .init(minimumHz: 60, maximumHz: 60, currentHz: 60),
        safeAreaInsets: .zero,
        isPrimary: isPrimary,
        mirrorTargetIdentifier: nil
      )
    }
  }
}

private final class RenderBundleMarker {}
