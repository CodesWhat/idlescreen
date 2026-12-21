import XCTest

@MainActor
final class IdleScreenAppSmokeTests: XCTestCase {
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

  @discardableResult
  private func element(_ identifier: String) -> XCUIElement {
    let item = app.descendants(matching: .any)[identifier].firstMatch
    XCTAssertTrue(item.waitForExistence(timeout: 15), "Missing \(identifier)")
    return item
  }

  func testMainWindowAppears() {
    XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 30))
    element("gallery-settings")
  }

  func testGalleryOpensFirst() {
    for id in ["aquarium", "camera", "pixelMaterials"] {
      element("scene-library-\(id)")
    }
  }

  func testCameraOpensOnSample() {
    element("scene-library-camera").click()
    element("camera-preview-toggle")
    element("camera-treatment")
    XCTAssertTrue(app.buttons["Live Preview"].exists)
  }

  func testAquariumOpensTankManager() {
    element("scene-library-aquarium").click()
    element("manage-tank").click()
    element("aquarium-title")
  }

  func testSettingsPages() {
    element("gallery-settings").click()
    for (section, content) in [
      ("Displays", "displays-refresh"), ("Agent Overlays", "agents-privacy-note"),
      ("Diagnostics", "settings-refresh"),
    ] {
      let button = app.radioButtons[section].firstMatch
      XCTAssertTrue(button.waitForExistence(timeout: 10))
      button.click()
      element(content)
    }
  }

  func testBackRestoresGallery() {
    element("scene-library-camera").click()
    element("camera-preview-toggle")
    app.buttons["All Screen Savers"].firstMatch.click()
    element("scene-library-camera")
  }
}
