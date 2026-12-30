import AVFAudio

@MainActor
protocol KeyboardGameSpeech {
  func say(_ text: String)
  func stop()
}

struct SilentKeyboardGameSpeech: KeyboardGameSpeech {
  func say(_ text: String) {}
  func stop() {}
}

@MainActor
final class SpokenKeyboardGameSpeech: KeyboardGameSpeech {
  private let synthesizer = AVSpeechSynthesizer()
  private let voice = AVSpeechSynthesisVoice(language: "en-US")

  func say(_ text: String) {
    stop()
    guard let voice else { return }
    let utterance = AVSpeechUtterance(string: text)
    utterance.voice = voice
    utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.87
    synthesizer.speak(utterance)
  }

  func stop() {
    synthesizer.stopSpeaking(at: .immediate)
  }
}
