import AppKit
import SwiftUI

#if IDLESCREEN_APP_COMPILE_GATE
  import Testing

  @MainActor
  @Suite("Keyboard game offscreen views")
  struct KeyboardGameRenderTests {
    @Test(arguments: KeyboardGameLayout.allCases)
    func firstSoundsHideTheLetterUntilHelp(layout: KeyboardGameLayout) throws {
      var baseline: [UInt32]?
      for word in KeyboardGameQuestion.soundWords.values.joined() {
        let lesson = KeyboardGameLesson(
          progress: .init(stage: .findLetter, question: .firstSound(word)), level: .firstSounds)
        var display = KeyboardGameDisplay(lesson: lesson, layout: layout)
        let frame = KeyboardGameBoard(display: display, reduceMotion: true).render()
        #expect(frame.hands.isEmpty)
        #expect(frame.pixels.prefix(66 * frame.width).contains { $0 != 0xff00_0000 })
        let keyboard = Array(frame.pixels.dropFirst(66 * frame.width))
        if let baseline { #expect(baseline == keyboard) }
        baseline = keyboard
        display.showTap = true
        let helped = KeyboardGameBoard(display: display, reduceMotion: true).render()
        #expect(helped.hands.count == 1)
        display.revealKey = true
        let answer = KeyboardGameBoard(display: display, reduceMotion: true).render()
        #expect(answer.hands.count == 1)
        #expect(answer.pixels != helped.pixels)
      }
    }

    @Test func invitationLooksDifferentFromTheFirstA() throws {
      let size = try #require(KeyboardGameRenderFixture.sizes.first)
      let invitation = try KeyboardGameRenderFixture.invitation.render(size: size)
      let firstA = try KeyboardGameRenderFixture.explore.render(size: size)
      #expect(invitation.tiffRepresentation != firstA.tiffRepresentation)
    }

    @Test func reducedMotionCutsDirectlyToTheRestingFrame() throws {
      for fixture in KeyboardGameRenderFixture.allCases {
        guard let display = fixture.display else { continue }
        let board = KeyboardGameBoard(display: display, reduceMotion: true)
        for time in [0.0, 0.15, 0.4, 1.5, 4.5] {
          #expect(!board.moves(at: time))
          #expect(board.pose(at: time, waiting: time) == .init())
        }
      }
    }

    @Test func swingIsBoundedAndOnlyARewardTurnsThroughTheBack() {
      let board = KeyboardGameBoard(
        display: .init(question: .spellWord("CAT")), reduceMotion: false)
      let swing = KeyboardGameBoard.swing
      #expect(board.pose(at: 1.5, waiting: 1.5).angle == swing)
      #expect(board.pose(at: 4.5, waiting: 4.5).angle == -swing)
      var answer = board.display
      answer.celebrating = true
      answer.typedCount = 3
      let reward = KeyboardGameBoard(display: answer, reduceMotion: false)
      let duration = KeyboardGameBoard.turnDuration
      let halfway = reward.pose(at: duration / 2, waiting: 0)
      #expect(abs(halfway.angle - .pi) < 0.0001)
      #expect(reward.pose(at: duration, waiting: 1).angle == 0)
      #expect(!reward.moves(at: duration))
      #expect(reward.render().pixels == reward.render(reward.pose(at: 1, waiting: 1)).pixels)
      let reading = KeyboardGameBoard(
        display: .init(question: .readAndDo(.space, picture: "CAT")), reduceMotion: false)
      #expect(!reading.moves(at: 0))
      let invitation = KeyboardGameBoard(display: .init(), reduceMotion: false)
      #expect(invitation.moves(at: 0))
      #expect(invitation.pose(at: 0.85, waiting: 0).tap.lift > 0)
    }

    @Test func gloveTracksKeyTravelAndLoopsAtThirtyFramesPerSecond() throws {
      let frames = KeyboardGameCanvas.gloveFrames
      #expect(frames.count == 51)
      let first = try #require(frames.first)
      #expect(first.width == 208 && first.height == 208)
      let board = KeyboardGameBoard(display: .init(), reduceMotion: false)
      let contact = board.pose(at: 0, waiting: 0)
      #expect(contact == board.pose(at: 1.7, waiting: 0))
      let still = board.render()
      let pressed = board.render(contact)
      let rest = try #require(still.hands.first)
      let touch = try #require(pressed.hands.first)
      #expect(touch.y == rest.y + 3)
      #expect(still.pixels != pressed.pixels)
      let indices = (0..<51).map { board.pose(at: Double($0) / 30, waiting: 0).tap.index }
      #expect(indices == Array(0..<51))
      let lifted = board.render(board.pose(at: 0.85, waiting: 0))
      let raised = try #require(lifted.hands.first)
      #expect(raised.y > touch.y)
      #expect(lifted.pixels == still.pixels)
    }

    @Test func closingTheWindowStopsTheAnimation() throws {
      _ = NSApplication.shared
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 1280, height: 800),
        styleMask: .borderless, backing: .buffered, defer: false)
      let board = KeyboardGameBoard(
        display: .init(question: .spellWord("CAT")), reduceMotion: false)
      let canvas = KeyboardGameCanvas()
      canvas.show(board)
      #expect(canvas.wake == nil)
      window.contentView = canvas
      let pending = try #require(canvas.wake)
      #expect(!pending.isCancelled)
      canvas.show(board)
      #expect(canvas.wake == pending)
      window.contentView = nil
      #expect(pending.isCancelled)
      #expect(canvas.wake == nil)
      let still = KeyboardGameCanvas()
      still.show(KeyboardGameBoard(display: board.display, reduceMotion: true))
      window.contentView = still
      #expect(still.wake == nil)
      window.contentView = nil
    }

    @Test func integerScalingFitsTheBackingPixels() {
      for (width, height) in [
        (1280, 800), (1440, 900), (1513, 983), (2560, 1440), (3024, 1964), (3456, 2234),
        (5120, 2880),
      ] {
        let pixels = CGRect(x: 0, y: 0, width: width, height: height)
        let target = KeyboardGameCanvas.target(in: pixels)
        let scale = target.width / 320
        #expect(target == target.integral && pixels.contains(target))
        #expect(scale == floor(scale) && target.height == 200 * scale)
        #expect((scale + 1) * 320 > pixels.width || (scale + 1) * 200 > pixels.height)
      }
    }

    @Test func hostedGamePreservesExactPixelBlocksInBothAppearances() throws {
      let size = NSSize(width: 1_280, height: 800)
      let fixture = KeyboardGameRenderFixture.findExact
      let light = try fixture.render(size: size)
      let dark = try fixture.render(size: size, dark: true)
      for bitmap in [light, dark] {
        // One source pixel spans four output pixels. Test across the big key's edge.
        let outside = try #require(bitmap.colorAt(x: 539, y: 136)?.usingColorSpace(.sRGB))
        let edge = try #require(bitmap.colorAt(x: 540, y: 136))
        let inside = try #require(bitmap.colorAt(x: 543, y: 136))
        #expect(
          outside.redComponent == 0 && outside.greenComponent == 0 && outside.blueComponent == 0)
        #expect(edge == inside && edge.greenComponent > 0.5)
      }
    }

    @Test func keyboardAndPromptsUseDistinctGlyphs() {
      var glyphs = Set<[UInt32]>()
      for letter in #"ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789`~!@#$%^&*()-_=+[]{}\|;:'",.<>/?"# {
        var tile = KeyboardGameRenderer.Frame(width: 16, height: 16)
        tile.text(String(letter), 8, 8)
        let distinct = glyphs.insert(tile.pixels)
        #expect(distinct.inserted)
        #expect(tile.pixels.contains { $0 != 0xff00_0000 })
      }
    }

    @Test func lowercasePromptsFitTheCapAndKeepTheCapitalKeyboard() throws {
      var prompts = Set<[UInt32]>()
      let keyboard = 66 * 320
      for letter in KeyboardGamePicture.alphabet {
        var display = KeyboardGameDisplay(independent: true, question: .findLetter(letter))
        let capital = KeyboardGameBoard(display: display, reduceMotion: true).render()
        display.lowercase = true
        let lower = KeyboardGameBoard(display: display, reduceMotion: true).render()
        #expect(lower.pixels[keyboard...] == capital.pixels[keyboard...])
        #expect(lower.pixels[..<keyboard] != capital.pixels[..<keyboard], "\(letter)")
        let unique = prompts.insert(Array(lower.pixels[..<keyboard]))
        #expect(unique.inserted, "\(letter)")
        let face = CGRect(x: 138, y: 9, width: 44, height: 43)
        let glyph = try #require(inkBounds(0xff00_0000, in: face, frame: lower), "\(letter)")
        #expect(face.insetBy(dx: 1, dy: 1).contains(glyph), "\(letter)")
        #expect(abs(glyph.midY - face.midY) <= 1, "\(letter)")
      }
    }

    @Test(arguments: KeyboardGameLayout.allCases)
    func independentAnswersStartUnmarkedBeforeTheRegionAndKey(layout: KeyboardGameLayout) {
      var display = KeyboardGameDisplay(
        layout: layout, lowercase: true, independent: true, question: .findLetter("G"))
      func render() -> KeyboardGameRenderer.Frame {
        KeyboardGameBoard(display: display, reduceMotion: true).render()
      }
      let plain = render()
      #expect(plain.hands.isEmpty)
      #expect(highlightedKeys(plain, layout: layout, top: 66).isEmpty)
      display.showTap = true
      let region = render()
      #expect(
        highlightedKeys(region, layout: layout, top: 66) == [
          .letter("F"), .letter("G"), .letter("H"),
        ])
      display.revealKey = true
      let exact = render()
      #expect(highlightedKeys(exact, layout: layout, top: 66) == [.letter("G")])
      #expect(exact.hands.count == 1)
    }

    @Test(arguments: [false, true])
    func pictureMatchRevealsOneGloveAndWaitsForTheMatchingNumber(miss: Bool) throws {
      let suite = "keyboard.match-hint.\(UUID().uuidString)"
      let defaults = try #require(UserDefaults(suiteName: suite))
      defer { defaults.removePersistentDomain(forName: suite) }
      let preferences = KeyboardGamePreferences(defaults: defaults)
      preferences.level = .matchWords
      let question = KeyboardGameQuestion.matchWord("CAT", choices: ["DOG", "CAT", "PIG"])
      let history = [true, false]
      preferences.saveProgress(
        .init(stage: .matchWord, firstTryHistory: history, question: question))
      var time = 0.0
      let play = KeyboardGamePlay(
        preferences: preferences, speech: SilentKeyboardGameSpeech(), now: { time })
      defer { play.close() }
      play.speakPrompt()
      if miss { play.press(.number(1)) }

      time = 4.99
      play.tick()
      let plain = KeyboardGameBoard(display: play.display, reduceMotion: true).render()
      #expect(plain.hands.isEmpty)
      time = 5
      play.tick()
      let choices = KeyboardGameBoard(display: play.display, reduceMotion: true).render()
      #expect(choices.hands.map(\.x) == (miss ? [169, 273] : [65, 169, 273]))
      time = 9.99
      play.tick()
      #expect(play.display.matchHint == nil)
      #expect(preferences.loadProgress().assisted == nil)

      time = 10
      play.tick()
      let exact = KeyboardGameBoard(display: play.display, reduceMotion: true).render()
      #expect(exact.hands.map(\.x) == [169])
      #expect(play.display.matchHint == 2)
      #expect(preferences.loadProgress().assisted == true)
      play.close()

      let reopened = KeyboardGamePlay(
        preferences: preferences, speech: SilentKeyboardGameSpeech(), now: { time })
      defer { reopened.close() }
      reopened.speakPrompt()
      time = 610
      reopened.tick()
      reopened.press(.number(miss ? 3 : 4))
      #expect(reopened.display.question == question && !reopened.display.celebrating)
      #expect(reopened.display.matchHint == 2)
      #expect(preferences.loadProgress().firstTryHistory == history)
      reopened.press(.number(2))
      #expect(reopened.display.celebrating)
      #expect(reopened.display.matchHint == nil)
      #expect(preferences.loadProgress().question != question)
      #expect(preferences.loadProgress().firstTryHistory == history)
      #expect(preferences.loadProgress().assisted == nil)
    }

    @Test(arguments: 0...9)
    func countingRendersTheSetBeforeGivingTheAnswer(digit: Int) throws {
      var group = KeyboardGameCounting(demonstrating: digit)
      group.word = "EGG"
      group.demonstration = false
      var arrangements = Set<[UInt32]>()
      for arrangement in 0...2 {
        group.arrangement = arrangement
        let display = KeyboardGameDisplay(counting: group, question: .findLetter("B"))
        let board = KeyboardGameBoard(display: display, reduceMotion: false)
        let frame = board.render()
        #expect(!board.moves(at: 0))
        #expect(frame.hands.isEmpty)
        #expect(!frame.pixels.contains(KeyboardGameCap.target.ink[1]))
        #expect(hasFrameMargin(frame, pixels: 7))
        let area = frame.pixels[(36 * frame.width)..<(113 * frame.width)]
        arrangements.insert(Array(area))
        #expect(visibleEggs(in: area, width: frame.width) == digit)
        if digit == 0 {
          #expect(area.contains(KeyboardGameRenderer.inks[4][0]))
        }
      }
      #expect(arrangements.count == (digit == 0 ? 1 : 3))

      var display = KeyboardGameDisplay(counting: group, showTap: true)
      let help = KeyboardGameBoard(display: display, reduceMotion: true).render()
      #expect(display.countingHint == .space)
      #expect(help.hands.count == 1)
      display.revealKey = true
      let exact = KeyboardGameBoard(display: display, reduceMotion: true).render()
      let hand = try #require(exact.hands.first)
      let x = 34 + ((digit + 9) % 10) * 28
      #expect(abs(hand.x - Double(x)) == 8)
      #expect(exact.pixels[116 * exact.width + x] == KeyboardGameCap.target.ink[0])
      #expect(hand.mirrored == (digit == 0))
      #expect(hasFrameMargin(exact, pixels: 7))
    }

    // Each solid egg has one uninterrupted span on a scanline. A blank line separates rows.
    private func visibleEggs(in pixels: ArraySlice<UInt32>, width: Int) -> Int {
      let egg = Set(KeyboardGameRenderer.inks[0])
      var total = 0
      var widest = 0
      for start in stride(from: pixels.startIndex, to: pixels.endIndex, by: width) {
        var spans = 0
        var inside = false
        for pixel in pixels[start..<(start + width)] {
          let filled = egg.contains(pixel)
          if filled && !inside { spans += 1 }
          inside = filled
        }
        if spans == 0 { total += widest }
        widest = spans > 0 ? max(widest, spans) : 0
      }
      return total + widest
    }

    @Test func spaceAndDemonstrationMarkOneObjectAtATime() {
      let green = KeyboardGameCap.target.ink[0]
      var badge = KeyboardGameRenderer.Frame(width: 16, height: 16)
      badge.cap("1", x: 8, y: 8, size: 16, style: .target, scale: 1)
      let pixelsPerBadge = badge.pixels.filter { $0 == green }.count
      #expect(pixelsPerBadge > 0)
      var group = KeyboardGameCounting(demonstrating: 9)
      group.word = "DOG"
      for demo in [false, true] {
        group.demonstration = demo
        for counted in 0...group.target {
          group.counted = counted
          #expect(group.visibleObjects == group.target)
          let display = KeyboardGameDisplay(counting: group)
          let frame = KeyboardGameBoard(display: display, reduceMotion: true).render()
          let groupArea = demo ? 75..<192 : 36..<113
          let pixels = frame.pixels[(groupArea.lowerBound * 320)..<(groupArea.upperBound * 320)]
          #expect(pixels.filter { $0 == green }.count == counted * pixelsPerBadge)
          #expect(frame.hands.count == (!demo && counted == group.target ? 1 : 0))
          #expect(hasFrameMargin(frame, pixels: 7))
        }
      }
    }

    @Test(arguments: KeyboardGameLayout.allCases)
    func layoutHasThePhysicalAnsiRows(layout: KeyboardGameLayout) throws {
      let keys = KeyboardGameKeyboard.keys(for: layout)
      let isMac = layout == .macBook
      #expect(keys.count == (isMac ? 78 : 84))
      let letters = keys.compactMap { key -> String? in
        if case .letter(let letter) = key.input { return letter }
        return nil
      }
      #expect(letters.joined() == "QWERTYUIOPASDFGHJKLZXCVBNM")
      let digits = keys.compactMap { key -> Int? in
        if case .number(let digit) = key.input { return digit }
        return nil
      }
      #expect(digits == Array(1...9) + [0])
      let functionRow = keys.filter(\.isFunctionRow).map(\.legend)
      #expect(
        functionRow == [.text("ESC")] + (1...12).map { .text("F\($0)") }
          + (isMac ? [.touchID] : [.text("PRT"), .text("DEL"), .text("LED")]))
      let navigation = keys.filter {
        [.text("HOM"), .text("PGU"), .text("PGD"), .text("END")].contains($0.legend)
      }
      if isMac {
        #expect(navigation.isEmpty)
        #expect(KeyboardGameDisplay().layout == .macBook)
      } else {
        #expect(
          navigation.map(\.legend) == [.text("HOM"), .text("PGU"), .text("PGD"), .text("END")])
        #expect(Set(navigation.map(\.x)).count == 1)
        #expect(navigation.map(\.y) == navigation.map(\.y).sorted())
      }

      let q = try #require(keys.first { $0.input == .letter("Q") })
      let a = try #require(keys.first { $0.input == .letter("A") })
      let z = try #require(keys.first { $0.input == .letter("Z") })
      #expect(q.x < a.x && a.x < z.x && q.y < a.y && a.y < z.y)

      let space = try #require(keys.first { $0.input == .space })
      let left = try #require(keys.first { $0.input == .arrow(.left) })
      let up = try #require(keys.first { $0.input == .arrow(.up) })
      let down = try #require(keys.first { $0.input == .arrow(.down) })
      let right = try #require(keys.first { $0.input == .arrow(.right) })
      #expect(space.width > 4 * q.width)
      #expect(space.x < left.x && left.x < up.x && up.x == down.x && down.x < right.x)
      #expect(up.y < down.y && left.y == down.y && right.y == down.y)
      #expect(up.height == down.height)
      if isMac {
        #expect(down.height < space.height)
      } else {
        #expect(down.height == space.height)
      }
    }

    @Test(arguments: KeyboardGameLayout.allCases)
    func functionKeycapsAreBlankUntilTheReadingHints(layout: KeyboardGameLayout) throws {
      let fixtures: [(KeyboardGameRenderFixture, Int, Bool)] = [
        (.invitation, 40, false), (.findLetter, 66, false), (.findExact, 66, false),
        (.readSpaceHint, 46, true), (.readRightHint, 46, true),
      ]
      let functionKeys = KeyboardGameKeyboard.keys(for: layout).filter(\.isFunctionRow)
      let legendInk = KeyboardGameRenderer.inks[5][4]
      for (fixture, top, labeled) in fixtures {
        var display = try #require(fixture.display)
        display.layout = layout
        let frame = KeyboardGameBoard(display: display, reduceMotion: true).render()
        for key in functionKeys {
          let start = top + key.y - key.height / 2
          let cap = frame.pixels[start * frame.width + key.x]
          #expect(cap == KeyboardGameCap.keyboard.ink[0], "\(fixture) must keep the keycap")
          let drawn = (start..<(start + key.height)).contains { y in
            let x = key.x - key.width / 2
            let left = y * frame.width + x
            return frame.pixels[left..<(left + key.width)].contains(legendInk)
          }
          #expect(drawn == labeled, "\(fixture) must show labels only in reading hints")
        }
      }
    }

    @Test(arguments: KeyboardGameLayout.allCases)
    func compactLegendsHaveClearGapsBetweenGlyphs(layout: KeyboardGameLayout) {
      let top = 40
      var frame = KeyboardGameRenderer.Frame(width: 320, height: 200)
      frame.keyboard(target: .letter("B"), layout: layout, top: top, exact: true)
      let ink = KeyboardGameRenderer.inks[5][4]
      for key in KeyboardGameKeyboard.keys(for: layout) {
        guard case .text(let label, shifted: nil) = key.legend, key.input == nil else { continue }
        let start = key.x - (label.count * 4 - 1) / 2
        let center = top + key.y - 1
        func columnContainsInk(_ x: Int) -> Bool {
          (center - 2...center + 2).contains { frame.pixels[$0 * frame.width + x] == ink }
        }
        for i in label.indices {
          let index = label.distance(from: label.startIndex, to: i)
          let column = start + index * 4
          let hasGlyph = (column...column + 2).contains(where: columnContainsInk)
          #expect(hasGlyph, "\(label)")
          if index < label.count - 1 {
            let gapIsClear = !columnContainsInk(column + 3)
            #expect(gapIsClear, "\(label)")
          }
        }
      }
    }

    @Test(arguments: KeyboardGameLayout.allCases)
    func shiftedSymbolsAreCenteredAboveBrightPrimaryLegends(layout: KeyboardGameLayout) throws {
      let top = 40
      var frame = KeyboardGameRenderer.Frame(width: 320, height: 200)
      frame.keyboard(target: .letter("B"), layout: layout, top: top, exact: true)
      let gray = KeyboardGameRenderer.inks[5][4]
      let white = KeyboardGameCap.keyboard.ink[5]
      for key in KeyboardGameKeyboard.keys(for: layout) {
        guard case .text(let label, shifted: .some(let shifted)) = key.legend else { continue }
        let capTop = top + key.y - key.height / 2
        let capLeft = key.x - key.width / 2
        let region = CGRect(x: capLeft, y: capTop, width: key.width, height: key.height)
        let main = try #require(inkBounds(white, in: region, frame: frame), "\(label)")
        let alternate = try #require(inkBounds(gray, in: region, frame: frame), "\(shifted)")
        #expect(abs(main.midX - CGFloat(key.x)) <= 1, "\(label)")
        #expect(abs(alternate.midX - CGFloat(key.x)) <= 1, "\(shifted)")
        #expect(alternate.maxY + 2 <= main.minY, "\(shifted) and \(label) need two clear rows")
        #expect(main.midY - alternate.midY >= 7, "\(label)")
        #expect(region.insetBy(dx: 2, dy: 2).contains(main.union(alternate)), "\(label)")
      }
    }

    private func inkBounds(
      _ ink: UInt32, in region: CGRect, frame: KeyboardGameRenderer.Frame
    ) -> CGRect? {
      var bounds = CGRect.null
      for y in Int(region.minY)..<Int(region.maxY) {
        for x in Int(region.minX)..<Int(region.maxX) where frame.pixels[y * frame.width + x] == ink
        {
          bounds = bounds.union(CGRect(x: x, y: y, width: 1, height: 1))
        }
      }
      return bounds.isNull ? nil : bounds
    }

    @Test(arguments: KeyboardGameLayout.allCases)
    func keyboardHighlightsEitherTheRegionOrTheExactPhysicalKey(layout: KeyboardGameLayout) {
      let top = 66
      var area = KeyboardGameRenderer.Frame(width: 320, height: 200)
      area.keyboard(target: .letter("P"), layout: layout, top: top, exact: false)
      #expect(
        highlightedKeys(area, layout: layout, top: top) == [
          .letter("I"), .letter("O"), .letter("P"),
        ])
      for letter in KeyboardGamePicture.alphabet {
        var exact = KeyboardGameRenderer.Frame(width: 320, height: 200)
        exact.tap = KeyboardGameTap(elapsed: 0.85)
        exact.keyboard(
          target: .letter(letter), layout: layout, top: top, exact: true, pointing: true)
        let highlighted = highlightedKeys(exact, layout: layout, top: top)
        #expect(highlighted == [.letter(letter)])
        let fits = hasFrameMargin(exact, pixels: 7)
        #expect(fits, "\(letter)")
      }
    }

    @Test(arguments: KeyboardGameLayout.allCases)
    func readingHighlightsOnlyTheMatchingSpaceOrArrowKey(layout: KeyboardGameLayout) throws {
      let top = 46
      for fixture in [
        KeyboardGameRenderFixture.readSpaceHint, .readUpHint, .readDownHint, .readLeftHint,
        .readRightHint,
      ] {
        var display = try #require(fixture.display)
        display.layout = layout
        let key = try #require(
          KeyboardGameKeyboard.keys(for: layout).first { $0.input == display.hint })
        let board = KeyboardGameBoard(display: display, reduceMotion: false)
        for time in [0.0, 0.85] {
          let frame = board.render(board.pose(at: time, waiting: time))
          let travel = key.height < 12 ? 2 : 3
          let offset = time == 0 ? travel : 0
          let highlighted = highlightedKeys(frame, layout: layout, top: top, offset: offset)
          #expect(highlighted == [display.hint])
          if case .arrow = key.legend {
            #expect(frame.pixels[(top + key.y - 1 + offset) * frame.width + key.x] == 0xff00_0000)
          }
          let hand = try #require(frame.hands.first)
          #expect(hand.mirrored == (key.x > frame.width - 34))
          #expect(hand.x >= 24 && hand.x <= 296)
          let fits = hasFrameMargin(frame, pixels: 7)
          #expect(fits, "\(fixture) at \(time)s")
        }
      }
    }

    private func hasFrameMargin(_ frame: KeyboardGameRenderer.Frame, pixels margin: Int) -> Bool {
      frame.pixels.enumerated().allSatisfy { i, pixel in
        guard pixel != 0xff00_0000 else { return true }
        let x = i % frame.width
        let y = i / frame.width
        return x >= margin && x < frame.width - margin && y >= margin && y < frame.height - margin
      }
    }

    private func highlightedKeys(
      _ frame: KeyboardGameRenderer.Frame, layout: KeyboardGameLayout, top: Int, offset: Int = 0
    )
      -> [KeyboardGameKey?]
    {
      let targetInk = KeyboardGameCap.target.ink[0]
      return KeyboardGameKeyboard.keys(for: layout).filter { key in
        let row = top + key.y - key.height / 2
        return (0...offset).contains { delta in
          frame.pixels[(row + delta) * frame.width + key.x - 4] == targetInk
        }
      }.map(\.input)
    }

    @Test(arguments: KeyboardGameLayout.allCases)
    func keyboardLayoutsFitThe16InchMacBookPro(layout: KeyboardGameLayout) throws {
      let size = NSSize(width: 3_456, height: 2_234)
      for fixture in [
        KeyboardGameRenderFixture.invitation, .findTap, .findExact, .readSpaceHint,
        .readUpHint, .readDownHint, .readLeftHint, .readRightHint,
      ] {
        try autoreleasepool {
          let bitmap = try fixture.render(size: size, layout: layout)
          #expect(bitmap.pixelsWide == Int(size.width))
          #expect(bitmap.pixelsHigh == Int(size.height))
          #expect(fixture.contentFits(bitmap), "\(fixture) should fit the 16-inch screen")
        }
      }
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
  case lowercase, lowercaseTap, lowercaseExact
  case countZero, countOne, countTwo, countThree, countFour, countFive, countSix, countSeven,
    countEight, countNine, countTap, countSpace, countGuided, countExact, countDemo, countDemoHint,
    countReward
  case findLetter, findTap, findWrongPressed, findLetterWrong, findSecondMiss, findExact,
    findSuccess, findReward
  case spellStart, spellWord, spellPressed, spellMiddle, spellWrong, spellLast, spellLastPressed,
    spellSuccess
  case matchWord, matchStudy, matchTap, matchExact, matchWrongPressed, matchWordWrong, matchRetry,
    matchTwoWrong, matchSuccess, matchReward
  case readAndDo, readWrong, readSpaceHint, readSpacePressed, readSpaceSuccess
  case readArrow, readUpHint, readDownHint, readLeftHint, readRightHint, readArrowPressed,
    readArrowSuccess
  case readLetter, readLetterHint, readLetterPressed, readLetterSuccess
  case typeCat, typeCatHalfway, typeCatHint, typeCatPressed, typeCatLast, typeCatSuccess
  case settingsOff, settingsWithoutAccessibility, settingsWithAccessibility

  static let sizes = [NSSize(width: 1_280, height: 800), NSSize(width: 2_560, height: 1_440)]

  @MainActor
  @ViewBuilder private func content(layout: KeyboardGameLayout) -> some View {
    if let display = display(on: layout) {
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

  private func display(on layout: KeyboardGameLayout) -> KeyboardGameDisplay? {
    guard var display else { return nil }
    display.layout = layout
    return display
  }

  fileprivate var display: KeyboardGameDisplay? {
    let find = KeyboardGameQuestion.findLetter("B")
    let cat = KeyboardGameQuestion.spellWord("CAT")
    let match = KeyboardGameQuestion.matchWord("CAT", choices: ["DOG", "CAT", "PIG"])
    let type = KeyboardGameQuestion.readAndDo(.word("CAT"), picture: "CAT")
    switch self {
    case .invitation: return .init(lesson: KeyboardGameLesson(), introduce: true)
    case .lowercase, .lowercaseTap, .lowercaseExact:
      return .init(
        lowercase: true, independent: true, question: .findLetter("G"),
        showTap: self == .lowercaseTap, revealKey: self == .lowercaseExact)
    case .countZero: return counting(0)
    case .countOne: return counting(1)
    case .countTwo: return counting(2, arrangement: 2)
    case .countThree: return counting(3, arrangement: 1)
    case .countFour: return counting(4, arrangement: 2)
    case .countFive: return counting(5)
    case .countSix: return counting(6, arrangement: 1)
    case .countSeven: return counting(7, arrangement: 2)
    case .countEight: return counting(8)
    case .countNine: return counting(9, arrangement: 1)
    case .countTap: return counting(3)
    case .countSpace: return counting(3, counted: 1)
    case .countGuided: return counting(9, arrangement: 1, counted: 9)
    case .countExact: return counting(0)
    case .countDemo: return counting(6, counted: 3)
    case .countDemoHint:
      var display = counting(6)
      display.showTap = true
      return display
    case .countReward: return counting(4, arrangement: 2)
    case .explore: return .init(question: .explore("A"))
    case .explorePressed, .exploreReduced:
      return .init(
        question: .explore("B"), pressedKey: .letter("B"), pressCount: 1, pressEffect: .explore)
    case .exploreTap: return .init(question: .explore("B"), showTap: true, exampleLetter: "C")
    case .findLetter: return .init(question: find)
    case .findTap: return .init(question: find, showTap: true)
    case .findWrongPressed:
      return .init(
        question: find, pressedKey: .letter("D"), pressCount: 1, pressEffect: .compare("D"))
    case .findLetterWrong: return .init(question: find, pressCount: 1, pressEffect: .compare("D"))
    case .findSecondMiss:
      return .init(question: find, revealKey: true, pressCount: 2, pressEffect: .compare("P"))
    case .findExact: return .init(question: find, showTap: true, revealKey: true)
    case .findSuccess: return .init(question: find, celebrating: true, pressedKey: .letter("B"))
    case .findReward: return .init(question: find, celebrating: true)
    case .spellStart: return .init(question: cat, showTap: true)
    case .spellWord: return .init(question: cat, typedCount: 1, showTap: true)
    case .spellPressed: return .init(question: cat, typedCount: 1, pressedKey: .letter("C"))
    case .spellMiddle: return .init(question: cat, typedCount: 1)
    case .spellWrong: return .init(question: cat, typedCount: 1, pressEffect: .retry)
    case .spellLast: return .init(question: cat, typedCount: 2, showTap: true)
    case .spellLastPressed:
      return .init(question: cat, typedCount: 3, celebrating: true, pressedKey: .letter("T"))
    case .spellSuccess: return .init(question: cat, typedCount: 3, celebrating: true)
    case .matchWord: return .init(question: match)
    case .matchStudy:
      return .init(question: .matchWord("CAT", choices: ["BUS", "CAT", "KEY"]), showTap: true)
    case .matchTap: return .init(question: match, showTap: true)
    case .matchExact: return .init(question: match, revealKey: true)
    case .matchWrongPressed:
      return .init(question: match, pressedKey: .number(1), fadedChoices: [1])
    case .matchWordWrong: return .init(question: match, fadedChoices: [1])
    case .matchRetry: return .init(question: match, showTap: true, fadedChoices: [1])
    case .matchTwoWrong: return .init(question: match, fadedChoices: [1, 3])
    case .matchSuccess: return .init(question: match, celebrating: true, pressedKey: .number(2))
    case .matchReward: return .init(question: match, celebrating: true)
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
    case .readArrowPressed:
      return .init(
        question: .readAndDo(.arrow(.right), picture: "FOX"), typedCount: 1, revealKey: true,
        celebrating: true, pressedKey: .arrow(.right), pressedHint: .arrow(.right))
    case .readArrowSuccess: return instruction(.arrow(.up), success: true)
    case .readLetter: return instruction(.letter("M"))
    case .readLetterHint: return instruction(.letter("M"), hint: true)
    case .readLetterPressed:
      return .init(
        question: .readAndDo(.letter("M"), picture: "FOX"), typedCount: 1, revealKey: true,
        celebrating: true, pressedKey: .letter("M"), pressedHint: .letter("M"))
    case .readLetterSuccess: return instruction(.letter("M"), success: true)
    case .typeCat: return .init(question: type)
    case .typeCatHalfway: return .init(question: type, typedCount: 1)
    case .typeCatHint: return .init(question: type, typedCount: 1, revealKey: true)
    case .typeCatPressed:
      return .init(
        question: type, typedCount: 2, pressedKey: .letter("A"), pressedHint: .letter("A"))
    case .typeCatLast: return .init(question: type, typedCount: 2, revealKey: true)
    case .typeCatSuccess: return .init(question: type, typedCount: 3, celebrating: true)
    case .settingsOff, .settingsWithoutAccessibility, .settingsWithAccessibility: return nil
    }
  }

  private func counting(_ digit: Int, arrangement: Int = 0, counted: Int = 0) -> KeyboardGameDisplay
  {
    var group = KeyboardGameCounting(demonstrating: digit)
    group.demonstration = self == .countDemo || self == .countDemoHint
    group.arrangement = arrangement
    group.counted = counted
    return .init(
      counting: group, showTap: self == .countTap || self == .countSpace,
      revealKey: self == .countExact, celebrating: self == .countReward,
      pressedKey: self == .countSpace ? .space : nil)
  }

  private func instruction(
    _ instruction: KeyboardGameInstruction, hint: Bool = false, success: Bool = false
  ) -> KeyboardGameDisplay {
    .init(question: .readAndDo(instruction, picture: "FOX"), revealKey: hint, celebrating: success)
  }

  @MainActor
  func render(
    size: NSSize, dark: Bool = false, layout: KeyboardGameLayout = .macBook
  ) throws -> NSBitmapImageRep {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless,
      backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    // The game scales in backing pixels. Capture at the window's native density.
    let points =
      display == nil ? size : window.convertFromBacking(NSRect(origin: .zero, size: size)).size
    window.setContentSize(points)
    let view = NSHostingView(
      rootView: content(layout: layout).frame(width: points.width, height: points.height)
        .environment(\.colorScheme, dark ? .dark : .light))
    window.contentView = view
    view.setFrameSize(points)
    view.layoutSubtreeIfNeeded()
    guard
      let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)
    else { throw CocoaError(.fileWriteUnknown) }
    bitmap.size = points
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
