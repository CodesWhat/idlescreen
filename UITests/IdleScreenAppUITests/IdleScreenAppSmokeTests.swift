import XCTest

/// Launches the companion app with an isolated defaults suite and setup marked
/// complete, then walks the five top-level sections. CI-only: these tests take
/// over the screen, so run them by hand only on a machine you are not using.
@MainActor
final class IdleScreenAppSmokeTests: XCTestCase {
  private static let sections = ["Scene", "Aquarium", "Displays", "Agents", "Settings"]

  /// An element that only exists inside each section's own root view, so a wrong
  /// child behind the right wrapper identifier fails.
  private static let contentIdentifiers = [
    "Scene": "scene-library-picker",
    "Aquarium": "aquarium-title",
    "Displays": "displays-refresh",
    "Agents": "agents-privacy-note",
    "Settings": "settings-refresh",
  ]

  private var app: XCUIApplication!
  private var storeDirectory: URL!

  override func setUp() async throws {
    continueAfterFailure = false
    storeDirectory = FileManager.default.temporaryDirectory
      .appending(path: "idlescreen-ui-smoke-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: storeDirectory, withIntermediateDirectories: true)
    app = XCUIApplication()
    app.launchArguments = [
      "-IdleScreenUITesting", "YES",
      "-IdleScreenSetupCompleted", "YES",
      "--aquarium-store-path", storeDirectory.appending(path: "aquarium.json").path,
    ]
    app.launch()
  }

  override func tearDown() async throws {
    app?.terminate()
    if let storeDirectory {
      try? FileManager.default.removeItem(at: storeDirectory)
    }
  }

  private func root(_ section: String) -> XCUIElement {
    app.descendants(matching: .any)["destination-root-\(section)"]
  }

  private func sectionControl(_ section: String) -> XCUIElement {
    let scoped = app.radioGroups["App section"].radioButtons[section]
    return scoped.exists ? scoped : app.radioButtons[section]
  }

  private func select(_ section: String) {
    let control = sectionControl(section)
    XCTAssertTrue(control.waitForExistence(timeout: 10), "\(section) control is missing")
    control.click()
    assertContent(of: section)
  }

  private func assertContent(of section: String) {
    XCTAssertTrue(root(section).waitForExistence(timeout: 10), "\(section) root never appeared")
    let identifier = Self.contentIdentifiers[section] ?? ""
    XCTAssertTrue(
      app.descendants(matching: .any)[identifier].waitForExistence(timeout: 10),
      "\(section) content (\(identifier)) never appeared")
  }

  func testMainWindowAppears() {
    XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 30))
    XCTAssertTrue(app.staticTexts["IdleScreen"].firstMatch.waitForExistence(timeout: 10))
  }

  func testSceneIsTheInitialSection() {
    XCTAssertTrue(root("Scene").waitForExistence(timeout: 30))
    assertContent(of: "Scene")
  }

  func testEverySectionControlExists() {
    XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 30))
    for section in Self.sections {
      XCTAssertTrue(
        sectionControl(section).waitForExistence(timeout: 10), "\(section) control is missing")
    }
  }

  func testAquariumAndDisplaysSectionsShowTheirRoot() {
    XCTAssertTrue(root("Scene").waitForExistence(timeout: 30))
    select("Aquarium")
    select("Displays")
  }

  func testAgentsAndSettingsSectionsShowTheirRoot() {
    XCTAssertTrue(root("Scene").waitForExistence(timeout: 30))
    select("Agents")
    select("Settings")
  }

  func testReturningToSceneShowsItsRoot() {
    XCTAssertTrue(root("Scene").waitForExistence(timeout: 30))
    select("Settings")
    select("Scene")
  }
}
