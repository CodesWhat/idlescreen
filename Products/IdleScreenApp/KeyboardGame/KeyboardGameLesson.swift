struct KeyboardGameLetters: Codable, Equatable {
  var capital: Set<String> = []
  var lowercase: Set<String> = []
  var review: Set<String> = []

  mutating func recognize(_ letter: String) {
    review.remove(letter)
    if !capital.insert(letter).inserted { lowercase.insert(letter) }
  }

  func candidates(_ pool: [String], after previous: KeyboardGameQuestion?) -> [String] {
    let choices: [String]
    if case .findLetter(let last) = previous, review.contains(last) {
      let other = pool.filter { !review.contains($0) }
      choices = other.isEmpty ? pool : other
    } else {
      choices = pool
    }
    let revisit = choices.filter(review.contains)
    if !revisit.isEmpty { return revisit }
    let unseen = choices.filter { !capital.contains($0) }
    if !unseen.isEmpty { return unseen }
    let unfinished = choices.filter { !lowercase.contains($0) }
    return unfinished.isEmpty ? choices : unfinished
  }
}

struct KeyboardGameProgress: Codable, Equatable {
  var stage: KeyboardGameStage = .explore
  var letterGroup = 0
  var exploredLetters: Set<String> = []
  var explorationPresses = 0
  var firstTryHistory: [Bool] = []
  var question: KeyboardGameQuestion?
  var misses = 0
  var typedCount = 0
  var fadedChoices: Set<Int>?
  var letters: KeyboardGameLetters?
  var assisted: Bool?

  var isValid: Bool { isValid { KeyboardGamePicture.wordsByName[$0] != nil } }

  fileprivate func isValid(wordExists: (String) -> Bool) -> Bool {
    guard KeyboardGamePicture.groups.indices.contains(letterGroup),
      exploredLetters.isSubset(of: KeyboardGamePicture.alphabet),
      (0...12).contains(explorationPresses),
      firstTryHistory.count <= 10, (0...2).contains(misses), typedCount >= 0
    else { return false }
    if let letters {
      guard letters.capital.isSubset(of: KeyboardGamePicture.alphabet),
        letters.lowercase.isSubset(of: letters.capital),
        letters.review.isSubset(of: KeyboardGamePicture.alphabet)
      else { return false }
    }
    guard let question else { return self == Self() }
    guard question.stage == stage, question.isValid(for: letterGroup, wordExists: wordExists),
      typedCount < question.length
    else { return false }
    guard let fadedChoices else { return true }
    guard case .matchWord(let word, let choices) = question else { return false }
    return fadedChoices.allSatisfy { (1...choices.count).contains($0) && choices[$0 - 1] != word }
  }
}

enum KeyboardGameFeedback: Equatable {
  case ignored
  case changed(speech: [String])
  case completed(KeyboardGameQuestion, speech: [String])
}

enum KeyboardGamePressEffect: Equatable {
  case explore
  case compare(String)
  case retry

  var comparedLetter: String? {
    if case .compare(let letter) = self { return letter }
    return nil
  }
}

struct KeyboardGameLesson {
  private(set) var progress: KeyboardGameProgress
  private(set) var pressCount = 0
  private(set) var pressEffect: KeyboardGamePressEffect?

  var openingPrompt: [String] {
    progress.question?.prompt ?? ["Press any letter!"]
  }

  init(progress: KeyboardGameProgress = .init()) {
    self.progress = progress.isValid ? progress : .init()
  }

  private static let previousWordLists: [Set<String>] = {
    let emojiWords: Set<String> = [
      "ANT", "APE", "AXE", "BAG", "BAT", "BED", "BEE", "BOX", "BUS", "CAR",
      "CAT", "COW", "CUP", "DOG", "EAR", "EGG", "FAN", "FLY", "FOX", "GEM",
      "HAT", "HEN", "ICE", "JET", "KEY", "LEG", "LIP", "LOG", "MAP", "NET",
      "NUT", "OWL", "PEN", "PIE", "PIG", "RAM", "RAT", "SAW", "SUN", "WEB",
    ]
    let illustratedWords = emojiWords.subtracting(["LEG", "LIP"]).union(["MOP", "TUB"])
    return [emojiWords, illustratedWords]
  }()

  static func restoredProgress(_ saved: KeyboardGameProgress) -> KeyboardGameProgress {
    if saved.isValid { return saved }
    // Replace the round only if the entire save was valid with an earlier word list.
    guard previousWordLists.contains(where: { saved.isValid(wordExists: $0.contains) })
    else { return .init() }

    var random = SystemRandomNumberGenerator()
    var lesson = KeyboardGameLesson()
    lesson.progress = saved
    lesson.nextQuestion(using: &random)
    return lesson.progress
  }

  mutating func press(
    _ key: KeyboardGameKey?, isRepeat: Bool = false, using random: inout some RandomNumberGenerator
  ) -> KeyboardGameFeedback {
    guard !isRepeat, let key else { return .ignored }
    if case .letter(let letter) = key, !KeyboardGamePicture.alphabet.contains(letter) {
      return .ignored
    }
    if progress.stage == .explore { return explore(key, using: &random) }
    guard let question = progress.question else { return .ignored }

    switch (question, key) {
    case (.findLetter(let target), .letter(let letter)):
      if letter == target { return complete(question, speech: ["\(letter)."], using: &random) }
      return miss(["That's \(letter).", "Let's find \(target)."], effect: .compare(letter))
    case (.spellWord(let word), .letter(let letter)):
      guard letter == String(Array(word)[progress.typedCount]) else { return miss(effect: .retry) }
      progress.typedCount += 1
      if progress.typedCount == word.count {
        let spoken = KeyboardGamePicture.wordsByName[word]?.spokenName ?? word
        return complete(question, speech: ["\(letter).", "\(spoken)."], using: &random)
      }
      recordPress()
      return .changed(speech: ["\(letter)."])
    case (.matchWord(let word, let choices), .number(let number)) where (1...3).contains(number):
      guard choices[number - 1] == word else {
        progress.fadedChoices = (progress.fadedChoices ?? []).union([number])
        return miss()
      }
      let spoken = KeyboardGamePicture.wordsByName[word]?.spokenName ?? word
      return complete(question, speech: ["\(spoken)."], using: &random)
    case (.readAndDo(let instruction, _), .letter),
      (.readAndDo(let instruction, _), .space),
      (.readAndDo(let instruction, _), .arrow):
      let answer = instruction.answer
      guard key == answer[progress.typedCount] else { return miss(effect: .retry) }
      progress.typedCount += 1
      if progress.typedCount == answer.count {
        return complete(question, speech: [instruction.spoken], using: &random)
      }
      recordPress()
      return .changed(speech: [])
    default:
      return .ignored
    }
  }

  mutating func clearComparison(afterPress count: Int) -> Bool {
    guard count == pressCount, pressEffect?.comparedLetter != nil else { return false }
    pressEffect = nil
    return true
  }

  private mutating func explore(
    _ key: KeyboardGameKey, using random: inout some RandomNumberGenerator
  ) -> KeyboardGameFeedback {
    guard case .letter(let letter) = key, let picture = KeyboardGamePicture.letterPictures[letter]
    else { return .ignored }
    recordPress(.explore)
    progress.question = .explore(letter)
    progress.explorationPresses = min(12, progress.explorationPresses + 1)
    progress.exploredLetters.insert(letter)
    let name = picture.word.lowercased()
    let speech = [letter == "X" ? "X is in fox!" : "\(letter) is for \(name)!"]
    guard progress.explorationPresses == 12, progress.exploredLetters.count >= 6 else {
      return .changed(speech: speech)
    }
    progress.stage = .findLetter
    nextQuestion(using: &random)
    return .completed(.explore(letter), speech: speech)
  }

  private mutating func recordPress(_ effect: KeyboardGamePressEffect? = nil) {
    pressCount += 1
    pressEffect = effect
  }

  private mutating func miss(
    _ speech: [String] = [], effect: KeyboardGamePressEffect? = nil
  ) -> KeyboardGameFeedback {
    recordPress(effect)
    progress.misses = min(2, progress.misses + 1)
    return .changed(speech: speech)
  }

  mutating func markAssisted() -> Bool {
    guard progress.assisted != true else { return false }
    switch progress.stage {
    case .explore, .matchWord: return false
    case .findLetter, .spellWord, .readAndDo:
      progress.assisted = true
      return true
    }
  }

  private mutating func complete(
    _ question: KeyboardGameQuestion, speech: [String] = [],
    using random: inout some RandomNumberGenerator
  ) -> KeyboardGameFeedback {
    recordPress()
    let correct = progress.misses == 0
    if case .findLetter(let letter) = question {
      var letters = progress.letters ?? KeyboardGameLetters()
      if correct && progress.assisted != true {
        letters.recognize(letter)
      } else {
        letters.review.insert(letter)
      }
      progress.letters = letters
    }
    if progress.assisted != true || !correct {
      progress.firstTryHistory = Array((progress.firstTryHistory + [correct]).suffix(10))
      advanceIfEarned()
    }
    nextQuestion(using: &random)
    return .completed(question, speech: speech)
  }

  private mutating func advanceIfEarned() {
    guard progress.firstTryHistory.count == 10 else { return }
    let correct = progress.firstTryHistory.filter { $0 }.count
    let previousStage = progress.stage
    let previousGroup = progress.letterGroup

    if correct >= 8 {
      if progress.stage == .findLetter {
        let group = KeyboardGamePicture.groups[progress.letterGroup]
        guard let letters = progress.letters, group.allSatisfy(letters.lowercase.contains) else {
          return
        }
      }
      if progress.stage == .findLetter, progress.letterGroup < KeyboardGamePicture.groups.count - 1
      {
        progress.letterGroup += 1
      } else if let next = KeyboardGameStage(rawValue: progress.stage.rawValue + 1) {
        progress.stage = next
      }
    } else if correct <= 3 {
      if progress.stage == .findLetter {
        progress.letterGroup = max(0, progress.letterGroup - 1)
      } else if let previous = KeyboardGameStage(rawValue: progress.stage.rawValue - 1) {
        progress.stage = previous
      }
    }
    if progress.stage != previousStage || progress.letterGroup != previousGroup {
      progress.firstTryHistory = []
    }
  }

  private func pictureMatch(
    after previous: KeyboardGameQuestion?, using random: inout some RandomNumberGenerator
  ) -> KeyboardGameQuestion? {
    let words = KeyboardGamePicture.words.map(\.word)
    let practiced = progress.firstTryHistory.suffix(5).filter { $0 }.count >= 4
    let families = Dictionary(grouping: words, by: { $0.prefix(1) })
    let candidates = words.filter { word in
      if practiced && (families[word.prefix(1)]?.count ?? 0) < 2 { return false }
      switch previous {
      case .matchWord(let last, _), .spellWord(let last): return word != last
      default: return true
      }
    }
    guard let target = candidates.randomElement(using: &random) else { return nil }
    let others = words.filter { $0.first != target.first }.shuffled(using: &random)
    let similar = families[target.prefix(1)]?.filter { $0 != target } ?? []
    let near = similar.filter {
      $0.dropFirst().first == target.dropFirst().first || $0.last == target.last
    }
    var choices = [target]
    if practiced, let foil = (near.isEmpty ? similar : near).randomElement(using: &random) {
      choices.append(foil)
    }
    choices.append(contentsOf: others.prefix(3 - choices.count))
    return .matchWord(target, choices: choices.shuffled(using: &random))
  }

  private mutating func nextQuestion(using random: inout some RandomNumberGenerator) {
    progress.misses = 0
    progress.assisted = nil
    progress.typedCount = 0
    progress.fadedChoices = nil
    let words = KeyboardGamePicture.words
    let previous = progress.question
    switch progress.stage {
    case .explore:
      progress.question = nil
    case .findLetter:
      let groups = KeyboardGamePicture.groups
      let group = progress.letterGroup
      let earlier = group > 0 && Int.random(in: 0..<4, using: &random) == 0
      let pool = earlier ? Array(groups.prefix(group).joined()) : groups[group]
      let choices = pool.filter { previous != .findLetter($0) }
      let candidates = progress.letters?.candidates(choices, after: previous) ?? choices
      if let letter = candidates.randomElement(using: &random) {
        progress.question = .findLetter(letter)
      }
    case .spellWord:
      let choices = words.filter { previous != .spellWord($0.word) }
      if let picture = choices.randomElement(using: &random) {
        progress.question = .spellWord(picture.word)
      }
    case .matchWord:
      progress.question = pictureMatch(after: previous, using: &random)
    case .readAndDo:
      guard let picture = words.randomElement(using: &random),
        let arrow = KeyboardGameArrow.allCases.randomElement(using: &random),
        let letter = KeyboardGamePicture.alphabet.randomElement(using: &random)
      else { return }
      let choices: [KeyboardGameInstruction] = [
        .space, .arrow(arrow), .letter(letter), .word(picture.word),
      ]
      if let instruction = choices.randomElement(using: &random) {
        progress.question = .readAndDo(instruction, picture: picture.word)
      }
    }
  }
}
