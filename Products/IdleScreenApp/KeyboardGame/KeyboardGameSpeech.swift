import AVFAudio
import Foundation

@MainActor
protocol KeyboardGameSpeech {
  func say(_ lines: [String])
  func stop()
}

struct SilentKeyboardGameSpeech: KeyboardGameSpeech {
  func say(_ lines: [String]) {}
  func stop() {}
}

enum KeyboardGameVoice {
  static func filename(for line: String) -> String {
    let words = line.lowercased().filter { $0 != "'" }.split { !$0.isLetter }
    return words.joined(separator: "-") + ".m4a"
  }

  static func recording(for line: String) -> URL? {
    KeyboardGameResources.bundle.url(
      forResource: filename(for: line), withExtension: nil, subdirectory: "Voice")
  }
}

@MainActor
protocol KeyboardGameClip: AnyObject {
  var finished: (@MainActor () -> Void)? { get set }
  func play(_ url: URL) -> Bool
  func synthesize(_ line: String)
  func stop()
}

@MainActor
final class SpokenKeyboardGameSpeech: KeyboardGameSpeech {
  private let recording: (String) -> URL?
  private let makeClip: () -> any KeyboardGameClip
  private var current: (any KeyboardGameClip)?

  init(
    recording: @escaping (String) -> URL? = KeyboardGameVoice.recording,
    makeClip: @escaping () -> any KeyboardGameClip = { AudioClip() }
  ) {
    self.recording = recording
    self.makeClip = makeClip
  }

  func say(_ lines: [String]) {
    stop()
    play(lines[...])
  }

  private func play(_ lines: ArraySlice<String>) {
    guard let line = lines.first else { return }
    let clip = makeClip()
    current = clip
    clip.finished = { [weak self, weak clip] in
      guard let self, let clip, current === clip else { return }
      current = nil
      play(lines.dropFirst())
    }
    if let url = recording(line), clip.play(url) { return }
    clip.synthesize(line)
  }

  func stop() {
    let previous = current
    current = nil
    previous?.finished = nil
    previous?.stop()
  }
}

@MainActor
private final class AudioClip: NSObject, KeyboardGameClip, AVAudioPlayerDelegate,
  AVSpeechSynthesizerDelegate
{
  var finished: (@MainActor () -> Void)?
  private var player: AVAudioPlayer?
  private var synthesizer: AVSpeechSynthesizer?

  func play(_ url: URL) -> Bool {
    guard let audio = try? AVAudioPlayer(contentsOf: url) else { return false }
    audio.delegate = self
    player = audio
    return audio.play()
  }

  func synthesize(_ line: String) {
    let synth = AVSpeechSynthesizer()
    synth.delegate = self
    synthesizer = synth
    let utterance = AVSpeechUtterance(string: line)
    utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
    utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.87
    synth.speak(utterance)
  }

  func stop() {
    player?.stop()
    synthesizer?.stopSpeaking(at: .immediate)
  }

  nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
    Task { @MainActor [weak self] in self?.finished?() }
  }

  nonisolated func speechSynthesizer(
    _ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance
  ) {
    Task { @MainActor [weak self] in self?.finished?() }
  }
}
