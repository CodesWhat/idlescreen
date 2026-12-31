import AVFAudio
import Foundation

@MainActor
protocol KeyboardGameSpeech {
  func say(_ lines: [String])
  func enqueue(_ lines: [String])
  func stop()
  func whenIdle(_ action: @escaping @MainActor () -> Void)
}

extension KeyboardGameSpeech {
  func whenIdle(_ action: @escaping @MainActor () -> Void) { action() }
}

struct SilentKeyboardGameSpeech: KeyboardGameSpeech {
  func say(_ lines: [String]) {}
  func enqueue(_ lines: [String]) {}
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
  var finished: (@MainActor (Bool) -> Void)? { get set }
  func play(_ url: URL) -> Bool
  func synthesize(_ line: String)
  func stop()
}

@MainActor
final class SpokenKeyboardGameSpeech: KeyboardGameSpeech {
  private let recording: (String) -> URL?
  private let makeClip: () -> any KeyboardGameClip
  private var current: (any KeyboardGameClip)?
  private var onIdle: (@MainActor () -> Void)?
  private var pending: ArraySlice<String> = []

  init(
    recording: @escaping (String) -> URL? = KeyboardGameVoice.recording,
    makeClip: @escaping () -> any KeyboardGameClip = { AudioClip() }
  ) {
    self.recording = recording
    self.makeClip = makeClip
  }

  func say(_ lines: [String]) {
    stop()
    enqueue(lines)
  }

  func enqueue(_ lines: [String]) {
    pending.append(contentsOf: lines)
    if current == nil { playNext() }
  }

  func whenIdle(_ action: @escaping @MainActor () -> Void) {
    guard current != nil else { return action() }
    onIdle = action
  }

  private func playNext() {
    guard let line = pending.popFirst() else {
      let action = onIdle
      onIdle = nil
      action?()
      return
    }
    play(line, from: recording(line))
  }

  private func play(_ line: String, from url: URL?) {
    let clip = makeClip()
    current = clip
    clip.finished = { [weak self, weak clip] succeeded in
      guard let self, let clip, current === clip else { return }
      current = nil
      clip.finished = nil
      if !succeeded && url != nil {
        clip.stop()
        play(line, from: nil)
      } else {
        playNext()
      }
    }
    if let url {
      if !clip.play(url) { clip.finished?(false) }
    } else {
      clip.synthesize(line)
    }
  }

  func stop() {
    onIdle = nil
    pending = []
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
  var finished: (@MainActor (Bool) -> Void)?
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
    Task { @MainActor [weak self] in self?.finished?(flag) }
  }

  nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: (any Error)?) {
    Task { @MainActor [weak self] in self?.finished?(false) }
  }

  nonisolated func speechSynthesizer(
    _ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance
  ) {
    Task { @MainActor [weak self] in self?.finished?(true) }
  }
}
