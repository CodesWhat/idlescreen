import Combine
import Foundation

enum KeyboardGameLayout: String, CaseIterable {
  case macBook, compact
}

struct KeyboardGameDisplay: Equatable {
  var layout: KeyboardGameLayout = .macBook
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
    lesson = KeyboardGameLesson(progress: preferences.loadProgress())
    display = KeyboardGameDisplay(
      lesson: lesson, introduce: true, layout: preferences.layout.resolve(detect: detectLayout))
  }

  func speakPrompt() {
    guard !closed else { return }
    speech.enqueue(lesson.openingPrompt)
    restartClock()
  }

  func press(_ key: KeyboardGameKey?) {
    guard !closed, !display.celebrating else { return }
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
    if display.question?.stage == .readAndDo { display.revealKey = true }
    guard elapsed >= idleStart + 8 else { return schedule(at: idleStart + 8) }
    if display.question?.stage == .findLetter { display.revealKey = true }
    guard !lesson.openingPrompt.isEmpty else { return }
    if elapsed >= promptDue {
      speech.say(lesson.openingPrompt)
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
