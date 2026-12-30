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

  init(preferences: KeyboardGamePreferences, speech: any KeyboardGameSpeech) {
    self.preferences = preferences
    self.speech = speech
    lesson = KeyboardGameLesson(progress: preferences.loadProgress())
    refresh()
  }

  func speakPrompt() {
    if let prompt = lesson.progress.question?.prompt { speech.say(prompt) }
  }

  func press(_ key: KeyboardGameKey?) {
    guard !display.celebrating else { return }
    switch lesson.press(key, using: &random) {
    case .ignored:
      return
    case .changed(let line):
      refresh()
      if let line { speech.say(line) }
    case .completed(let question, let line):
      display = KeyboardGameDisplay(question: question, celebrating: true)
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
    speech.stop()
  }

  private func refresh() {
    let progress = lesson.progress
    display = KeyboardGameDisplay(
      question: progress.question, typedCount: progress.typedCount,
      showKeyboard: progress.stage == .findLetter && progress.misses >= 2)
  }
}
