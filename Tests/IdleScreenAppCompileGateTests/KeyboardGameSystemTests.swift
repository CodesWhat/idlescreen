import AppKit
import Carbon.HIToolbox
import Combine
import Testing

@MainActor
@Suite("Keyboard game settings and lifecycle")
struct KeyboardGameSystemTests {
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
    #expect(
      lesson.press(.letter("T"), using: &random) == .completed(.spellWord("CAT"), speech: "T. Cat.")
    )
    #expect(lesson.progress.firstTryHistory == [true, false, false])

    reopened.startOver()
    #expect(reopened.loadProgress() == .init())
    #expect(reopened.enabled && reopened.delay == .fifteen)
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
    .matchWord("EGG", choices: ["PAN", "EGG", "DOG"]),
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
    #expect(!play.display.showKeyboard)
    #expect(play.display.pressEffect?.comparedLetter == "D")
    play.press(.letter("P"))
    #expect(play.display.showKeyboard)
    #expect(play.display.pressEffect?.comparedLetter == "P")
    #expect(speech.lines == ["Find S.", "That's D. Find S.", "That's P. Find S."])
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
    #expect(speech.lines == ["Press a letter."])

    let invitation = play.display
    play.press(nil)
    play.press(.number(1))
    #expect(play.display == invitation)
    #expect(speech.lines == ["Press a letter."])

    play.press(.letter("A"))
    #expect(play.display.question == .explore("A"))
    #expect(play.display.pressEffect == .explore)
    #expect(play.display.pressCount == 1)
    play.press(.letter("A"))
    #expect(play.display.question == .explore("A"))
    #expect(play.display.pressEffect == .explore)
    #expect(play.display.pressCount == 2)
    #expect(speech.lines == ["Press a letter.", "A. Apple.", "A. Apple."])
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

  func say(_ text: String) { lines.append(text) }
  func stop() { didStop = true }
}
