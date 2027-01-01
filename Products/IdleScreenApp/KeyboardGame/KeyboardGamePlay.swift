import Combine
import Foundation

enum KeyboardGameLayout: String, CaseIterable {
  case macBook, compact
}

struct KeyboardGameDisplay: Equatable {
  var layout: KeyboardGameLayout = .macBook
  var counting: KeyboardGameCounting?
  var lowercase = false
  var independent = false
  var question: KeyboardGameQuestion?
  var typedCount = 0
  var showTap = false
  var explorationPicture: KeyboardGamePicture?
  var exampleLetter = "B"
  var revealKey = false
  var celebrating = false
  var pressedKey: KeyboardGameKey?
  var pressedHint: KeyboardGameKey?
  var pressCount = 0
  var pressEffect: KeyboardGamePressEffect?
  var fadedChoices: Set<Int> = []
}

extension KeyboardGameDisplay {
  init(lesson: KeyboardGameLesson, introduce: Bool = false, layout: KeyboardGameLayout = .macBook) {
    self.layout = layout
    let progress = lesson.progress
    question = progress.question
    typedCount = progress.typedCount
    showTap = progress.stage == .explore && (introduce || progress.question == nil)
    if progress.stage == .explore {
      explorationPicture = lesson.explorationPicture
      let examples = ["B", "C", "M", "V", "N", "Z", "X"]
      exampleLetter =
        examples.first { !progress.exploredLetters.contains($0) }
        ?? (progress.question == .explore("B") ? "C" : "B")
    }
    if question?.stage == .findLetter {
      lowercase = lesson.level == .lowercase
      independent = progress.misses == 0
      showTap = false
    }
    revealKey = progress.misses >= 2
    if case .matchWord = question {
      showTap = false
      revealKey = progress.assisted == true
    }
    pressCount = lesson.pressCount
    pressEffect = lesson.pressEffect
    fadedChoices = progress.fadedChoices ?? []
  }

  var visibleQuestion: KeyboardGameQuestion? {
    if case .explore = question, showTap { return nil }
    return question
  }

  var spellingHint: String {
    guard case .spellWord = question, case .letter(let letter) = hint else { return "" }
    return "Press \(letter)"
  }

  var matchHint: Int? {
    guard revealKey, !celebrating, case .matchWord(let word, let choices) = question,
      let index = choices.firstIndex(of: word)
    else { return nil }
    return index + 1
  }

  var hint: KeyboardGameKey? {
    guard !celebrating else { return nil }
    switch question {
    case .firstSound(let word) where revealKey: return .letter(String(word.prefix(1)))
    case .findLetter(let letter) where revealKey: return .letter(letter)
    case .spellWord(let word): return .letter(String(Array(word)[typedCount]))
    case .readAndDo(let instruction, _) where revealKey: return instruction.answer[typedCount]
    default: return nil
    }
  }
}

@MainActor
final class KeyboardGamePlay: ObservableObject {
  @Published private(set) var display: KeyboardGameDisplay
  private let preferences: KeyboardGamePreferences
  private let speech: any KeyboardGameSpeech
  private let now: () -> TimeInterval
  private var numbers: KeyboardGameNumberPlay?
  private var lesson: KeyboardGameLesson
  private var random = SystemRandomNumberGenerator()
  private var wake: Task<Void, Never>?
  private var started: TimeInterval = 0
  private var idleStart: TimeInterval = 0
  private var promptDue: TimeInterval = 8
  private var closed = false
  private var listening = false

  init(
    preferences: KeyboardGamePreferences, speech: any KeyboardGameSpeech,
    detectLayout: () -> KeyboardGameLayout = { .macBook },
    now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
  ) {
    self.preferences = preferences
    self.speech = speech
    self.now = now
    let level = preferences.level
    let layout = preferences.layout.resolve(detect: detectLayout)
    var initial = KeyboardGameLesson(
      progress: preferences.loadProgress(), level: level,
      picturePractice: level == .freePlay ? preferences.picturePractice : .init())
    var generator = SystemRandomNumberGenerator()
    initial.startSelectedLevel(using: &generator)
    lesson = initial
    display = KeyboardGameDisplay(lesson: initial, introduce: true, layout: layout)
    if let band = level.band {
      if let saved = preferences.numbers, !saved.round.demonstration, saved.round.band == band {
        numbers = saved
        display = saved.display(layout: layout)
      } else {
        var round = KeyboardGameCounting(demonstrating: 0, band: band)
        round.nextRound(using: &generator)
        showNumbers(KeyboardGameNumberPlay(round: round))
      }
    } else {
      preferences.saveProgress(initial.progress)
    }
  }

  private var openingPrompt: [String] {
    lesson.level == .freePlay ? [KeyboardGameNumberPlay.invitation] : lesson.openingPrompt
  }

  func speakPrompt() {
    guard !closed else { return }
    if let counting = display.counting {
      speech.enqueue(
        counting.demonstration ? [KeyboardGameNumberPlay.name(counting.target)] : ["How many?"])
    } else {
      speech.enqueue(openingPrompt)
    }
    startResponse()
  }

  private func startResponse() {
    guard case .firstSound = display.question, !display.celebrating else {
      restartClock()
      return
    }
    listening = true
    restartClock()
    speech.whenIdle { [weak self] in
      guard let self, !closed else { return }
      listening = false
      restartClock()
    }
  }

  func press(_ key: KeyboardGameKey?) {
    guard !closed else { return }
    guard !display.celebrating else { return }
    if let counting = display.counting {
      if case .letter = key, counting.demonstration {
        numbers = nil
        speech.stop()
        display = KeyboardGameDisplay(lesson: lesson, layout: display.layout)
      } else {
        pressNumber(key)
        return
      }
    }
    if lesson.level == .freePlay, case .number(let digit) = key, (0...9).contains(digit) {
      startNumbers(digit)
      return
    }
    if case .firstSound = display.question, key == .space {
      speech.say(openingPrompt)
      startResponse()
      return
    }
    guard !listening else { return }
    let pressedHint = display.question?.stage == .readAndDo && display.hint == key ? key : nil
    let feedback = lesson.press(key, using: &random)
    switch feedback {
    case .ignored:
      // Non-answer keys postpone reminders without extending a press or counting a miss.
      idleStart = now() - started
      promptDue = max(promptDue, idleStart + 8)
      tick()
      return
    case .changed(let lines):
      var next = KeyboardGameDisplay(lesson: lesson, layout: display.layout)
      next.revealKey =
        next.revealKey || (display.revealKey && next.typedCount == display.typedCount)
      next.pressedKey = key
      next.pressedHint = pressedHint
      display = next
      speech.say(lines)
    case .completed(let question, let lines):
      var result = display
      result.question = question
      result.typedCount = question.length
      result.celebrating = true
      result.showTap = false
      result.pressedKey = key
      result.pressedHint = pressedHint
      result.pressCount = lesson.pressCount
      result.pressEffect = lesson.pressEffect
      display = result
      speech.say(lines)
    }
    preferences.saveProgress(lesson.progress)
    startResponse()
  }

  func close() {
    closed = true
    wake?.cancel()
    wake = nil
    speech.stop()
  }

  private func restartClock() {
    started = now()
    idleStart = 0
    promptDue = 8
    tick()
  }

  func tick() {
    wake?.cancel()
    guard !closed else { return }
    let elapsed = now() - started
    if display.pressedKey != nil {
      guard elapsed >= 0.18 else { return schedule(at: 0.18) }
      display.pressedKey = nil
      display.pressedHint = nil
    }
    guard !listening else { return }
    if display.counting != nil {
      tickNumbers(elapsed)
      return
    }
    if display.celebrating {
      guard elapsed >= 1.1 else { return schedule(at: 1.1) }
      display = KeyboardGameDisplay(lesson: lesson, layout: display.layout)
      speakPrompt()
      return
    }
    if display.pressEffect?.comparedLetter != nil {
      guard elapsed >= 1.5 else { return schedule(at: 1.5) }
      if lesson.clearComparison(afterPress: display.pressCount) { display.pressEffect = nil }
    }
    if case .explore = display.question { return }
    if case .matchWord = display.question {
      tickMatch(elapsed)
      return
    }
    guard elapsed >= idleStart + 5 else { return schedule(at: idleStart + 5) }
    display.showTap = true
    if lesson.markAssisted() { preferences.saveProgress(lesson.progress) }
    if display.question?.stage == .readAndDo { display.revealKey = true }
    guard elapsed >= idleStart + 8 else { return schedule(at: idleStart + 8) }
    if display.question?.stage == .findLetter { display.revealKey = true }
    guard !openingPrompt.isEmpty else { return }
    if elapsed >= promptDue {
      speech.say(openingPrompt)
      promptDue = elapsed + 20
    }
    schedule(at: promptDue)
  }

  private func tickMatch(_ elapsed: TimeInterval) {
    guard !display.revealKey else { return }
    guard elapsed >= idleStart + 5 else { return schedule(at: idleStart + 5) }
    display.showTap = true
    guard elapsed >= idleStart + 10 else { return schedule(at: idleStart + 10) }
    if lesson.markAssisted() { preferences.saveProgress(lesson.progress) }
    display.revealKey = true
  }

  private func schedule(at seconds: TimeInterval) {
    let delay = started + seconds - now()
    wake = Task { [weak self] in
      try? await Task.sleep(for: .seconds(max(0, delay)))
      guard !Task.isCancelled else { return }
      self?.tick()
    }
  }
}

struct KeyboardGameNumberPlay: Codable {
  var round: KeyboardGameCounting

  private static let digits = [
    "Zero", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine",
  ]
  static let invitation = "Press any letter or number!"
  static var lines: [String] {
    [
      invitation, "Press any number!", "How many?", "Press space to count.", "Let's count.",
      "Try again.", "One more.",
      "One fewer.",
    ]
      + digits.flatMap { ["\($0).", "\($0) altogether."] }
  }
  static func name(_ digit: Int) -> String { "\(digits[digit])." }
  static func total(_ digit: Int) -> String { "\(digits[digit]) altogether." }

  func display(layout: KeyboardGameLayout) -> KeyboardGameDisplay {
    var value = KeyboardGameDisplay(layout: layout)
    value.counting = round
    value.showTap = !round.demonstration && (round.misses > 0 || round.counted > 0)
    value.revealKey =
      round.revealed || round.misses == 2 || (round.counted == round.target && round.helped)
    return value
  }
}

extension KeyboardGamePlay {
  private func startNumbers(_ digit: Int) {
    var state = numbers ?? KeyboardGameNumberPlay(round: .init(demonstrating: digit))
    state.round.demonstrate(digit)
    showNumbers(state)
    speech.say([KeyboardGameNumberPlay.name(digit)])
    restartClock()
  }

  private func showNumbers(_ state: KeyboardGameNumberPlay) {
    numbers = state
    if !state.round.demonstration { preferences.numbers = state }
    display = state.display(layout: display.layout)
  }

  private func pressNumber(_ key: KeyboardGameKey?) {
    guard var state = numbers, let key else { return }
    if case .number(let digit) = key, (0...9).contains(digit) {
      if state.round.demonstration {
        startNumbers(digit)
      } else if digit == state.round.target {
        display.celebrating = true
        display.showTap = false
        display.pressedKey = key
        state.round.record(independent: !state.round.helped && state.round.misses == 0)
        state.round.nextRound(using: &random)
        numbers = state
        preferences.numbers = state
        speech.say([KeyboardGameNumberPlay.total(digit)])
        restartClock()
      } else {
        let difference = state.round.target - digit
        let clue = difference == 1 ? "One more." : difference == -1 ? "One fewer." : "Try again."
        state.round.misses = min(2, state.round.misses + 1)
        state.round.markHelped()
        showNumbers(state)
        display.pressedKey = key
        speech.say(display.revealKey ? [clue] : [clue, "Press space to count."])
        restartClock()
      }
    } else if key == .space {
      countOne(state)
    }
  }

  private func countOne(_ current: KeyboardGameNumberPlay) {
    var state = current
    state.round.markHelped()
    if state.round.counted < state.round.target {
      state.round.counted += 1
      speech.enqueue([KeyboardGameNumberPlay.name(state.round.counted)])
    } else if state.round.demonstration || display.revealKey {
      return
    }
    if state.round.counted == state.round.target {
      speech.enqueue([KeyboardGameNumberPlay.total(state.round.target)])
    }
    showNumbers(state)
    display.pressedKey = .space
    restartClock()
  }

  private func tickNumbers(_ elapsed: TimeInterval) {
    guard var state = numbers else { return }
    if state.round.demonstration {
      guard state.round.counted < state.round.target, !display.showTap else { return }
      guard elapsed >= 5 else { return schedule(at: 5) }
      display.showTap = true
      if state.round.counted == 0 { speech.enqueue(["Press space to count."]) }
      return
    }
    if display.celebrating {
      guard elapsed >= 1.8 else { return schedule(at: 1.8) }
      speech.whenIdle { [weak self] in
        guard let self, !closed, let next = numbers else { return }
        showNumbers(next)
        speakPrompt()
      }
      return
    }
    guard !display.revealKey else { return }
    guard elapsed >= 5 else { return schedule(at: 5) }
    if !display.showTap {
      display.showTap = true
      speech.enqueue(["Let's count.", "Press space to count."])
    }
    guard elapsed >= 10 else { return schedule(at: 10) }
    state.round.markHelped()
    state.round.revealed = true
    showNumbers(state)
    speech.enqueue([KeyboardGameNumberPlay.total(state.round.target)])
  }
}
