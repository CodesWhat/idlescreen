import AVFAudio
import Foundation
import Testing

@Suite("Keyboard game voice")
struct KeyboardGameVoiceTests {
  struct Recording: Decodable, Hashable {
    let filename: String
    let text: String
  }

  @Test func manifestMatchesEveryLessonAndInstruction() throws {
    let file = try #require(
      KeyboardGameResources.bundle.url(
        forResource: "lines", withExtension: "json", subdirectory: "Voice"))
    let manifest = try JSONDecoder().decode([Recording].self, from: Data(contentsOf: file))
    #expect(manifest.count == 505)
    #expect(Set(manifest.map(\.filename)).count == manifest.count)
    #expect(KeyboardGameVoice.filename(for: "That's D.") == "thats-d.m4a")
    #expect(KeyboardGameVoice.filename(for: "Can you find B?") == "can-you-find-b.m4a")

    var lines = Set(KeyboardGameLesson().openingPrompt)
    lines.formUnion(Set(KeyboardGameNumberPlay.lines))
    for letter in KeyboardGamePicture.alphabet {
      for picture in KeyboardGamePicture.examples[letter] ?? [] {
        lines.insert(picture.introduction(for: letter))
      }
      for guess in KeyboardGamePicture.alphabet {
        lines.formUnion(play(.findLetter(letter), keys: [.letter(guess)]))
      }
      lines.formUnion(read(.letter(letter)))
    }
    for (letter, words) in KeyboardGameQuestion.soundWords {
      for word in words {
        let question = KeyboardGameQuestion.firstSound(word)
        lines.formUnion(question.prompt)
        lines.insert(KeyboardGamePicture(word: word).introduction(for: letter))
      }
    }
    for picture in KeyboardGamePicture.words {
      let word = picture.word
      let other = KeyboardGamePicture.words.filter { $0 != picture }.prefix(2).map(\.word)
      let miss: KeyboardGameKey = .letter(word.first == "A" ? "Z" : "A")
      lines.formUnion(play(.spellWord(word), keys: [miss] + word.map { .letter(String($0)) }))
      let match = KeyboardGameQuestion.matchWord(word, choices: other + [word])
      lines.formUnion(play(match, keys: [.number(1), .number(2), .number(3)]))
      lines.formUnion(read(.word(word)))
    }
    lines.formUnion(read(.space))
    for arrow in KeyboardGameArrow.allCases { lines.formUnion(read(.arrow(arrow))) }
    let expected = lines.map { Recording(filename: KeyboardGameVoice.filename(for: $0), text: $0) }
    #expect(Set(manifest) == Set(expected))
  }

  @Test func everyLineHasAReadableRecording() throws {
    let file = try #require(
      KeyboardGameResources.bundle.url(
        forResource: "lines", withExtension: "json", subdirectory: "Voice"))
    let manifest = try JSONDecoder().decode([Recording].self, from: Data(contentsOf: file))
    for line in manifest {
      let url = try #require(KeyboardGameVoice.recording(for: line.text), "no clip: \(line.text)")
      let clip = try AVAudioFile(forReading: url)
      let seconds = Double(clip.length) / clip.processingFormat.sampleRate
      #expect((0.2...3).contains(seconds), "\(line.text) lasts \(seconds) seconds")
    }
  }

  private func read(_ instruction: KeyboardGameInstruction) -> [String] {
    let miss: KeyboardGameKey = instruction == .space ? .arrow(.right) : .space
    return play(.readAndDo(instruction, picture: "CAT"), keys: [miss] + instruction.answer)
  }

  private func play(_ question: KeyboardGameQuestion, keys: [KeyboardGameKey]) -> [String] {
    var lesson = KeyboardGameLesson(
      progress: .init(stage: question.stage, letterGroup: 3, question: question))
    var random = LessonRandom()
    var lines = lesson.openingPrompt
    for key in keys {
      switch lesson.press(key, using: &random) {
      case .ignored: Issue.record("Unexpected ignored key for \(question)")
      case .changed(let phrase), .completed(_, let phrase): lines += phrase
      }
    }
    return lines
  }

  @MainActor
  @Test func aFastCountRemainsInFreePlayAfterTheTotalFinishes() {
    var clips: [FakeClip] = []
    var time: TimeInterval = 0
    let speech = SpokenKeyboardGameSpeech(
      recording: { _ in nil },
      makeClip: {
        let clip = FakeClip()
        clips.append(clip)
        return clip
      })
    let game = KeyboardGamePlay(
      preferences: KeyboardGamePreferences(), speech: speech, now: { time })
    defer { game.close() }
    game.press(.number(9))
    for _ in 0..<9 { game.press(.space) }
    time = 2
    game.tick()
    for _ in 0..<10 { clips.last?.finished?(true) }
    #expect(clips.last?.spoken == "Nine altogether.")
    #expect(game.display.counting?.demonstration == true)
    clips.last?.finished?(true)
    #expect(game.display.counting?.demonstration == true)
    #expect(clips.last?.spoken == "Nine altogether.")
  }

  @MainActor
  @Test func anUnreadableRecordingFallsBackToTheSameLine() {
    let recording = FakeClip()
    let fallback = FakeClip()
    recording.canPlay = false
    let speech = SpokenKeyboardGameSpeech(
      recording: { _ in URL(fileURLWithPath: "/unreadable.m4a") },
      makeClip: { recording.played == nil ? recording : fallback })
    speech.say(["Can you find B?"])
    #expect(recording.played != nil)
    #expect(fallback.spoken == "Can you find B?")
    speech.stop()
  }

  @MainActor
  @Test func recordingsAndFallbackCanAlternateAndLateCompletionsCannotRestartOldSpeech() {
    var clips: [FakeClip] = []
    let url = URL(fileURLWithPath: "/fixture.m4a")
    let speech = SpokenKeyboardGameSpeech(
      recording: { $0 == "T." ? nil : url },
      makeClip: {
        let clip = FakeClip()
        clips.append(clip)
        return clip
      })
    speech.say(["T.", "Cat."])
    #expect(clips.count == 1)
    #expect(clips.first?.spoken == "T.")
    clips.first?.finished?(true)
    #expect(clips.count == 2)
    #expect(clips.last?.played == url)
    #expect(clips.last?.spoken == nil)
    let old = clips.last
    let delayed = old?.finished
    speech.say(["T.", "Cat."])
    #expect(old?.stopped == true)
    delayed?(false)
    #expect(clips.count == 3)
    let interrupted = clips.last
    let lateFinish = interrupted?.finished
    speech.stop()
    lateFinish?(false)
    #expect(interrupted?.stopped == true)
    #expect(clips.count == 3)
  }

  @MainActor
  @Test func aPlaybackFailureSynthesizesTheSameLineOnceBeforeAdvancing() {
    var clips: [FakeClip] = []
    let path = URL(fileURLWithPath: "/fixture.m4a")
    let speech = SpokenKeyboardGameSpeech(
      recording: { _ in path },
      makeClip: {
        let clip = FakeClip()
        clips.append(clip)
        return clip
      })
    speech.say(["T.", "Cat."])
    let completion = clips.first?.finished
    completion?(false)
    #expect(clips.count == 2)
    #expect(clips.first?.stopped == true)
    #expect(clips.last?.spoken == "T.")
    completion?(false)
    #expect(clips.count == 2)
    clips.last?.finished?(true)
    #expect(clips.count == 3)
    #expect(clips.last?.played == path)
    speech.stop()
  }

  @MainActor
  @Test func queuedPromptWaitsForCompletionAndANewAnswerReplacesTheQueue() {
    var clips: [FakeClip] = []
    let speech = SpokenKeyboardGameSpeech(
      recording: { _ in nil },
      makeClip: {
        let clip = FakeClip()
        clips.append(clip)
        return clip
      })
    speech.say(["T.", "Cat."])
    speech.enqueue(["Let's spell it!", "Dog."])
    #expect(clips.map(\.spoken) == ["T."])
    clips.last?.finished?(true)
    #expect(clips.map(\.spoken) == ["T.", "Cat."])
    clips.last?.finished?(true)
    #expect(clips.map(\.spoken) == ["T.", "Cat.", "Let's spell it!"])
    let previous = clips.last
    let completion = previous?.finished
    speech.say(["D."])
    #expect(previous?.stopped == true)
    completion?(true)
    clips.last?.finished?(true)
    #expect(clips.map(\.spoken) == ["T.", "Cat.", "Let's spell it!", "D."])
    speech.stop()
  }

  @MainActor
  @Test func firstSoundsWaitForTheWordBeforeAcceptingAnAnswerOrTimingHelp() throws {
    let name = "keyboard.listen.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let prefs = KeyboardGamePreferences(defaults: defaults)
    prefs.level = .firstSounds
    let question = KeyboardGameQuestion.firstSound("SUN")
    prefs.saveProgress(.init(stage: .findLetter, question: question))
    var clips: [FakeClip] = []
    var time = 0.0
    let speech = SpokenKeyboardGameSpeech(
      recording: { _ in nil },
      makeClip: {
        let clip = FakeClip()
        clips.append(clip)
        return clip
      })
    let game = KeyboardGamePlay(preferences: prefs, speech: speech, now: { time })
    defer { game.close() }
    game.speakPrompt()
    time = 10
    game.tick()
    #expect(!game.display.showTap && prefs.loadProgress().assisted == nil)
    game.press(.letter("S"))
    #expect(!game.display.celebrating && prefs.loadProgress().question == question)
    clips.last?.finished?(true)
    #expect(clips.last?.spoken == "Sun.")
    let interrupted = clips.last?.finished
    game.press(.space)
    interrupted?(true)
    clips.last?.finished?(true)
    game.press(.letter("T"))
    #expect(prefs.loadProgress().misses == 0)
    time = 20
    clips.last?.finished?(true)
    time = 24.9
    game.tick()
    #expect(!game.display.showTap)
    game.press(.letter("S"))
    #expect(game.display.celebrating)
    #expect(prefs.loadProgress().letters?.readyLetters.isEmpty == true)
    #expect(prefs.loadProgress().letters?.firstTryStreaks?["S"] == 1)
    time = 26.1
    game.tick()
    let next = game.display.question
    clips.last?.finished?(true)
    clips.last?.finished?(true)
    time = 40
    game.tick()
    #expect(!game.display.showTap && game.display.question == next)
    clips.last?.finished?(true)
    time = 45
    game.tick()
    #expect(game.display.showTap && prefs.loadProgress().assisted == true)
    game.press(.space)
    let delayed = clips.last?.finished
    let saved = prefs.loadProgress()
    game.close()
    delayed?(true)
    time = 60
    game.tick()
    #expect(prefs.loadProgress() == saved)
  }

  @MainActor
  @Test func whenIdleWaitsForQueuedClipsAndRunsOnce() {
    var clips: [FakeClip] = []
    let speech = SpokenKeyboardGameSpeech(
      recording: { _ in nil },
      makeClip: {
        let clip = FakeClip()
        clips.append(clip)
        return clip
      })
    var deliveries = 0
    speech.say(["One.", "Two."])
    speech.whenIdle { deliveries += 1 }
    #expect(deliveries == 0)

    clips.last?.finished?(true)
    #expect(clips.map(\.spoken) == ["One.", "Two."])
    #expect(deliveries == 0)

    let finishLast = clips.last?.finished
    finishLast?(true)
    #expect(deliveries == 1)
    finishLast?(true)
    speech.enqueue(["Three."])
    clips.last?.finished?(true)
    #expect(deliveries == 1)
  }

  @MainActor
  @Test func stoppingSpeechDropsTheDeferredIdleAction() {
    var clips: [FakeClip] = []
    let speech = SpokenKeyboardGameSpeech(
      recording: { _ in nil },
      makeClip: {
        let clip = FakeClip()
        clips.append(clip)
        return clip
      })
    var deliveries = 0
    speech.say(["One.", "Two."])
    speech.whenIdle { deliveries += 1 }
    let delayedFinish = clips.last?.finished

    speech.stop()
    delayedFinish?(true)
    #expect(clips.map(\.spoken) == ["One."])
    #expect(deliveries == 0)

    speech.enqueue(["Three."])
    clips.last?.finished?(true)
    #expect(clips.map(\.spoken) == ["One.", "Three."])
    #expect(deliveries == 0)
  }
}

@MainActor
private final class FakeClip: KeyboardGameClip {
  var finished: (@MainActor (Bool) -> Void)?
  var played: URL?
  var spoken: String?
  var stopped = false
  var canPlay = true

  func play(_ url: URL) -> Bool {
    played = url
    return canPlay
  }

  func synthesize(_ line: String) { spoken = line }
  func stop() { stopped = true }
}
