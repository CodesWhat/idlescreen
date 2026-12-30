import Combine
import Foundation

@MainActor
final class KeyboardGamePlay: ObservableObject {
  @Published private(set) var display = KeyboardGameDisplay(question: nil)
  private let preferences: KeyboardGamePreferences
  private let speech: any KeyboardGameSpeech
  private var lesson: KeyboardGameLesson
  private var random = SystemRandomNumberGenerator()
  private var celebration: Task<Void, Never>?
  private var comparison: Task<Void, Never>?

  init(preferences: KeyboardGamePreferences, speech: any KeyboardGameSpeech) {
    self.preferences = preferences
    self.speech = speech
    lesson = KeyboardGameLesson(progress: preferences.loadProgress())
    refresh()
  }

  func speakPrompt() {
    if let prompt = lesson.openingPrompt { speech.say(prompt) }
  }

  func press(_ key: KeyboardGameKey?) {
    guard !display.celebrating else { return }
    switch lesson.press(key, using: &random) {
    case .ignored:
      return
    case .changed(let line):
      refresh()
      scheduleComparisonClear()
      if let line { speech.say(line) }
    case .completed(let question, let line):
      comparison?.cancel()
      comparison = nil
      display = KeyboardGameDisplay(
        question: question, typedCount: question.length, celebrating: true,
        pressCount: lesson.pressCount, pressEffect: lesson.pressEffect,
        fadedChoices: display.fadedChoices)
      if let line { speech.say(line) }
      celebration = Task { [weak self] in
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled else { return }
        self?.refresh()
      }
    }
    preferences.saveProgress(lesson.progress)
  }

  func close() {
    celebration?.cancel()
    celebration = nil
    comparison?.cancel()
    comparison = nil
    speech.stop()
  }

  private func refresh() {
    display = KeyboardGameDisplay(lesson: lesson)
  }

  private func scheduleComparisonClear() {
    comparison?.cancel()
    comparison = nil
    guard lesson.pressEffect?.comparedLetter != nil else { return }
    let press = lesson.pressCount
    comparison = Task { [weak self] in
      try? await Task.sleep(for: .milliseconds(1_500))
      guard !Task.isCancelled, let self else { return }
      if lesson.clearComparison(afterPress: press) { refresh() }
      comparison = nil
    }
  }
}
