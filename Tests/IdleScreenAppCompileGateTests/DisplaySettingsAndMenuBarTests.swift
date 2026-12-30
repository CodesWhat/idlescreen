import AppKit
import Foundation
import IdleScreenCore
import IdleScreenSystem
import Testing

private let now = Date(timeIntervalSince1970: 1_800_000_000)
private let saverIdentifier = "com.example.saver"

private final class SettingsTestBundleMarker {}

@MainActor
private func makeModel(
  root: URL,
  sharedPaths: IdleScreenSharedPaths? = nil,
  saverClients: IdleScreenAppModel.SaverClients? = nil
) -> IdleScreenAppModel {
  IdleScreenAppModel(
    bundle: Bundle(for: SettingsTestBundleMarker.self),
    agentIntegrationDependencies: .init(
      sharedPaths: sharedPaths,
      appGroupIdentifier: nil,
      legacyConfigurationURLs: [],
      codexHookSettingsURL: root.appending(path: "Home/.codex/hooks.json"),
      claudeHookSettingsURL: root.appending(path: "Home/.claude/settings.json"),
      agentControlExecutableURL: root.appending(path: "Helpers/idlescreenctl"),
      clock: { now },
      loadAgentSignals: { store, date in try store.read(at: date) }
    ),
    saverClients: saverClients
  )
}

private func scratchDirectory() throws -> URL {
  let root = FileManager.default.temporaryDirectory
    .appending(path: UUID().uuidString, directoryHint: .isDirectory)
  try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
  return root
}

/// A model over a scratch configuration file written before the model reads it.
@MainActor
private struct StoredFixture {
  let root: URL
  let store: IdleScreenConfigurationStore
  let model: IdleScreenAppModel

  init(_ prepare: (inout IdleScreenConfiguration) -> Void) throws {
    root = try scratchDirectory()
    let paths = IdleScreenSharedPaths(
      rootURL: root.appending(path: "Shared", directoryHint: .isDirectory))
    store = IdleScreenConfigurationStore(fileURL: paths.configurationURL)
    var configuration = IdleScreenConfiguration.default
    configuration.revision = 41
    prepare(&configuration)
    try store.write(configuration)
    model = makeModel(root: root, sharedPaths: paths)
  }

  func saved() throws -> IdleScreenConfiguration {
    try #require(try store.read())
  }

  func remove() {
    try? FileManager.default.removeItem(at: root)
  }
}

private let startingDisplay = DisplaySceneSettings(
  policy: .focusDisplay,
  focalDisplayIdentifier: .init(rawValue: "display-a"),
  quietTreatment: .subdued,
  outerBoundaryBehavior: .drain,
  baseSeed: 987_654_321
)

private func display(
  policy: DisplayScenePolicy = .focusDisplay,
  focal: String? = "display-a",
  quiet: DisplayQuietTreatment = .subdued,
  outer: DisplayOuterBoundaryBehavior = .drain
) -> DisplaySceneSettings {
  DisplaySceneSettings(
    policy: policy,
    focalDisplayIdentifier: focal.map { .init(rawValue: $0) },
    quietTreatment: quiet,
    outerBoundaryBehavior: outer,
    baseSeed: 987_654_321
  )
}

enum DisplayEdit: CaseIterable, Sendable {
  case policy, focal, clearFocal, quietTreatment, outerBoundary

  @MainActor func perform(on model: IdleScreenAppModel) {
    switch self {
    case .policy: model.updateDisplayPolicy(.perDisplay)
    case .focal: model.updateFocalDisplay(.init(rawValue: "display-b"))
    case .clearFocal: model.updateFocalDisplay(nil)
    case .quietTreatment: model.updateDisplayQuietTreatment(.black)
    case .outerBoundary: model.updateDisplayOuterBoundaryBehavior(.offWorld)
    }
  }

  fileprivate var expected: DisplaySceneSettings {
    switch self {
    case .policy: display(policy: .perDisplay)
    case .focal: display(focal: "display-b")
    case .clearFocal: display(focal: nil)
    case .quietTreatment: display(quiet: .black)
    case .outerBoundary: display(outer: .offWorld)
    }
  }
}

@MainActor
@Suite("Display settings edits")
struct DisplaySettingsEditTests {
  @Test("an edit changes only its own field and saves it", arguments: DisplayEdit.allCases)
  func edit(change: DisplayEdit) throws {
    let fixture = try StoredFixture { $0.display = startingDisplay }
    defer { fixture.remove() }
    #expect(fixture.model.configuration.display == startingDisplay)

    change.perform(on: fixture.model)

    #expect(fixture.model.configuration.display == change.expected)
    #expect(fixture.model.configuration.revision == 42)
    let saved = try fixture.saved()
    #expect(saved.display == change.expected)
    #expect(saved.revision == 42)
  }

  @Test("setting the value it already has saves nothing")
  func unchanged() throws {
    let fixture = try StoredFixture { $0.display = startingDisplay }
    defer { fixture.remove() }
    let before = try Data(contentsOf: fixture.store.fileURL)

    fixture.model.updateDisplayPolicy(.focusDisplay)
    fixture.model.updateFocalDisplay(.init(rawValue: "display-a"))
    fixture.model.updateDisplayQuietTreatment(.subdued)
    fixture.model.updateDisplayOuterBoundaryBehavior(.drain)

    #expect(fixture.model.configuration.revision == 41)
    #expect(try Data(contentsOf: fixture.store.fileURL) == before)
  }

  @Test("showing a shrimp portrait selects it in the aquarium's macro view and saves")
  func shrimpPortrait() throws {
    let fixture = try StoredFixture {
      $0.source = .camera
      $0.appearance.palette = "Camera Color"
      $0.creative.pattern = .plasma
      $0.creative.aquarium.view = .follow
      $0.creative.aquarium.shrimpID = "shrimp-1"
    }
    defer { fixture.remove() }
    #expect(fixture.model.configuration.source == .camera)

    fixture.model.showShrimpPortrait("shrimp-2")

    for configuration in [fixture.model.configuration, try fixture.saved()] {
      #expect(configuration.source == .generative)
      #expect(configuration.creative.pattern == .aquarium)
      #expect(configuration.creative.aquarium.shrimpID == "shrimp-2")
      #expect(configuration.creative.aquarium.view == .macro)
      #expect(configuration.appearance.palette == "Phosphor")
      #expect(configuration.revision == 42)
    }
  }
}

/// Answers PlugInKit queries with one registration. It never starts a process.
private struct RegisteredRunner: CommandRunning {
  let extensionPath: String

  func run(_ request: CommandRequest) throws -> CommandResult {
    CommandResult(exitCode: 0, output: "+    \(saverIdentifier)(1.0)\t\(extensionPath)")
  }
}

private struct IdleHostRefresher: ScreenSaverHostRefreshing {
  func refresh() throws {}
}

@MainActor
private struct GlyphFixture {
  let root: URL
  let model: IdleScreenAppModel
  let glyph: IdleScreenMenuBarGlyph

  /// A model whose screen saver is embedded and registered, and selected only when `selected` is true.
  init(selected: Bool) async throws {
    let root = try scratchDirectory()
    self.root = root
    let extensionURL = root.appending(path: "Saver.appex", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: extensionURL, withIntermediateDirectories: true)
    let indexURL = root.appending(path: "Index.plist")
    let provider = selected ? saverIdentifier : "com.example.other"
    let propertyList: [String: Any] = [
      "AllSpacesAndDisplays": ["Idle": ["Content": ["Choices": [["Provider": provider]]]]]
    ]
    try PropertyListSerialization.data(fromPropertyList: propertyList, format: .binary, options: 0)
      .write(to: indexURL)
    let runner = RegisteredRunner(extensionPath: extensionURL.path)
    model = makeModel(
      root: root,
      saverClients: .init(
        extensionURL: extensionURL,
        registration: ScreenSaverRegistrationClient(
          bundleIdentifier: saverIdentifier,
          commandRunner: runner,
          hostRefresher: IdleHostRefresher()),
        selection: ScreenSaverSelectionClient(
          expectedBundleIdentifier: saverIdentifier, indexURL: indexURL),
        activation: ScreenSaverActivationClient(commandRunner: runner)
      ))
    glyph = IdleScreenMenuBarGlyph(
      model: model,
      cameraClient: IdleScreenCompanionCameraClient(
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
      ))
    let model = model
    try await until { model.hasFinishedRefresh }
  }

  func remove() {
    try? FileManager.default.removeItem(at: root)
  }
}

@MainActor
private func until(_ condition: () -> Bool) async throws {
  let deadline = ContinuousClock.now.advanced(by: .seconds(30))
  while !condition() {
    try #require(ContinuousClock.now < deadline, "timed out waiting for the glyph")
    try await Task.sleep(for: .milliseconds(10))
  }
}

private func bitmap(width: Int, height: Int) throws -> NSBitmapImageRep {
  try #require(
    NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
      bytesPerRow: width * 4, bitsPerPixel: 32))
}

private func draw(into rep: NSBitmapImageRep, _ body: () -> Void) throws {
  let context = try #require(NSGraphicsContext(bitmapImageRep: rep))
  NSGraphicsContext.saveGraphicsState()
  defer { NSGraphicsContext.restoreGraphicsState() }
  NSGraphicsContext.current = context
  body()
  context.flushGraphics()
}

/// Lopsided, so a blank, flipped or cropped copy differs.
private func standInArtwork() throws -> NSImage {
  let rep = try bitmap(width: 32, height: 30)
  try draw(into: rep) {
    NSColor.black.setFill()
    NSRect(x: 2, y: 4, width: 9, height: 20).fill()
    NSRect(x: 18, y: 16, width: 10, height: 6).fill()
  }
  let image = NSImage(size: NSSize(width: 32, height: 30))
  image.addRepresentation(rep)
  return image
}

private func renderedPixels(_ image: NSImage) throws -> [UInt8] {
  let rep = try bitmap(width: 32, height: 30)
  try draw(into: rep) { image.draw(in: NSRect(x: 0, y: 0, width: 32, height: 30)) }
  let data = try #require(rep.bitmapData)
  return Array(UnsafeBufferPointer(start: data, count: rep.bytesPerRow * rep.pixelsHigh))
}

@MainActor
@Suite("Menu bar glyph")
struct IdleScreenMenuBarGlyphTests {
  @Test(
    "start shows setup until the screen saver is selected, then idle", arguments: [false, true])
  func initialState(selected: Bool) async throws {
    let fixture = try await GlyphFixture(selected: selected)
    defer { fixture.remove() }

    fixture.glyph.start()

    #expect(fixture.glyph.state == (selected ? .idle : .setup))
    #expect(fixture.glyph.frame == 0)
  }

  @Test("later model changes are picked up without another start")
  func followsModel() async throws {
    let fixture = try await GlyphFixture(selected: true)
    let model = fixture.model
    let glyph = fixture.glyph
    defer {
      model.isStartingScreenSaver = false
      fixture.remove()
    }
    glyph.start()
    #expect(glyph.state == .idle)

    model.isStartingScreenSaver = true
    try await until { glyph.state == .running }
    // A moving frame shows the timer runs here, so the still frames below mean something.
    if !glyph.reduceMotion {
      try await until { glyph.frame == 1 }
    }

    model.isStartingScreenSaver = false
    try await until { glyph.state == .idle }
    #expect(glyph.frame == 0)

    model.agentIntegration.activeAgentSignal = try IdleScreenAgentSignal.validated(
      provider: .codex,
      sessionID: "test-session",
      eventID: "event-1",
      state: .needsAttention,
      title: "Needs attention",
      message: "Scratch-only test",
      temporaryLookID: nil,
      priority: 10,
      createdAt: now,
      expiresAt: now.addingTimeInterval(60),
      acknowledgedAt: nil,
      nonce: "nonce-event-1",
      validatedAt: now
    )
    try await until { glyph.state == .attention }
  }

  @Test("idle and setup stay on their first frame", arguments: [false, true])
  func stillStates(selected: Bool) async throws {
    let fixture = try await GlyphFixture(selected: selected)
    defer { fixture.remove() }
    fixture.glyph.start()

    // Twice the 0.7 second frame interval, watching for any move.
    let end = ContinuousClock.now.advanced(by: .milliseconds(1_500))
    while ContinuousClock.now < end {
      try #require(fixture.glyph.frame == 0)
      try await Task.sleep(for: .milliseconds(20))
    }
    #expect(fixture.glyph.assetName == (selected ? "MenuBarCRTIdle" : "MenuBarCRTSetup"))
  }

  @Test(
    "the image is a sized, described template copy of the shared asset",
    arguments: [false, true])
  func image(selected: Bool) async throws {
    let fixture = try await GlyphFixture(selected: selected)
    defer { fixture.remove() }
    fixture.glyph.start()
    let name = selected ? "MenuBarCRTIdle" : "MenuBarCRTSetup"
    // A host-less test bundle may not resolve the asset by name, so stand one in to compare against.
    let found = NSImage(named: name)
    let shared = try found ?? standInArtwork()
    if found == nil { #expect(shared.setName(name)) }
    defer { if found == nil { shared.setName(nil) } }
    let sharedSize = shared.size
    #expect(NSImage(named: name) === shared)

    let image = fixture.glyph.image

    #expect(image !== shared)
    let pixels = try renderedPixels(image)
    #expect(pixels.contains { $0 != 0 })
    #expect(try pixels == renderedPixels(shared))
    #expect(shared.size == sharedSize)
    #expect(image.isTemplate)
    #expect(image.size == NSSize(width: 16, height: 15))
    #expect(
      image.accessibilityDescription
        == (selected ? "IdleScreen, ready" : "IdleScreen, needs setup"))
  }
}
