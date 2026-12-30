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

    @Test func picturesDecodeAtDisplayResolutionWithTransparency() throws {
      let pictures = KeyboardGamePicture.words + KeyboardGamePicture.letterPictures.values
      var urls: Set<URL> = []
      var bytes = 0
      for picture in pictures {
        let url = try #require(picture.url)
        if !urls.insert(url).inserted { continue }
        let data = try Data(contentsOf: url)
        bytes += data.count
        let image = try #require(NSBitmapImageRep(data: data))
        #expect(image.pixelsWide >= 1_300 && image.pixelsHigh >= 1_300)
        #expect(image.hasAlpha)
        #expect(image.colorAt(x: 0, y: 0)?.alphaComponent == 0)
        #expect(NSImage(contentsOf: url)?.isValid == true)
      }
      #expect(bytes < 12_000_000)
    }

    @Test func largestLayoutsFitAtFiveK() throws {
      let fixtures: [KeyboardGameRenderFixture] = [
        .invitation, .exploreTap, .findTap, .spellWord, .matchTap, .readRightHint,
      ]
      for fixture in fixtures {
        try autoreleasepool {
          let bitmap = try fixture.render(size: NSSize(width: 5_120, height: 2_880))
          let fits = fixture.contentFits(bitmap)
          #expect(fits, "\(fixture) should fit at 5K")
        }
      }
    }

    @Test(arguments: KeyboardGameRenderFixture.allCases)
    func viewsFitBothDisplaySizes(fixture: KeyboardGameRenderFixture) throws {
      for dark in [false, true] {
        for size in KeyboardGameRenderFixture.sizes {
          try autoreleasepool {
            let bitmap = try fixture.render(size: size, dark: dark)
            #expect(bitmap.pixelsWide == Int(size.width))
            #expect(bitmap.pixelsHigh == Int(size.height))
            let fits = fixture.contentFits(bitmap)
            #expect(fits, "\(fixture.rawValue) at \(size) was blank or clipped")
            if let directory = ProcessInfo.processInfo.environment[
              "IDLESCREEN_KEYBOARD_GAME_RENDER_DIR"]
            {
              try fixture.save(
                bitmap, dark: dark, to: URL(fileURLWithPath: directory, isDirectory: true))
            }
          }
        }
      }
    }
  }
#endif

enum KeyboardGameRenderFixture: String, CaseIterable {
  case invitation, explore, explorePressed, exploreTap, exploreReduced
  case findLetter, findTap, findLetterWrong, findSecondMiss, findExact, findSuccess
  case spellStart, spellWord, spellPressed, spellWrong, spellLast, spellSuccess
  case matchWord, matchTap, matchWordWrong, matchRetry, matchTwoWrong, matchSuccess
  case readAndDo, readWrong, readSpaceHint, readSpacePressed, readSpaceSuccess
  case readArrow, readUpHint, readDownHint, readLeftHint, readRightHint, readArrowSuccess
  case readLetter, readLetterHint, readLetterSuccess
  case typeCat, typeCatHalfway, typeCatHint, typeCatLast, typeCatSuccess
  case settingsOff, settingsWithoutAccessibility, settingsWithAccessibility

  static let sizes = [NSSize(width: 1_280, height: 800), NSSize(width: 2_560, height: 1_440)]

  @MainActor
  @ViewBuilder private var content: some View {
    if let display {
      KeyboardGameView(display: display, preferReducedMotion: self == .exploreReduced)
    } else {
      let hasAccess = self == .settingsWithAccessibility
      KeyboardGameSettingsSection(
        preferences: testPreferences(hasAccess: hasAccess), play: {},
        screenSaverDelay: { self == .settingsOff ? 0 : 600 }, accessibilityAccess: { hasAccess }
      )
      .frame(width: 620, alignment: .leading)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(DesignPalette.surface)
    }
  }

  private var display: KeyboardGameDisplay? {
    let find = KeyboardGameQuestion.findLetter("B")
    let cat = KeyboardGameQuestion.spellWord("CAT")
    let match = KeyboardGameQuestion.matchWord("CAT", choices: ["DOG", "CAT", "PIG"])
    let type = KeyboardGameQuestion.readAndDo(.word("CAT"), picture: "CAT")
    switch self {
    case .invitation: return .init(lesson: KeyboardGameLesson(), introduce: true)
    case .explore: return .init(question: .explore("A"))
    case .explorePressed, .exploreReduced:
      return .init(
        question: .explore("B"), pressedKey: .letter("B"), pressCount: 1, pressEffect: .explore)
    case .exploreTap: return .init(question: .explore("B"), showTap: true, exampleLetter: "C")
    case .findLetter: return .init(question: find)
    case .findTap: return .init(question: find, showTap: true)
    case .findLetterWrong: return .init(question: find, pressCount: 1, pressEffect: .compare("D"))
    case .findSecondMiss:
      return .init(question: find, revealKey: true, pressCount: 2, pressEffect: .compare("P"))
    case .findExact: return .init(question: find, showTap: true, revealKey: true)
    case .findSuccess: return .init(question: find, celebrating: true, pressedKey: .letter("B"))
    case .spellStart: return .init(question: cat, showTap: true)
    case .spellWord: return .init(question: cat, typedCount: 1, showTap: true)
    case .spellPressed: return .init(question: cat, typedCount: 1, pressedKey: .letter("C"))
    case .spellWrong: return .init(question: cat, typedCount: 1, pressEffect: .retry)
    case .spellLast: return .init(question: cat, typedCount: 2, showTap: true)
    case .spellSuccess: return .init(question: cat, typedCount: 3, celebrating: true)
    case .matchWord: return .init(question: match)
    case .matchTap: return .init(question: match, showTap: true)
    case .matchWordWrong: return .init(question: match, fadedChoices: [1])
    case .matchRetry: return .init(question: match, showTap: true, fadedChoices: [1])
    case .matchTwoWrong: return .init(question: match, fadedChoices: [1, 3])
    case .matchSuccess: return .init(question: match, celebrating: true, pressedKey: .number(2))
    case .readAndDo: return instruction(.space)
    case .readWrong: return .init(question: .readAndDo(.space, picture: "FOX"), pressEffect: .retry)
    case .readSpaceHint: return instruction(.space, hint: true)
    case .readSpacePressed:
      return .init(
        question: .readAndDo(.space, picture: "FOX"), typedCount: 1,
        revealKey: true, celebrating: true, pressedKey: .space, pressedHint: .space)
    case .readSpaceSuccess: return instruction(.space, success: true)
    case .readArrow: return instruction(.arrow(.right))
    case .readUpHint: return instruction(.arrow(.up), hint: true)
    case .readDownHint: return instruction(.arrow(.down), hint: true)
    case .readLeftHint: return instruction(.arrow(.left), hint: true)
    case .readRightHint: return instruction(.arrow(.right), hint: true)
    case .readArrowSuccess: return instruction(.arrow(.up), success: true)
    case .readLetter: return instruction(.letter("M"))
    case .readLetterHint: return instruction(.letter("M"), hint: true)
    case .readLetterSuccess: return instruction(.letter("M"), success: true)
    case .typeCat: return .init(question: type)
    case .typeCatHalfway: return .init(question: type, typedCount: 1)
    case .typeCatHint: return .init(question: type, typedCount: 1, revealKey: true)
    case .typeCatLast: return .init(question: type, typedCount: 2, revealKey: true)
    case .typeCatSuccess: return .init(question: type, typedCount: 3, celebrating: true)
    case .settingsOff, .settingsWithoutAccessibility, .settingsWithAccessibility: return nil
    }
  }

  private func instruction(
    _ instruction: KeyboardGameInstruction, hint: Bool = false, success: Bool = false
  ) -> KeyboardGameDisplay {
    .init(question: .readAndDo(instruction, picture: "FOX"), revealKey: hint, celebrating: success)
  }

  @MainActor
  func render(size: NSSize, dark: Bool = false) throws -> NSBitmapImageRep {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless,
      backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    let view = NSHostingView(
      rootView: content.frame(width: size.width, height: size.height)
        .environment(\.colorScheme, dark ? .dark : .light))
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
  func save(_ bitmap: NSBitmapImageRep, dark: Bool, to directory: URL) throws {
    let name =
      "\(rawValue)-\(dark ? "dark" : "light")-\(bitmap.pixelsWide)x\(bitmap.pixelsHigh).png"
    guard let png = bitmap.representation(using: .png, properties: [:]) else {
      throw CocoaError(.fileWriteUnknown)
    }
    try png.write(to: directory.appendingPathComponent(name), options: .atomic)
  }

  @MainActor
  private func testPreferences(hasAccess: Bool) -> KeyboardGamePreferences {
    let preferences = KeyboardGamePreferences()
    preferences.enabled = self != .settingsOff
    preferences.refreshSystemState(
      screenSaverDelay: { self == .settingsOff ? 0 : 600 }, accessibilityAccess: { hasAccess })
    return preferences
  }
}
