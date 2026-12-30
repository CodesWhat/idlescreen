import AppKit
import SwiftUI

#if IDLESCREEN_APP_COMPILE_GATE
  import Testing

  @MainActor
  @Suite("Keyboard game offscreen views")
  struct KeyboardGameRenderTests {
    @Test func invitationLooksDifferentFromTheFirstA() throws {
      let size = try #require(KeyboardGameRenderFixture.sizes.first)
      let invitation = try KeyboardGameRenderFixture.invitation.render(size: size)
      let firstA = try KeyboardGameRenderFixture.explore.render(size: size)
      #expect(invitation.tiffRepresentation != firstA.tiffRepresentation)
    }

    @Test func reduceMotionUsesOpacityWithNoOffset() {
      let movement = KeyboardGamePulse(pressCount: 1, active: true, size: 100, reduceMotion: false)
      let reduced = KeyboardGamePulse(pressCount: 1, active: true, size: 100, reduceMotion: true)
      #expect(movement.appearance(at: 1).offset < 0)
      #expect(movement.appearance(at: 1).opacity == 1)
      #expect(reduced.appearance(at: 1).offset == 0)
      #expect(reduced.appearance(at: 1).opacity < 1)
      #expect(reduced.appearance(at: 0).opacity == 1)
    }

    @Test(arguments: KeyboardGameRenderFixture.allCases)
    func viewsFitBothDisplaySizes(fixture: KeyboardGameRenderFixture) throws {
      for size in KeyboardGameRenderFixture.sizes {
        let bitmap = try fixture.render(size: size)
        #expect(bitmap.pixelsWide == Int(size.width))
        #expect(bitmap.pixelsHigh == Int(size.height))
        #expect(fixture.contentFits(bitmap), "\(fixture.rawValue) at \(size) was blank or clipped")
        if let directory = ProcessInfo.processInfo.environment[
          "IDLESCREEN_KEYBOARD_GAME_RENDER_DIR"]
        {
          try fixture.save(bitmap, to: URL(fileURLWithPath: directory, isDirectory: true))
        }
      }
    }
  }
#endif

enum KeyboardGameRenderFixture: String, CaseIterable {
  case invitation, findLetterWrong, matchWordWrong, typeCatHalfway, settingsVoice
  case explore, findLetter, spellWord, readAndDo
  case matchWordWithoutAccessibility, matchWordWithAccessibility
  case settingsWithoutAccessibility, settingsWithAccessibility

  static let sizes = [NSSize(width: 1_280, height: 800), NSSize(width: 2_560, height: 1_440)]

  @MainActor
  private var content: some View {
    Group {
      switch self {
      case .invitation:
        KeyboardGameView(display: .init(lesson: KeyboardGameLesson()))
      case .explore:
        KeyboardGameView(display: display(after: [.letter("A")]))
      case .findLetterWrong:
        KeyboardGameView(display: display(for: .findLetter("B"), after: [.letter("D")]))
      case .findLetter:
        KeyboardGameView(display: .init(question: .findLetter("B"), showKeyboard: true))
      case .spellWord:
        KeyboardGameView(display: .init(question: .spellWord("CAT"), typedCount: 1))
      case .matchWordWithoutAccessibility, .matchWordWithAccessibility:
        KeyboardGameView(
          display: .init(question: .matchWord("LEG", choices: ["EAR", "LEG", "GEM"])))
      case .matchWordWrong:
        KeyboardGameView(
          display: display(
            for: .matchWord("CAT", choices: ["DOG", "CAT", "PIG"]), after: [.number(1)]))
      case .readAndDo:
        KeyboardGameView(display: .init(question: .readAndDo(.space, picture: "FOX")))
      case .typeCatHalfway:
        KeyboardGameView(
          display: display(for: .readAndDo(.word("CAT"), picture: "CAT"), after: [.letter("C")]))
      case .settingsWithoutAccessibility, .settingsWithAccessibility, .settingsVoice:
        let hasAccess = self == .settingsWithAccessibility
        KeyboardGameSettingsSection(
          preferences: testPreferences(hasAccess: hasAccess), play: {}, screenSaverDelay: { 600 },
          accessibilityAccess: { hasAccess }
        )
        .frame(width: 620, alignment: .leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DesignPalette.surface)
      }
    }
  }

  private func display(
    for question: KeyboardGameQuestion? = nil, after keys: [KeyboardGameKey]
  ) -> KeyboardGameDisplay {
    var lesson = KeyboardGameLesson(
      progress: question.map { .init(stage: $0.stage, letterGroup: 3, question: $0) } ?? .init())
    var random = LessonRandom()
    for key in keys { _ = lesson.press(key, using: &random) }
    return KeyboardGameDisplay(lesson: lesson)
  }

  @MainActor
  func render(size: NSSize) throws -> NSBitmapImageRep {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless,
      backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: .aqua)
    let view = NSHostingView(
      rootView: content.frame(width: size.width, height: size.height)
        .environment(\.colorScheme, .light))
    window.contentView = view
    view.setFrameSize(size)
    view.layoutSubtreeIfNeeded()
    guard
      let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)
    else { throw CocoaError(.fileWriteUnknown) }
    bitmap.size = size
    view.cacheDisplay(in: view.bounds, to: bitmap)
    return bitmap
  }

  @MainActor
  func contentFits(_ bitmap: NSBitmapImageRep) -> Bool {
    guard let background = bitmap.colorAt(x: 0, y: 0)?.usingColorSpace(.sRGB) else { return false }
    let width = bitmap.pixelsWide
    let height = bitmap.pixelsHigh
    let inset = min(width, height) / 32
    var visibleSamples = 0
    for y in stride(from: 0, to: height, by: 8) {
      for x in stride(from: 0, to: width, by: 8) {
        guard let pixel = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
        let difference =
          abs(background.redComponent - pixel.redComponent)
          + abs(background.greenComponent - pixel.greenComponent)
          + abs(background.blueComponent - pixel.blueComponent)
        if difference > 0.15 {
          guard x >= inset, x < width - inset, y >= inset, y < height - inset else { return false }
          visibleSamples += 1
        }
      }
    }
    return visibleSamples > 20
  }

  @MainActor
  func save(_ bitmap: NSBitmapImageRep, to directory: URL) throws {
    let name = "\(rawValue)-\(bitmap.pixelsWide)x\(bitmap.pixelsHigh).png"
    guard let png = bitmap.representation(using: .png, properties: [:]) else {
      throw CocoaError(.fileWriteUnknown)
    }
    try png.write(to: directory.appendingPathComponent(name), options: .atomic)
  }

  @MainActor
  private func testPreferences(hasAccess: Bool) -> KeyboardGamePreferences {
    let preferences = KeyboardGamePreferences()
    preferences.enabled = true
    preferences.refreshSystemState(screenSaverDelay: { 600 }, accessibilityAccess: { hasAccess })
    return preferences
  }
}
