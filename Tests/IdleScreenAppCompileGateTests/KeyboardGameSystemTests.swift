import AppKit
import Carbon.HIToolbox
import Combine
import Testing

@MainActor
@Suite("Keyboard game settings and lifecycle")
struct KeyboardGameSystemTests {
  @Test func timedHelpIsPracticeEvenAfterReopening() throws {
    let suite = "keyboard.hints.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let prefs = KeyboardGamePreferences(defaults: defaults)
    for question in [
      KeyboardGameQuestion.findLetter("S"), .readAndDo(.letter("S"), picture: "SUN"),
    ] {
      let saved = KeyboardGameProgress(
        stage: question.stage, firstTryHistory: [true], question: question)
      prefs.saveProgress(saved)
      let clock = LessonClock()
      let game = KeyboardGamePlay(
        preferences: prefs, speech: SilentKeyboardGameSpeech(), now: { clock.time })
      game.speakPrompt()
      clock.time = 8
      game.tick()
      #expect(game.display.hint == .letter("S"))
      #expect(prefs.loadProgress().assisted == true)
      game.close()
      let next = KeyboardGamePlay(preferences: prefs, speech: SilentKeyboardGameSpeech())
      next.press(.letter("S"))
      #expect(next.display.celebrating)
      #expect(prefs.loadProgress().firstTryHistory == [true])
      if question.stage == .findLetter {
        #expect(prefs.loadProgress().letters?.capital.isEmpty == true)
        #expect(prefs.loadProgress().letters?.review == ["S"])
      } else {
        #expect(prefs.loadProgress().letters == nil)
      }
      #expect(prefs.loadProgress().assisted == nil)
      next.close()
    }
  }

  @Test func aHighScoreCannotSkipUnseenLettersOrLowercase() throws {
    let old = KeyboardGameProgress(
      stage: .findLetter, firstTryHistory: Array(repeating: true, count: 9),
      question: .findLetter("S"))
    let data = try JSONEncoder().encode(old)
    let saved = try JSONDecoder().decode(KeyboardGameProgress.self, from: data)
    var lesson = KeyboardGameLesson(progress: saved)
    var random = LessonRandom()
    for i in 0..<12 {
      let display = KeyboardGameDisplay(lesson: lesson)
      guard case .findLetter(let target) = display.question else {
        Issue.record("Expected a letter")
        return
      }
      #expect(display.independent)
      #expect(lesson.progress.letterGroup == 0)
      _ = lesson.press(.letter(target), using: &random)
      if i < 6 { #expect(!display.lowercase) }
    }
    #expect(lesson.progress.letterGroup == 1)
    #expect(lesson.progress.letters?.lowercase == Set(KeyboardGamePicture.groups[0]))
  }

  @Test func digitsDemonstrateThenSpaceCountsExactlyOncePerPress() throws {
    let suite = "keyboard.digits.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let prefs = KeyboardGamePreferences(defaults: defaults)
    let clock = LessonClock()
    let speech = RecordedKeyboardGameSpeech()
    let game = KeyboardGamePlay(preferences: prefs, speech: speech, now: { clock.time })
    game.speakPrompt()
    game.press(.number(3))
    #expect(game.display.counting?.demonstration == true)
    for count in 1...3 {
      clock.time += 0.86
      game.tick()
      #expect(game.display.counting?.counted == count)
    }
    #expect(speech.lines.suffix(4) == ["One.", "Two.", "Three.", "Three altogether."])
    let completed = speech.lines
    clock.time += 1
    game.press(.space)
    game.press(.space)
    #expect(speech.lines == completed)
    clock.time += 0.9
    game.tick()
    let question = try #require(game.display.counting)
    #expect(!question.demonstration && !question.helped)
    #expect((1...3).contains(question.target))
    for count in 1...question.target {
      game.press(.space)
      #expect(game.display.counting?.counted == count)
    }
    #expect(game.display.revealKey)
    game.press(.space)
    #expect(game.display.counting?.counted == question.target)
    game.close()
    let next = KeyboardGamePlay(preferences: prefs, speech: speech, now: { clock.time })
    defer { next.close() }
    #expect(next.display.counting?.helped == true && next.display.revealKey)
    next.press(.number(question.target))
    #expect(next.display.celebrating)
    #expect(prefs.numbers?.round.target != question.target)
    clock.time += 2
    next.tick()
    #expect(!next.display.celebrating)
    next.press(.letter("A"))
    #expect(next.display.counting == nil)
    #expect(next.display.question == .explore("A"))
    #expect(prefs.numbers?.active == false)
    prefs.startOver()
    #expect(prefs.numbers == nil && prefs.loadProgress() == .init())
  }

  @Test func countingAndLettersKeepSeparateSavedProgress() throws {
    let suite = "keyboard.separate.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let prefs = KeyboardGamePreferences(defaults: defaults)
    let saved = KeyboardGameProgress(stage: .findLetter, question: .findLetter("T"))
    prefs.saveProgress(saved)
    let clock = LessonClock()
    let game = KeyboardGamePlay(
      preferences: prefs, speech: SilentKeyboardGameSpeech(), now: { clock.time })
    defer { game.close() }
    game.press(.number(0))
    #expect(game.display.counting?.target == 0)
    clock.time = 2
    game.tick()
    let question = try #require(game.display.counting)
    #expect(!question.demonstration)
    game.press(.number(question.target + 1))
    #expect(game.display.counting?.misses == 1)
    clock.time = 13
    game.tick()
    #expect(!game.display.revealKey && prefs.numbers?.round.helped == true)
    for count in 1...question.target {
      clock.time += 0.86
      game.tick()
      #expect(game.display.counting?.counted == count)
      #expect(game.display.revealKey == (count == question.target))
    }
    game.press(.letter("T"))
    #expect(game.display.question == saved.question && !game.display.celebrating)
    #expect(prefs.loadProgress() == saved)
  }

  @Test func spaceTakesOverGuidedCountingWithoutSkippingOrDoubleCounting() throws {
    let suite = "keyboard.guided.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let prefs = KeyboardGamePreferences(defaults: defaults)
    var round = KeyboardGameCounting(demonstrating: 3)
    round.demonstration = false
    prefs.numbers = KeyboardGameNumberPlay(round: round)
    let clock = LessonClock()
    let speech = RecordedKeyboardGameSpeech()
    let game = KeyboardGamePlay(preferences: prefs, speech: speech, now: { clock.time })
    defer { game.close() }
    game.speakPrompt()
    clock.time = 5
    game.tick()
    #expect(prefs.numbers?.round.helped == false)
    clock.time = 10
    game.tick()
    #expect(speech.lines.last == "Let's count.")
    clock.time = 11
    game.tick()
    #expect(game.display.counting?.counted == 1)
    game.press(.space)
    clock.time = 12
    game.tick()
    #expect(game.display.counting?.counted == 2)
    game.press(.space)
    #expect(speech.lines.suffix(4) == ["One.", "Two.", "Three.", "Three altogether."])
    #expect(game.display.revealKey && prefs.numbers?.round.helped == true)
  }

  @Test func topRowDigitEventsIncludeZeroThroughNine() throws {
    for digit in 0...9 {
      let event = try #require(
        NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
          context: nil, characters: String(digit), charactersIgnoringModifiers: String(digit),
          isARepeat: false, keyCode: 0))
      #expect(KeyboardGameSystem.lessonKey(event) == .number(digit))
    }
  }

  @Test func roundAndSettingsSurviveReopenAndStartOverClearsOnlyProgress() throws {
    let suite = try #require(
      UserDefaults(suiteName: "com.idlescreen.game-tests.\(UUID().uuidString)"))
    let first = KeyboardGamePreferences(defaults: suite)
    #expect(!first.enabled)
    #expect(first.delay == .ten)
    first.enabled = true
    first.delay = .fifteen
    let progress = KeyboardGameProgress(
      stage: .spellWord, letterGroup: 3, firstTryHistory: [true, false],
      question: .spellWord("CAT"),
      misses: 1, typedCount: 2)
    first.saveProgress(progress)

    let reopened = KeyboardGamePreferences(defaults: suite)
    #expect(reopened.enabled)
    #expect(reopened.delay == .fifteen)
    #expect(reopened.loadProgress() == progress)
    var lesson = KeyboardGameLesson(progress: reopened.loadProgress())
    var random = LessonRandom()
    let completion = lesson.press(.letter("T"), using: &random)
    #expect(
      completion == .completed(.spellWord("CAT"), speech: ["T.", "Cat."])
    )
    #expect(lesson.progress.firstTryHistory == [true, false, false])

    reopened.startOver()
    #expect(reopened.loadProgress() == .init())
    #expect(reopened.enabled && reopened.delay == .fifteen)
  }

  @Test func layoutChoiceSurvivesStartOverAndSkipsDetectionWhenPinned() throws {
    let name = "com.idlescreen.game-tests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let prefs = KeyboardGamePreferences(defaults: defaults)
    #expect(prefs.layout == .automatic)
    var calls = 0
    for (choice, expected) in [
      (KeyboardGameLayoutChoice.macBook, KeyboardGameLayout.macBook), (.compact, .compact),
    ] {
      prefs.layout = choice
      prefs.startOver()
      let reopened = KeyboardGamePreferences(defaults: defaults)
      let selected = reopened.layout.resolve {
        calls += 1
        return .macBook
      }
      #expect(selected == expected)
    }
    #expect(calls == 0)
    defaults.set("unknown", forKey: "keyboardGame.layout")
    #expect(KeyboardGamePreferences(defaults: defaults).layout == .automatic)
  }

  @Test func automaticLayoutChecksOncePerGameAndFollowsReopening() {
    let preferences = KeyboardGamePreferences()
    let clock = LessonClock()
    var calls = 0
    for layout in [KeyboardGameLayout.compact, .macBook] {
      let play = KeyboardGamePlay(
        preferences: preferences, speech: SilentKeyboardGameSpeech(),
        detectLayout: {
          calls += 1
          return layout
        }, now: { clock.time })
      #expect(play.display.layout == layout)
      for letter in "ABCDEFGHIJKL" {
        play.press(.letter(String(letter)))
        #expect(play.display.layout == layout)
      }
      clock.time += 1.2
      play.tick()
      #expect(play.display.question?.stage == .findLetter)
      #expect(play.display.layout == layout)
      play.close()
    }
    #expect(calls == 2)
  }

  @Test func automaticLayoutIgnoresBuiltInAndVirtualKeyboards() {
    for transport in ["USB", "Bluetooth", "BluetoothLowEnergy", "Bluetooth Low Energy"] {
      #expect(KeyboardGameSystem.externalKeyboard(builtIn: false, transport: transport))
      #expect(KeyboardGameSystem.externalKeyboard(builtIn: nil, transport: transport))
      #expect(!KeyboardGameSystem.externalKeyboard(builtIn: true, transport: transport))
    }
    for transport in ["Virtual", "FIFO", nil] {
      #expect(!KeyboardGameSystem.externalKeyboard(builtIn: nil, transport: transport))
    }
  }

  @Test func corruptAndInvalidProgressStartFresh() throws {
    let suite = try #require(
      UserDefaults(suiteName: "com.idlescreen.game-tests.\(UUID().uuidString)"))
    let preferences = KeyboardGamePreferences(defaults: suite)
    suite.set(Data([0xFF, 0x00]), forKey: KeyboardGamePreferences.progressKey)
    #expect(preferences.loadProgress() == .init())

    let invalid = KeyboardGameProgress(
      stage: .spellWord, question: .spellWord("CAT"), typedCount: 3)
    preferences.saveProgress(invalid)
    #expect(preferences.loadProgress() == .init())
    #expect(KeyboardGameLesson(progress: invalid).progress == .init())
  }

  @Test(arguments: [
    KeyboardGameQuestion.spellWord("BUG"),
    .matchWord("TEA", choices: ["CUP", "TEA", "DOG"]),
    .readAndDo(.word("JAM"), picture: "CAT"),
    .readAndDo(.space, picture: "POT"),
  ])
  func savedQuestionsWithRemovedWordsUseTheCorruptProgressFallback(
    question: KeyboardGameQuestion
  ) throws {
    let suite = try #require(
      UserDefaults(suiteName: "com.idlescreen.game-tests.\(UUID().uuidString)"))
    let preferences = KeyboardGamePreferences(defaults: suite)
    preferences.enabled = true
    preferences.delay = .fifteen
    let progress = KeyboardGameProgress(
      stage: question.stage, letterGroup: 3, firstTryHistory: [true, false],
      question: question, misses: 1, typedCount: question.length - 1)
    preferences.saveProgress(progress)

    let reopened = KeyboardGamePreferences(defaults: suite)
    #expect(reopened.loadProgress() == .init())
    #expect(reopened.enabled && reopened.delay == .fifteen)
  }

  @Test func systemStateReflectsAccessibilityChangesOnRefresh() {
    let preferences = KeyboardGamePreferences()
    preferences.refreshSystemState(screenSaverDelay: { 600 }, accessibilityAccess: { false })
    #expect(preferences.screenSaverSeconds == 600)
    #expect(!preferences.hasAccessibilityAccess)

    preferences.refreshSystemState(screenSaverDelay: { 0 }, accessibilityAccess: { true })
    #expect(preferences.screenSaverSeconds == 0)
    #expect(preferences.hasAccessibilityAccess)

    preferences.refreshSystemState(screenSaverDelay: { nil }, accessibilityAccess: { false })
    #expect(preferences.screenSaverSeconds == nil)
    #expect(!preferences.hasAccessibilityAccess)
  }

  @Test func exactlyTheAdultChordExits() {
    let required: NSEvent.ModifierFlags = [.control, .option, .command]
    #expect(KeyboardGameSystem.isExit(keyCode: UInt16(kVK_ANSI_K), modifiers: required))
    #expect(
      KeyboardGameSystem.isExit(
        keyCode: UInt16(kVK_ANSI_K), modifiers: required.union([.capsLock, .function, .numericPad]))
    )
    for missing: NSEvent.ModifierFlags in [.control, .option, .command] {
      #expect(
        !KeyboardGameSystem.isExit(
          keyCode: UInt16(kVK_ANSI_K), modifiers: required.subtracting(missing)))
    }
    #expect(
      !KeyboardGameSystem.isExit(keyCode: UInt16(kVK_ANSI_K), modifiers: required.union(.shift)))
    #expect(
      !KeyboardGameSystem.isExit(keyCode: UInt16(kVK_ANSI_K), modifiers: required.union(.help)))
    #expect(!KeyboardGameSystem.isExit(keyCode: UInt16(kVK_ANSI_J), modifiers: required))
  }

  @Test func eachIdleRequirementCanBlockAnOtherwiseReadyGame() {
    let ready = KeyboardGameIdleState(
      enabled: true, idleSeconds: 600, delay: .ten, screenLocked: false, sessionActive: true,
      displaySleepPrevented: false, gameOpen: false, inputSinceClose: true,
      setupOrFilePanelOpen: false)
    #expect(ready.shouldStart)
    let blocking: [(WritableKeyPath<KeyboardGameIdleState, Bool>, Bool)] = [
      (\.enabled, false), (\.screenLocked, true), (\.sessionActive, false),
      (\.displaySleepPrevented, true), (\.gameOpen, true), (\.inputSinceClose, false),
      (\.setupOrFilePanelOpen, true),
    ]
    for (property, value) in blocking {
      var idle = ready
      idle[keyPath: property] = value
      #expect(!idle.shouldStart)
    }
    var idle = ready
    idle.idleSeconds = 599.99
    #expect(!idle.shouldStart)
    idle.idleSeconds = .infinity
    #expect(!idle.shouldStart)
  }

  @Test func rearmingRequiresNewHIDInput() {
    #expect(KeyboardGameIdleState.hasInputSinceClose(now: 100, idleSeconds: 100, closedAt: nil))
    #expect(!KeyboardGameIdleState.hasInputSinceClose(now: 100, idleSeconds: 10, closedAt: 90))
    #expect(!KeyboardGameIdleState.hasInputSinceClose(now: 200, idleSeconds: 111, closedAt: 90))
    #expect(KeyboardGameIdleState.hasInputSinceClose(now: 200, idleSeconds: 109, closedAt: 90))
  }

  @Test func screenSaverWarningIncludesEqualDelaysAndIgnoresNever() {
    #expect(KeyboardGameDelay.allCases.map(\.rawValue) == [5, 10, 15, 20])
    #expect(KeyboardGameDelay.ten.screenSaverStartsFirst(after: 300))
    #expect(KeyboardGameDelay.ten.screenSaverStartsFirst(after: 600))
    #expect(!KeyboardGameDelay.ten.screenSaverStartsFirst(after: 601))
    #expect(!KeyboardGameDelay.ten.screenSaverStartsFirst(after: 0))
    #expect(!KeyboardGameDelay.ten.screenSaverStartsFirst(after: nil))
  }

  @Test func presentationOptionsUseTheDocumentedRequiredPairings() {
    let options = KeyboardGameSystem.presentationOptions(allowScreenCornerOption: false)
    let expected: NSApplication.PresentationOptions = [
      .hideDock, .hideMenuBar, .disableAppleMenu, .disableProcessSwitching, .disableForceQuit,
      .disableSessionTermination, .disableHideApplication,
    ]
    #expect(options == expected)
    #expect(options.contains([.hideDock, .hideMenuBar]))
    #expect(options.isDisjoint(with: [.autoHideDock, .autoHideMenuBar, .autoHideToolbar]))
    if #available(macOS 27, *) {
      #expect(
        KeyboardGameSystem.presentationOptions() == expected.union(.init(rawValue: 1 << 15))
      )
    } else {
      #expect(KeyboardGameSystem.presentationOptions() == expected)
    }
  }

  @Test func focusReturnsAfterReleasingShortcutsAndBeforeChangingDockPolicy() {
    var events: [String] = []
    let cleanup = KeyboardGameCleanup { events.append("policy") }
    cleanup.restoreOnClose { events.append("presentation") }
    cleanup.restoreOnClose { events.append("hotkeys") }
    cleanup.close { events.append("activate") }
    cleanup.close { events.append("again") }
    #expect(events == ["hotkeys", "presentation", "activate", "policy"])
  }

  @Test func closeRestoresAllAcquiredEffectsOnceEvenIfReentered() {
    let cleanup = KeyboardGameCleanup()
    let effects = [
      "Dock", "monitor", "activation", "observers", "timer", "power", "presentation",
      "pointer", "speech", "windows",
    ]
    var remaining = Set(effects)
    var restored: [String] = []
    for effect in effects {
      cleanup.restoreOnClose {
        remaining.remove(effect)
        restored.append(effect)
        cleanup.close()
      }
    }
    cleanup.close()
    cleanup.close()
    #expect(cleanup.isClosed)
    #expect(remaining.isEmpty)
    #expect(restored == Array(effects.reversed()))
  }

  @Test func closePopsThePushedHotKeyModeOnlyOnce() {
    let cleanup = KeyboardGameCleanup()
    let request = UnsafeMutableRawPointer.allocate(byteCount: 1, alignment: 1)
    defer { request.deallocate() }
    var pushed: [OptionBits] = []
    var popped: [UnsafeMutableRawPointer] = []
    cleanup.suppressSystemShortcuts(
      push: { mode in
        pushed.append(mode)
        return request
      },
      pop: { popped.append($0) })

    #expect(pushed == [OptionBits(kHIHotKeyModeAllDisabledExceptUniversalAccess)])
    #expect(popped.isEmpty)
    cleanup.close()
    cleanup.close()
    #expect(popped == [request])
  }

  @Test func closeSkipsPopWhenCarbonReturnsNoRequest() {
    let cleanup = KeyboardGameCleanup()
    cleanup.suppressSystemShortcuts(
      push: { _ in nil },
      pop: { _ in Issue.record("Cleanup tried to pop an unacquired hot key mode") })
    cleanup.close()
  }

  @Test func launchProbesAndUITestsDisableTheGame() {
    #expect(IdleScreenLaunchPolicy.allowsKeyboardGame(arguments: ["IdleScreen"]))
    #expect(
      !IdleScreenLaunchPolicy.allowsKeyboardGame(arguments: [
        "IdleScreen", "-IdleScreenUITesting", "YES",
      ]))
    #expect(
      !IdleScreenLaunchPolicy.allowsKeyboardGame(arguments: [
        "IdleScreen", "--idlescreen-lifecycle-probe=hidden",
      ]))
    #expect(
      !IdleScreenLaunchPolicy.allowsKeyboardGame(arguments: [
        "IdleScreen", "--idlescreen-configuration-probe-contrast=0.5",
      ]))
  }

  @Test func hintAndSilentSpeechCanBeUsedWithoutOpeningTheGame() {
    let suite = UserDefaults(suiteName: "com.idlescreen.game-tests.\(UUID().uuidString)")
    let preferences = KeyboardGamePreferences(defaults: suite)
    preferences.saveProgress(.init(stage: .findLetter, question: .findLetter("S")))
    let speech = RecordedKeyboardGameSpeech()
    let play = KeyboardGamePlay(preferences: preferences, speech: speech)
    play.speakPrompt()
    play.press(.letter("D"))
    #expect(!play.display.revealKey)
    #expect(play.display.pressEffect?.comparedLetter == "D")
    play.press(.letter("P"))
    #expect(play.display.revealKey)
    #expect(play.display.pressEffect?.comparedLetter == "P")
    #expect(
      speech.lines == [
        "Can you find S?", "That's D.", "Let's find S.", "That's P.", "Let's find S.",
      ])
    play.close()
    #expect(speech.didStop)
  }

  @Test func invitationSpeaksAndTheFirstAndSecondAPressesBothChangeTheDisplay() {
    let speech = RecordedKeyboardGameSpeech()
    let play = KeyboardGamePlay(preferences: KeyboardGamePreferences(), speech: speech)
    defer { play.close() }
    play.speakPrompt()
    #expect(play.display.question == nil)
    #expect(play.display.pressCount == 0)
    #expect(speech.lines == ["Press any letter or number!"])

    let invitation = play.display
    play.press(nil)
    play.press(.arrow(.down))
    #expect(play.display == invitation)
    #expect(speech.lines == ["Press any letter or number!"])

    play.press(.letter("A"))
    #expect(play.display.question == .explore("A"))
    #expect(play.display.pressEffect == .explore)
    #expect(play.display.pressCount == 1)
    play.press(.letter("A"))
    #expect(play.display.question == .explore("A"))
    #expect(play.display.pressEffect == .explore)
    #expect(play.display.pressCount == 2)
    #expect(speech.lines == ["Press any letter or number!", "A is for apple!", "A is for apple!"])
  }

  @Test func fadedChoicesSurviveResumeAndStayFadedDuringCelebration() throws {
    let suite = try #require(
      UserDefaults(suiteName: "com.idlescreen.game-tests.\(UUID().uuidString)"))
    let preferences = KeyboardGamePreferences(defaults: suite)
    let question = KeyboardGameQuestion.matchWord("CAT", choices: ["DOG", "CAT", "PIG"])
    preferences.saveProgress(.init(stage: .matchWord, question: question))
    let speech = RecordedKeyboardGameSpeech()
    let play = KeyboardGamePlay(preferences: preferences, speech: speech)
    play.speakPrompt()
    play.press(.number(1))
    #expect(play.display.fadedChoices == [1])
    #expect(speech.lines.isEmpty)
    play.close()

    let resumed = KeyboardGamePlay(preferences: preferences, speech: speech)
    defer { resumed.close() }
    #expect(resumed.display.fadedChoices == [1])
    resumed.press(.number(2))
    #expect(resumed.display.celebrating)
    #expect(resumed.display.fadedChoices == [1])
    #expect(preferences.loadProgress().fadedChoices == nil)
    #expect(speech.lines == ["Cat."])
  }

  @Test func hintsProgressFromRegionToKeyAndOnlyRepeatAtEightThenEveryTwentySeconds() throws {
    let suite = try #require(
      UserDefaults(suiteName: "com.idlescreen.game-tests.\(UUID().uuidString)"))
    let preferences = KeyboardGamePreferences(defaults: suite)
    preferences.saveProgress(.init(stage: .findLetter, question: .findLetter("S")))
    let speech = RecordedKeyboardGameSpeech()
    let clock = LessonClock()
    let play = KeyboardGamePlay(preferences: preferences, speech: speech, now: { clock.time })
    play.speakPrompt()
    #expect(play.display.independent && !play.display.showTap)
    #expect(play.display.hint == nil)
    play.press(.letter("D"))
    #expect(!play.display.showTap)
    #expect(play.display.pressedKey == .letter("D"))
    clock.time = 0.18
    play.tick()
    #expect(play.display.pressedKey == nil)
    clock.time = 4.99
    play.tick()
    #expect(!play.display.showTap)
    clock.time = 5
    play.tick()
    #expect(play.display.showTap)
    #expect(play.display.hint == nil)
    #expect(speech.lines.count == 3)
    clock.time = 8
    play.tick()
    #expect(play.display.hint == .letter("S"))
    #expect(speech.lines.last == "Can you find S?")
    clock.time = 27.99
    play.tick()
    #expect(speech.lines.count == 4)
    clock.time = 28
    play.tick()
    #expect(speech.lines.count == 5)
    play.close()
    clock.time = 60
    play.tick()
    #expect(speech.lines.count == 5)
  }

  @Test func completedRoundHoldsItsPictureBeforeIntroducingTheNewStage() throws {
    let suite = try #require(
      UserDefaults(suiteName: "com.idlescreen.game-tests.\(UUID().uuidString)"))
    let preferences = KeyboardGamePreferences(defaults: suite)
    preferences.saveProgress(
      .init(
        stage: .findLetter, letterGroup: 3, firstTryHistory: Array(repeating: true, count: 9),
        question: .findLetter("B"),
        letters: .init(
          capital: Set(KeyboardGamePicture.groups[3]), lowercase: Set(KeyboardGamePicture.groups[3])
        )))
    let speech = RecordedKeyboardGameSpeech()
    let clock = LessonClock()
    let play = KeyboardGamePlay(preferences: preferences, speech: speech, now: { clock.time })
    defer { play.close() }
    play.press(.letter("B"))
    #expect(play.display.pressedKey == .letter("B"))
    #expect(speech.lines == ["B."])
    clock.time = 1
    play.tick()
    play.press(.letter("A"))
    #expect(play.display.question == .findLetter("B"))
    #expect(play.display.celebrating && !play.display.showTap)
    #expect(play.display.pressedKey == nil)
    clock.time = 1.1
    play.tick()
    #expect(play.display.showTap && !play.display.celebrating)
    guard case .spellWord(let word) = play.display.question else {
      Issue.record("Expected a spelling round")
      return
    }
    #expect(speech.enqueued == ["\(word.capitalized).", "Let's spell it!"])
    #expect(play.display.hint != nil)
  }

  @Test func readingStartsUnaidedAndSilentThenShowsOnlyTheNextKey() throws {
    let suite = try #require(
      UserDefaults(suiteName: "com.idlescreen.game-tests.\(UUID().uuidString)"))
    let preferences = KeyboardGamePreferences(defaults: suite)
    let instructions: [KeyboardGameInstruction] = [
      .space, .arrow(.left), .letter("M"), .word("CAT"),
    ]
    for instruction in instructions {
      preferences.saveProgress(
        .init(stage: .readAndDo, question: .readAndDo(instruction, picture: "CAT")))
      let speech = RecordedKeyboardGameSpeech()
      let clock = LessonClock()
      let play = KeyboardGamePlay(preferences: preferences, speech: speech, now: { clock.time })
      defer { play.close() }
      play.speakPrompt()
      #expect(play.display.hint == nil)
      play.press(.letter("W"))
      #expect(play.display.hint == nil)
      play.press(.letter("W"))
      #expect(play.display.hint == instruction.answer.first)
      #expect(speech.lines.isEmpty)
      preferences.saveProgress(
        .init(stage: .readAndDo, question: .readAndDo(instruction, picture: "CAT")))
      let waiting = KeyboardGamePlay(preferences: preferences, speech: speech, now: { clock.time })
      defer { waiting.close() }
      waiting.speakPrompt()
      clock.time = 5
      waiting.tick()
      #expect(waiting.display.hint == instruction.answer.first)
      clock.time = 35
      waiting.tick()
      #expect(speech.lines.isEmpty)
      if instruction == .word("CAT") {
        waiting.press(.letter("C"))
        #expect(waiting.display.typedCount == 1 && waiting.display.hint == nil)
        clock.time = 40
        waiting.tick()
        #expect(waiting.display.hint == .letter("A"))
      } else {
        waiting.press(instruction.answer.first)
        #expect(waiting.display.pressedHint == instruction.answer.first)
        #expect(waiting.display.celebrating)
        clock.time = 35.2
        waiting.tick()
        #expect(waiting.display.pressedHint == nil)
        #expect(speech.lines == [instruction.spoken])
      }
    }
  }

  @Test func spellingSlotsAdvanceOnlyForTheNextLetterAndOrdinaryRoundsWaitBeforeHinting() throws {
    let suite = try #require(
      UserDefaults(suiteName: "com.idlescreen.game-tests.\(UUID().uuidString)"))
    let preferences = KeyboardGamePreferences(defaults: suite)
    preferences.saveProgress(.init(stage: .spellWord, question: .spellWord("CAT")))
    let speech = RecordedKeyboardGameSpeech()
    let clock = LessonClock()
    let play = KeyboardGamePlay(preferences: preferences, speech: speech, now: { clock.time })
    defer { play.close() }
    play.speakPrompt()
    #expect(play.display.spellingHint == "Press C")
    #expect(play.display.showTap)
    play.press(.letter("C"))
    #expect(play.display.spellingHint == "Press A")
    #expect(play.display.typedCount == 1)
    play.press(.letter("T"))
    #expect(play.display.typedCount == 1)
    #expect(!play.display.showTap)
    clock.time = 5
    play.tick()
    #expect(play.display.showTap)
    play.press(.letter("A"))
    #expect(play.display.spellingHint == "Press T")
    clock.time = 8
    play.tick()
    #expect(speech.lines == ["Cat.", "Let's spell it!", "C.", "A."])
    play.press(.letter("T"))
    #expect(play.display.typedCount == 3 && play.display.spellingHint.isEmpty)
    #expect(speech.lines.suffix(2) == ["T.", "Cat."])
    clock.time = 9.2
    play.tick()
    #expect(play.display.typedCount == 0 && !play.display.showTap)
    #expect(play.display.question != .spellWord("CAT"))
  }

  @Test func followingTheSilentExamplesCanFinishExplore() {
    let clock = LessonClock()
    let play = KeyboardGamePlay(
      preferences: KeyboardGamePreferences(), speech: SilentKeyboardGameSpeech(),
      now: { clock.time })
    defer { play.close() }
    var seen: Set<String> = []
    for _ in 0..<12 {
      #expect(play.display.showTap)
      #expect(play.display.visibleQuestion == nil)
      let letter = play.display.exampleLetter
      if seen.count < 6 { #expect(!seen.contains(letter)) }
      seen.insert(letter)
      play.press(.letter(letter))
      #expect(play.display.question == .explore(letter))
      #expect(!play.display.showTap)
      clock.time += 5
      play.tick()
    }
    #expect(play.display.question?.stage == .findLetter)
    #expect(play.display.independent && !play.display.showTap)
  }

  @Test func nonAnswerKeysPostponeRemindersWithoutAffectingTheLesson() {
    let speech = RecordedKeyboardGameSpeech()
    let clock = LessonClock()
    let play = KeyboardGamePlay(
      preferences: KeyboardGamePreferences(), speech: speech, now: { clock.time })
    defer { play.close() }
    play.speakPrompt()
    let initial = play.display
    clock.time = 7
    play.press(.space)
    clock.time = 8
    play.tick()
    #expect(initial == play.display)
    #expect(speech.lines == ["Press any letter or number!"])
    clock.time = 15
    play.tick()
    #expect(speech.lines == ["Press any letter or number!", "Press any letter or number!"])
  }

  @Test func areaHintsAlwaysIncludeTheLetterAndTwoNeighborsOnTheSameRow() {
    for target in KeyboardGamePicture.alphabet {
      let area = KeyboardGameKeyboard.region(for: target)
      #expect(area.count == 3)
      #expect(area.contains(target))
      let sameRow = ["QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM"].contains { row in
        area.isSubset(of: row.map(String.init))
      }
      #expect(sameRow)
    }
  }

  @Test(.timeLimit(.minutes(1))) func comparisonClearsWithoutAnotherPress() async throws {
    let suite = try #require(
      UserDefaults(suiteName: "com.idlescreen.game-tests.\(UUID().uuidString)"))
    let preferences = KeyboardGamePreferences(defaults: suite)
    preferences.saveProgress(.init(stage: .findLetter, question: .findLetter("S")))
    let play = KeyboardGamePlay(preferences: preferences, speech: SilentKeyboardGameSpeech())
    defer { play.close() }
    let clock = ContinuousClock()
    let start = clock.now
    play.press(.letter("D"))
    #expect(play.display.pressEffect?.comparedLetter == "D")
    for await display in play.$display.values where display.pressEffect == nil {
      #expect(start.duration(to: clock.now) >= .milliseconds(1_500))
      #expect(display.question == .findLetter("S"))
      return
    }
    Issue.record("The comparison did not clear.")
  }
}

@MainActor
private final class RecordedKeyboardGameSpeech: KeyboardGameSpeech {
  private(set) var lines: [String] = []
  private(set) var didStop = false
  private(set) var enqueued: [String] = []

  func say(_ phrase: [String]) { lines.append(contentsOf: phrase) }
  func enqueue(_ phrase: [String]) {
    enqueued.append(contentsOf: phrase)
    lines.append(contentsOf: phrase)
  }
  func stop() { didStop = true }
}

@MainActor
private final class LessonClock {
  var time: TimeInterval = 0
}
