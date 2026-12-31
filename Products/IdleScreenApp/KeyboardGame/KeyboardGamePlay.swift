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
    showTap = introduce || progress.question == nil
    if progress.stage == .explore {
      let examples = ["B", "C", "M", "V", "N", "Z", "X"]
      exampleLetter =
        examples.first { !progress.exploredLetters.contains($0) }
        ?? (progress.question == .explore("B") ? "C" : "B")
    }
    if case .findLetter(let target) = question {
      lowercase = progress.letters?.capital.contains(target) == true
      independent = progress.misses == 0
      showTap = false
    }
    revealKey = progress.misses >= 2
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

  var hint: KeyboardGameKey? {
    guard !celebrating else { return nil }
    switch question {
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
  private var guiding = false
  private var numbers: KeyboardGameNumberPlay?
  private var lesson: KeyboardGameLesson
  private var random = SystemRandomNumberGenerator()
  private var wake: Task<Void, Never>?
  private var started: TimeInterval = 0
  private var idleStart: TimeInterval = 0
  private var promptDue: TimeInterval = 8
  private var closed = false

  init(
    preferences: KeyboardGamePreferences, speech: any KeyboardGameSpeech,
    detectLayout: () -> KeyboardGameLayout = { .macBook },
    now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
  ) {
    self.preferences = preferences
    self.speech = speech
    self.now = now
    numbers = preferences.numbers
    lesson = KeyboardGameLesson(progress: preferences.loadProgress())
    display = KeyboardGameDisplay(
      lesson: lesson, introduce: true, layout: preferences.layout.resolve(detect: detectLayout))
    if let numbers, numbers.active {
      display = numbers.display(layout: display.layout)
    }
  }

  private var openingPrompt: [String] {
    lesson.progress.question == nil ? [KeyboardGameNumberPlay.invitation] : lesson.openingPrompt
  }

  func speakPrompt() {
    guard !closed else { return }
    if let counting = display.counting {
      speech.enqueue(
        counting.demonstration ? [KeyboardGameNumberPlay.name(counting.target)] : ["How many?"])
    } else {
      if display.showTap, display.question?.stage == .spellWord, lesson.markAssisted() {
        preferences.saveProgress(lesson.progress)
      }
      speech.enqueue(openingPrompt)
    }
    restartClock()
  }

  func press(_ key: KeyboardGameKey?) {
    guard !closed else { return }
    if display.counting != nil {
      if case .letter = key {
        guiding = false
        numbers?.active = false
        preferences.numbers = numbers
        speech.stop()
        display = KeyboardGameDisplay(lesson: lesson, layout: display.layout)
        if lesson.progress.stage != .explore {
          speakPrompt()
          return
        }
      } else {
        if !display.celebrating { pressNumber(key) }
        return
      }
    }
    guard !display.celebrating else { return }
    if case .number(let digit) = key, (0...9).contains(digit),
      lesson.progress.stage != .matchWord || !(1...3).contains(digit)
    {
      startNumbers(digit)
      return
    }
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
    restartClock()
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
    if display.counting != nil {
      tickNumbers(elapsed)
      return
    }
    if display.celebrating {
      guard elapsed >= 1.1 else { return schedule(at: 1.1) }
      let newStage = display.question?.stage != lesson.progress.stage
      display = KeyboardGameDisplay(lesson: lesson, introduce: newStage, layout: display.layout)
      speakPrompt()
      return
    }
    if display.pressEffect?.comparedLetter != nil {
      guard elapsed >= 1.5 else { return schedule(at: 1.5) }
      if lesson.clearComparison(afterPress: display.pressCount) { display.pressEffect = nil }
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
  var active = true

  private static let digits = [
    "Zero", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine",
  ]
  static let invitation = "Press any letter or number!"
  static var lines: [String] {
    [
      invitation, "How many?", "Press space to count.", "Let's count.", "Try again.", "One more.",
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
    value.revealKey = round.misses == 2 || (round.counted == round.target && round.helped)
    return value
  }
}

extension KeyboardGamePlay {
  private func startNumbers(_ digit: Int) {
    var state = numbers ?? KeyboardGameNumberPlay(round: .init(demonstrating: digit))
    state.active = true
    state.round.demonstrate(digit)
    showNumbers(state)
    speech.say([KeyboardGameNumberPlay.name(digit)])
    restartClock()
  }

  private func showNumbers(_ state: KeyboardGameNumberPlay) {
    numbers = state
    preferences.numbers = state
    display = state.display(layout: display.layout)
  }

  private func pressNumber(_ key: KeyboardGameKey?) {
    guard var state = numbers, let key else { return }
    if case .number(let digit) = key, (0...9).contains(digit) {
      guiding = false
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
        state.round.helped = true
        showNumbers(state)
        display.pressedKey = key
        speech.say(display.revealKey ? [clue] : [clue, "Press space to count."])
        restartClock()
      }
    } else if key == .space {
      guiding = false
      countOne(state, pressed: true)
    }
  }

  private func countOne(_ current: KeyboardGameNumberPlay, pressed: Bool = false) {
    var state = current
    state.round.helped = true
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
    if pressed { display.pressedKey = .space }
    restartClock()
  }

  private func tickNumbers(_ elapsed: TimeInterval) {
    guard var state = numbers else { return }
    if display.celebrating || state.round.demonstration {
      if state.round.demonstration && state.round.counted < state.round.target {
        guard elapsed >= 0.85 else { return schedule(at: 0.85) }
        countOne(state)
        return
      }
      guard elapsed >= 1.8 else { return schedule(at: 1.8) }
      speech.whenIdle { [weak self] in
        guard let self, !closed, var next = numbers else { return }
        if next.round.demonstration { next.round.nextRound(using: &random) }
        showNumbers(next)
        speakPrompt()
      }
      return
    }
    guard !display.revealKey else { return }
    if guiding {
      guard elapsed >= 0.85 else { return schedule(at: 0.85) }
      countOne(state)
      return
    }
    guard elapsed >= 5 else { return schedule(at: 5) }
    if !display.showTap {
      display.showTap = true
      speech.enqueue(["Press space to count."])
    }
    guard elapsed >= 10 else { return schedule(at: 10) }
    if state.round.target == 0 {
      countOne(state)
      return
    }
    state.round.helped = true
    showNumbers(state)
    display.showTap = true
    guiding = true
    speech.enqueue(["Let's count."])
    restartClock()
  }
}
