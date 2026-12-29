import Foundation
import IdleScreenSystem
import Testing

private let saverIdentifier = "com.example.saver"
private let otherIdentifier = "com.example.other"
private let stalePath = "/Applications/Old/Stale.appex"

private let startRequest = CommandRequest(
  executable: "/usr/bin/open", arguments: ["-a", "ScreenSaverEngine"])
private let settingsRequest = CommandRequest(
  executable: "/usr/bin/open",
  arguments: ["x-apple.systempreferences:com.apple.Wallpaper-Settings.extension"])
/// Not a real command. The fake host refresher logs it so its order among the others is checked.
private let hostRefreshRequest = CommandRequest(executable: "host-refresh", arguments: [])

private let selectedStatus = CommandRequest(
  executable: "/usr/bin/pluginkit", arguments: ["-m", "-v", "-p", "com.apple.screensaver"])
private let allStatus = CommandRequest(
  executable: "/usr/bin/pluginkit",
  arguments: ["-m", "-A", "-D", "-v", "-p", "com.apple.screensaver"])
private let assessment = [selectedStatus, allStatus]
/// The registration client wants ten matching answers in a row.
private let convergence = Array(Array(repeating: assessment, count: 10).joined())

private func pluginkit(_ arguments: String...) -> CommandRequest {
  CommandRequest(executable: "/usr/bin/pluginkit", arguments: arguments)
}

/// Answers from an in-memory PlugInKit registry. It never starts a process.
private final class FakeCommandRunner: CommandRunning, @unchecked Sendable {
  private let lock = NSLock()
  private let release = DispatchSemaphore(value: 0)
  private var paths: [String] = []
  private var log: [CommandRequest] = []
  private var failing: (@Sendable (CommandRequest) -> Bool)?
  private var holdsNext = false
  private var holding = false

  var requests: [CommandRequest] { lock.withLock { log } }
  var isHolding: Bool { lock.withLock { holding } }

  func setRegistrations(_ newPaths: [String]) { lock.withLock { paths = newPaths } }
  func fail(when predicate: (@Sendable (CommandRequest) -> Bool)?) {
    lock.withLock { failing = predicate }
  }
  func clearLog() { lock.withLock { log = [] } }
  func holdNextRequest() { lock.withLock { holdsNext = true } }
  func releaseHeldRequest() { release.signal() }

  func run(_ request: CommandRequest) throws -> CommandResult {
    let hold = lock.withLock { () -> Bool in
      log.append(request)
      guard holdsNext else { return false }
      holdsNext = false
      holding = true
      return true
    }
    if hold {
      _ = release.wait(timeout: .now() + 20)
      lock.withLock { holding = false }
    }
    return lock.withLock { answer(request) }
  }

  private func answer(_ request: CommandRequest) -> CommandResult {
    if failing?(request) == true { return CommandResult(exitCode: 1, output: "scripted failure") }
    var output = ""
    if request.executable == "/usr/bin/pluginkit" {
      switch request.arguments.first {
      case "-a": paths.append(request.arguments[1])
      case "-r": paths.removeAll { $0 == request.arguments[1] }
      default:
        output = (request.arguments.contains("-A") ? paths : Array(paths.prefix(1)))
          .map { "+    \(saverIdentifier)(1.0)\t\($0)" }
          .joined(separator: "\n")
      }
    }
    return CommandResult(exitCode: 0, output: output)
  }
}

private struct FakeHostRefresher: ScreenSaverHostRefreshing {
  let runner: FakeCommandRunner

  func refresh() throws {
    _ = try runner.run(hostRefreshRequest)
  }
}

private final class SaverTestBundleMarker {}

enum SaverAction: CaseIterable, Sendable {
  case register, forceRepair, start

  @MainActor func perform(on model: IdleScreenAppModel) {
    switch self {
    case .register: model.registerExtension()
    case .forceRepair: model.forceRepairExtension()
    case .start: model.startScreenSaver()
    }
  }
}

@MainActor
private func until(_ condition: () -> Bool) async throws {
  let deadline = ContinuousClock.now.advanced(by: .seconds(30))
  while !condition() {
    try #require(ContinuousClock.now < deadline, "timed out waiting for the model")
    await Task.yield()
  }
}

/// The only way these tests build a model: every screen saver client is bound to the fake runner and a scratch
/// selection file.
@MainActor
private struct SaverFixture {
  let root: URL
  let extensionURL: URL
  let indexURL: URL
  let runner = FakeCommandRunner()
  let model: IdleScreenAppModel

  var extensionPath: String { extensionURL.path }

  init(
    registrations: [String]? = nil,
    selected: String = saverIdentifier,
    embedsExtension: Bool = true
  ) async throws {
    let root = FileManager.default.temporaryDirectory
      .appending(path: UUID().uuidString, directoryHint: .isDirectory)
    self.root = root
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    extensionURL = root.appending(
      path: "Saver.appex", directoryHint: .isDirectory)
    indexURL = root.appending(path: "Index.plist")
    try Self.writeSelection(selected, to: indexURL)
    runner.setRegistrations(registrations ?? [extensionURL.path])
    model = IdleScreenAppModel(
      bundle: Bundle(for: SaverTestBundleMarker.self),
      agentIntegrationDependencies: .init(
        sharedPaths: nil,
        appGroupIdentifier: nil,
        legacyConfigurationURLs: [],
        codexHookSettingsURL: root.appending(path: "codex.json"),
        claudeHookSettingsURL: root.appending(path: "claude.json"),
        agentControlExecutableURL: root.appending(path: "idlescreenctl"),
        clock: { Date(timeIntervalSince1970: 1_800_000_000) },
        loadAgentSignals: { store, date in try store.read(at: date) }
      ),
      saverClients: .init(
        extensionURL: embedsExtension ? extensionURL : nil,
        registration: embedsExtension
          ? ScreenSaverRegistrationClient(
            bundleIdentifier: saverIdentifier,
            commandRunner: runner,
            hostRefresher: FakeHostRefresher(runner: runner))
          : nil,
        selection: embedsExtension
          ? ScreenSaverSelectionClient(
            expectedBundleIdentifier: saverIdentifier, indexURL: indexURL)
          : nil,
        activation: ScreenSaverActivationClient(commandRunner: runner)
      )
    )
    let model = model
    try await until { model.hasFinishedRefresh }
    runner.clearLog()
  }

  static func writeSelection(_ provider: String, to url: URL) throws {
    let propertyList: [String: Any] = [
      "AllSpacesAndDisplays": ["Idle": ["Content": ["Choices": [["Provider": provider]]]]]
    ]
    try PropertyListSerialization.data(fromPropertyList: propertyList, format: .binary, options: 0)
      .write(to: url)
  }

  func select(_ provider: String) throws {
    try Self.writeSelection(provider, to: indexURL)
  }

  func perform(_ action: SaverAction) async throws {
    action.perform(on: model)
    try await finishActions()
  }

  func finishActions() async throws {
    try await until { !model.isRegistering && !model.isStartingScreenSaver }
  }

  func openSettings() async throws {
    model.openScreenSaverSettings()
    try await until { model.saverActionStatus != "Opening Screen Saver Settings…" }
  }

  func refresh() async throws {
    model.refresh()
    try await until { !model.isRefreshing }
  }

  /// The commands a successful action sends when this build is already the only registration and is selected.
  func commandsWhenReady(_ action: SaverAction) -> [CommandRequest] {
    switch action {
    case .register: assessment
    case .start: assessment + [startRequest]
    case .forceRepair:
      assessment + [pluginkit("-a", extensionPath)] + convergence + [hostRefreshRequest]
        + convergence
    }
  }

  func remove() {
    try? FileManager.default.removeItem(at: root)
  }
}

@MainActor
@Suite("Screen saver setup actions")
struct SaverActionTests {
  @Test("registering a selected screen saver opens no settings")
  func registerSelected() async throws {
    let fixture = try await SaverFixture(registrations: [])
    defer { fixture.remove() }
    let model = fixture.model

    model.registerExtension()
    #expect(model.isRegistering)
    #expect(model.saverActionStatus == "Registering the embedded extension with macOS…")
    try await fixture.finishActions()

    #expect(
      fixture.runner.requests
        == assessment + [pluginkit("-a", fixture.extensionPath)] + convergence
        + [hostRefreshRequest] + convergence)
    #expect(model.saverActionStatus == "IdleScreen is registered and selected. Setup is complete.")
    #expect(model.saverActionError == nil)
    #expect(model.lastError == nil)
    #expect(model.registrationAssessment.isCurrentBuild)
    #expect(model.selection?.isSelectedEverywhere == true)
    #expect(model.hasFreshSaverStatus)
  }

  @Test("registering an unselected screen saver opens settings once")
  func registerUnselected() async throws {
    let fixture = try await SaverFixture(selected: otherIdentifier)
    defer { fixture.remove() }
    let model = fixture.model

    try await fixture.perform(.register)

    #expect(fixture.runner.requests == assessment + [settingsRequest])
    #expect(
      model.saverActionStatus
        == "The extension is registered. Setup is complete once IdleScreen is selected in Screen Saver Settings."
    )
    #expect(model.saverActionError == nil)
    #expect(model.lastError == nil)
    #expect(model.registrationAssessment.isCurrentBuild)
    #expect(model.selection?.providers == [otherIdentifier])
  }

  @Test("a failed command is reported and clears the busy state", arguments: SaverAction.allCases)
  func actionFailure(action: SaverAction) async throws {
    let fixture = try await SaverFixture()
    defer { fixture.remove() }
    let model = fixture.model
    let before = model.registrationAssessment
    let selection = model.selection
    fixture.runner.fail { $0.executable == "/usr/bin/pluginkit" }

    try await fixture.perform(action)

    let message = "/usr/bin/pluginkit exited with status 1: scripted failure"
    #expect(fixture.runner.requests == [selectedStatus])
    #expect(model.saverActionError == message)
    #expect(model.lastError == message)
    #expect(model.saverActionStatus == nil)
    #expect(!model.isRegistering)
    #expect(!model.isStartingScreenSaver)
    #expect(model.registrationAssessment == before)
    #expect(model.selection == selection)
  }

  @Test("starting a registered, selected screen saver only opens ScreenSaverEngine")
  func startReady() async throws {
    let fixture = try await SaverFixture()
    defer { fixture.remove() }
    let model = fixture.model

    model.startScreenSaver()
    #expect(model.isStartingScreenSaver)
    #expect(
      model.saverActionStatus == "Checking registration and the current macOS selection…")
    try await fixture.finishActions()

    #expect(fixture.runner.requests == fixture.commandsWhenReady(.start))
    #expect(
      fixture.runner.requests.filter { $0.executable == "/usr/bin/open" } == [startRequest])
    #expect(model.saverActionStatus == "macOS accepted the request to start IdleScreen.")
    #expect(model.saverActionError == nil)
    #expect(model.lastError == nil)
    #expect(model.registrationAssessment.isCurrentBuild)
    #expect(model.selection?.isSelectedEverywhere == true)
  }

  @Test(
    "starting repairs a stale or missing registration first",
    arguments: [[stalePath], []])
  func startRepairs(registrations: [String]) async throws {
    let fixture = try await SaverFixture(registrations: registrations)
    defer { fixture.remove() }
    let model = fixture.model
    #expect(!model.registrationAssessment.isCurrentBuild)

    try await fixture.perform(.start)

    // `repair` assesses again before it changes anything.
    var expected = assessment + assessment
    expected += registrations.map { pluginkit("-r", $0) }
    expected += [pluginkit("-a", fixture.extensionPath)]
    expected += convergence + [hostRefreshRequest] + convergence + [startRequest]
    #expect(fixture.runner.requests == expected)
    #expect(model.registrationAssessment.isCurrentBuild)
    #expect(model.saverActionStatus == "macOS accepted the request to start IdleScreen.")
    #expect(model.saverActionError == nil)
    #expect(!model.isStartingScreenSaver)
  }

  @Test("starting an unselected screen saver opens settings instead")
  func startUnselected() async throws {
    let fixture = try await SaverFixture(selected: otherIdentifier)
    defer { fixture.remove() }
    let model = fixture.model

    try await fixture.perform(.start)

    #expect(fixture.runner.requests == assessment + [settingsRequest])
    #expect(!fixture.runner.requests.contains(startRequest))
    #expect(
      model.saverActionStatus
        == "The extension is registered. Setup is complete once IdleScreen is selected in Screen Saver Settings."
    )
    #expect(model.saverActionError == nil)
    #expect(model.selection?.isSelectedEverywhere == false)
    #expect(!model.isStartingScreenSaver)
  }

  @Test("a start command that fails is reported")
  func startCommandFailure() async throws {
    let fixture = try await SaverFixture()
    defer { fixture.remove() }
    let model = fixture.model
    fixture.runner.fail { $0 == startRequest }

    try await fixture.perform(.start)

    #expect(fixture.runner.requests == fixture.commandsWhenReady(.start))
    #expect(model.saverActionError == "scripted failure")
    #expect(model.lastError == "scripted failure")
    #expect(model.saverActionStatus == nil)
    #expect(!model.isStartingScreenSaver)
  }

  @Test("force repair re-registers even a current registration")
  func forceRepair() async throws {
    let fixture = try await SaverFixture(selected: otherIdentifier)
    defer { fixture.remove() }
    let model = fixture.model

    model.forceRepairExtension()
    #expect(model.isRegistering)
    #expect(
      model.saverActionStatus == "Refreshing the screen saver registration and macOS host…")
    try await fixture.finishActions()

    #expect(fixture.runner.requests == fixture.commandsWhenReady(.forceRepair))
    #expect(
      model.saverActionStatus == "Screen saver registration and the macOS host were refreshed.")
    #expect(model.saverActionError == nil)
    #expect(model.lastError == nil)
    #expect(model.registrationAssessment.isCurrentBuild)
    #expect(model.selection?.providers == [otherIdentifier])
  }

  @Test("opening Screen Saver Settings reports success or failure", arguments: [false, true])
  func openSettings(fails: Bool) async throws {
    let fixture = try await SaverFixture()
    defer { fixture.remove() }
    let model = fixture.model
    if fails { fixture.runner.fail { $0 == settingsRequest } }

    try await fixture.openSettings()

    #expect(fixture.runner.requests == [settingsRequest])
    #expect(model.saverActionStatus == (fails ? nil : "Screen Saver Settings opened."))
    #expect(model.saverActionError == (fails ? "scripted failure" : nil))
    #expect(model.lastError == (fails ? "scripted failure" : nil))
  }

  @Test("a build with no extension reports it and sends nothing", arguments: SaverAction.allCases)
  func missingExtension(action: SaverAction) async throws {
    let fixture = try await SaverFixture(embedsExtension: false)
    defer { fixture.remove() }
    let model = fixture.model

    action.perform(on: model)

    let message = "The embedded screen saver extension is missing from this app build."
    #expect(model.lastError == message)
    #expect(model.saverActionError == message)
    #expect(model.saverActionStatus == nil)
    #expect(!model.isRegistering)
    #expect(!model.isStartingScreenSaver)
    #expect(model.selection == nil)
    #expect(fixture.runner.requests.isEmpty)
  }

  @Test("a build with no extension finishes a status check without asking macOS")
  func missingExtensionRefresh() async throws {
    let fixture = try await SaverFixture(embedsExtension: false)
    defer { fixture.remove() }
    let model = fixture.model

    model.refresh()

    #expect(model.hasFinishedRefresh)
    #expect(!model.isRefreshing)
    #expect(!model.hasFreshSaverStatus)
    #expect(model.selection == nil)
    #expect(fixture.runner.requests.isEmpty)
  }

  @Test(
    "a second action is ignored while one runs",
    arguments: SaverAction.allCases, SaverAction.allCases)
  func secondActionIgnored(first: SaverAction, second: SaverAction) async throws {
    let fixture = try await SaverFixture()
    defer { fixture.remove() }
    let model = fixture.model
    fixture.runner.holdNextRequest()
    first.perform(on: model)
    defer { fixture.runner.releaseHeldRequest() }
    try await until { fixture.runner.isHolding }
    let status = model.saverActionStatus
    let busy = [model.isRegistering, model.isStartingScreenSaver]

    // An action that starts clears this right away, so a duplicate shows up without waiting for its commands.
    model.lastError = "untouched"

    second.perform(on: model)

    #expect(model.lastError == "untouched")
    #expect(model.saverActionStatus == status)
    #expect([model.isRegistering, model.isStartingScreenSaver] == busy)
    fixture.runner.releaseHeldRequest()
    try await fixture.finishActions()
    #expect(fixture.runner.requests == fixture.commandsWhenReady(first))
  }

  @Test("a status check publishes what it finds")
  func refreshSuccess() async throws {
    let fixture = try await SaverFixture(registrations: [], selected: otherIdentifier)
    defer { fixture.remove() }
    let model = fixture.model
    fixture.runner.setRegistrations([fixture.extensionPath])
    try fixture.select(saverIdentifier)
    model.lastError = "older"

    model.refresh()
    #expect(model.isRefreshing)
    #expect(!model.hasFreshSaverStatus)
    try await until { !model.isRefreshing }

    #expect(fixture.runner.requests == assessment)
    #expect(model.registrationAssessment.isCurrentBuild)
    #expect(model.selection?.isSelectedEverywhere == true)
    #expect(model.hasFreshSaverStatus)
    #expect(model.lastError == nil)
  }

  @Test("a failed status check drops the selection and reports why", arguments: [false, true])
  func refreshFailure(selectionUnreadable: Bool) async throws {
    let fixture = try await SaverFixture()
    defer { fixture.remove() }
    let model = fixture.model
    let before = model.registrationAssessment
    #expect(model.selection != nil)
    if selectionUnreadable {
      try PropertyListSerialization.data(fromPropertyList: ["x"], format: .binary, options: 0)
        .write(to: fixture.indexURL)
    } else {
      fixture.runner.fail { $0.executable == "/usr/bin/pluginkit" }
    }

    try await fixture.refresh()

    #expect(
      model.lastError
        == (selectionUnreadable
          ? "The macOS wallpaper store has an unexpected root value."
          : "/usr/bin/pluginkit exited with status 1: scripted failure"))
    #expect(model.selection == nil)
    #expect(!model.hasFreshSaverStatus)
    #expect(model.hasFinishedRefresh)
    #expect(model.registrationAssessment == before)
    #expect(model.saverActionError == nil)
  }

  @Test(
    "a status check clears an action failure only if the screen saver became ready",
    arguments: [false, true])
  func refreshAfterFailure(wasReady: Bool) async throws {
    let fixture = try await SaverFixture(selected: wasReady ? saverIdentifier : otherIdentifier)
    defer { fixture.remove() }
    let model = fixture.model
    fixture.runner.fail { $0 == settingsRequest }
    try await fixture.openSettings()
    #expect(model.saverActionError == "scripted failure")
    try fixture.select(saverIdentifier)

    try await fixture.refresh()

    #expect(model.saverActionError == (wasReady ? "scripted failure" : nil))
    #expect(model.lastError == nil)
    #expect(model.selection?.isSelectedEverywhere == true)
  }
}
