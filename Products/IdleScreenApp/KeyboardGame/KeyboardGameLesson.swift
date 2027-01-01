struct KeyboardGameLetters: Codable, Equatable {
  var capital: Set<String> = []
  var lowercase: Set<String> = []
  var review: Set<String> = []
  var firstTryStreaks: [String: Int]?

  var readyLetters: Set<String> {
    let streaks = firstTryStreaks ?? [:]
    return Set(streaks.filter { $0.value == KeyboardGameLevel.itemGoal }.keys)
  }

  var isValid: Bool {
    let alphabet = KeyboardGamePicture.alphabet
    return capital.isSubset(of: alphabet) && lowercase.isSubset(of: alphabet)
      && review.isSubset(of: alphabet)
      && (firstTryStreaks ?? [:]).allSatisfy {
        alphabet.contains($0.key) && (1...KeyboardGameLevel.itemGoal).contains($0.value)
      }
  }

  mutating func recognize(_ letter: String, lowercaseForm: Bool) {
    review.remove(letter)
    if lowercaseForm { lowercase.insert(letter) } else { capital.insert(letter) }
    var streaks = firstTryStreaks ?? [:]
    streaks[letter] = min(streaks[letter, default: 0] + 1, KeyboardGameLevel.itemGoal)
    firstTryStreaks = streaks
  }

  mutating func flagForReview(_ letter: String) {
    review.insert(letter)
    firstTryStreaks?.removeValue(forKey: letter)
  }

  func candidates(_ pool: [String], after previous: KeyboardGameQuestion?, lowercaseForm: Bool)
    -> [String]
  {
    let ready = readyLetters
    let needsPractice = pool.filter { !ready.contains($0) }
    let remaining = needsPractice.isEmpty ? pool : needsPractice
    let choices: [String]
    if let last = previous?.targetLetter, review.contains(last) {
      let other = remaining.filter { !review.contains($0) }
      choices = other.isEmpty ? remaining : other
    } else {
      choices = remaining
    }
    let revisit = choices.filter(review.contains)
    if !revisit.isEmpty { return revisit }
    let known = lowercaseForm ? lowercase : capital
    let unseen = choices.filter { !known.contains($0) }
    return unseen.isEmpty ? choices : unseen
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
  var exampleIndices: [String: Int]?
  var exampleWords: [String: String]?
  var streak: Int?

  mutating func remember(_ word: String, for letter: String) {
    if exampleWords == nil { exampleWords = [:] }
    exampleWords?[letter] = word
  }

  var isValid: Bool { isValid { KeyboardGamePicture.wordsByName[$0] != nil } }

  fileprivate func isValid(wordExists: (String) -> Bool) -> Bool {
    guard KeyboardGamePicture.groups.indices.contains(letterGroup),
      exploredLetters.isSubset(of: KeyboardGamePicture.alphabet),
      (0...12).contains(explorationPresses),
      firstTryHistory.count <= 10, (0...2).contains(misses), typedCount >= 0,
      (0...KeyboardGameLevel.streakGoal).contains(streak ?? 0),
      (streak ?? 0) == 0 || (stage.usesStreak && misses == 0 && assisted != true)
    else { return false }
    guard exampleIndices == nil,
      (exampleWords ?? [:]).allSatisfy({ letter, word in
        KeyboardGamePicture.examples[letter]?.contains(KeyboardGamePicture(word: word)) == true
      })
    else { return false }
    if let letters, !letters.isValid { return false }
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
  let level: KeyboardGameLevel
  private(set) var progress: KeyboardGameProgress
  private(set) var pressCount = 0
  private(set) var pressEffect: KeyboardGamePressEffect?

  var openingPrompt: [String] {
    progress.question?.prompt ?? ["Press any letter!"]
  }

  private let picturePractice: KeyboardGamePicture.Practice

  init(
    progress: KeyboardGameProgress = .init(), level: KeyboardGameLevel = .freePlay,
    picturePractice: KeyboardGamePicture.Practice = .init()
  ) {
    self.picturePractice = picturePractice
    self.level = level
    self.progress = progress.isValid ? progress : .init()
  }

  mutating func startSelectedLevel(using random: inout some RandomNumberGenerator) {
    let group =
      level.usesStarterLetters || level.stage == .explore ? 0 : KeyboardGamePicture.groups.count - 1
    if progress.stage == level.stage {
      if level.stage != .findLetter { return }
      if progress.letterGroup == group {
        if case .firstSound = progress.question {
          if level == .firstSounds { return }
        } else if level != .firstSounds {
          return
        }
      }
    }
    progress = KeyboardGameProgress(stage: level.stage, letterGroup: group)
    nextQuestion(using: &random)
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

  // Older saves stored offsets into a single fixed cycle per letter.
  private static let previousExamples = [
    "A": ["APPLE", "ANT", "APE", "AXE"],
    "B": ["BALL", "BAG", "BAT", "BED", "BEE", "BIB", "BOX", "BUS"],
    "C": ["CAT", "CAN", "CAR", "COW", "CUP"],
    "D": ["DOG", "DRUM", "DONUT"],
    "E": ["EGG", "EYE", "EAR"],
    "F": ["FISH", "FAN", "FOX"],
    "G": ["GOAT", "GEM", "GRAPES"],
    "H": ["HAT", "HEN", "HOUSE"],
    "I": ["IGLOO", "ICE", "INK"],
    "J": ["JET", "JAR", "JUICE"],
    "K": ["KEY", "KITE", "KING"],
    "L": ["LION", "LOG", "LEAF"],
    "M": ["MOON", "MOP", "MUG", "MAP"],
    "N": ["NEST", "NET", "NUT"],
    "O": ["OWL", "ORANGE", "OVEN"],
    "P": ["PIG", "PAN", "PIE"],
    "Q": ["QUEEN", "QUILT", "QUILL"],
    "R": ["RABBIT", "RAT", "RING"],
    "S": ["SUN", "SAW", "SUB", "SIX"],
    "T": ["TREE", "TIE", "TOP", "TUB"],
    "U": ["UMBRELLA", "UNICORN", "UFO"],
    "V": ["VOLCANO", "VAN", "VASE"],
    "W": ["WHALE", "WATCH", "WAGON"],
    "X": ["X-RAY", "XYLOPHONE", "T-REX", "BOX", "FOX", "SIX"],
    "Y": ["YOYO", "YARN", "YACHT"],
    "Z": ["ZEBRA", "ZIPPER", "ZOO"],
  ]

  static func restoredProgress(_ saved: KeyboardGameProgress) -> KeyboardGameProgress {
    var restored = saved
    if let indices = saved.exampleIndices {
      guard saved.exampleWords == nil else { return .init() }
      var words: [String: String] = [:]
      for (letter, index) in indices {
        guard let prior = previousExamples[letter], prior.indices.contains(index),
          let pictures = KeyboardGamePicture.examples[letter]
        else { return .init() }
        words[letter] = prior[...index].last { pictures.contains(KeyboardGamePicture(word: $0)) }
      }
      restored.exampleWords = words
      restored.exampleIndices = nil
    }
    if restored.exampleWords?["B"] == "BIKE" {
      restored.exampleWords?["B"] = "BICYCLE"
    }
    if restored.isValid { return restored }
    // Replace the round only if the entire save was valid with an earlier word list.
    guard previousWordLists.contains(where: { restored.isValid(wordExists: $0.contains) })
    else { return .init() }

    var random = SystemRandomNumberGenerator()
    var lesson = KeyboardGameLesson()
    lesson.progress = restored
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
    if progress.stage == .explore { return explore(key) }
    guard let question = progress.question else { return .ignored }

    switch (question, key) {
    case (.firstSound(let word), .letter(let letter)):
      if word.hasPrefix(letter) {
        progress.remember(word, for: letter)
        let example = KeyboardGamePicture(word: word)
        return complete(question, speech: [example.introduction(for: letter)], using: &random)
      }
      return miss(["That's \(letter)."] + question.prompt, effect: .compare(letter))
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

  var explorationPicture: KeyboardGamePicture? {
    guard case .explore(let letter) = progress.question else { return nil }
    let pictures = picturePractice.pictures(for: letter)
    return pictures.first { $0.word == progress.exampleWords?[letter] } ?? pictures.first
  }

  private mutating func explore(_ key: KeyboardGameKey) -> KeyboardGameFeedback {
    guard case .letter(let letter) = key else { return .ignored }
    let pictures = picturePractice.pictures(for: letter)
    guard !pictures.isEmpty else { return .ignored }
    let previous = pictures.firstIndex { $0.word == progress.exampleWords?[letter] }
    let picture = pictures[((previous ?? -1) + 1) % pictures.count]
    recordPress(.explore)
    progress.question = .explore(letter)
    progress.exploredLetters.insert(letter)
    progress.remember(picture.word, for: letter)
    return .changed(speech: [picture.introduction(for: letter)])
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
    recordPractice(independent: false)
    return .changed(speech: speech)
  }

  mutating func markAssisted() -> Bool {
    guard progress.stage != .explore, progress.assisted != true else { return false }
    progress.assisted = true
    recordPractice(independent: false)
    return true
  }

  private mutating func recordPractice(independent: Bool) {
    if let letter = progress.question?.targetLetter {
      var letters = progress.letters ?? KeyboardGameLetters()
      if independent {
        letters.recognize(letter, lowercaseForm: level == .lowercase)
      } else {
        letters.flagForReview(letter)
      }
      progress.letters = letters
    } else if progress.stage.usesStreak {
      progress.streak =
        independent ? min((progress.streak ?? 0) + 1, KeyboardGameLevel.streakGoal) : 0
    }
  }

  private mutating func complete(
    _ question: KeyboardGameQuestion, speech: [String] = [],
    using random: inout some RandomNumberGenerator
  ) -> KeyboardGameFeedback {
    recordPress()
    let correct = progress.misses == 0
    recordPractice(independent: correct && progress.assisted != true)
    if progress.assisted != true || (!correct && question.stage != .matchWord) {
      progress.firstTryHistory = Array((progress.firstTryHistory + [correct]).suffix(10))
    }
    nextQuestion(using: &random)
    return .completed(question, speech: speech)
  }

  private func pictureMatch(
    after previous: KeyboardGameQuestion?, using random: inout some RandomNumberGenerator
  ) -> KeyboardGameQuestion? {
    let words = KeyboardGamePicture.words.map(\.word)
    let practiced = level == .similarWords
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
      let pool = Array(groups.prefix(group + 1).joined())
      let choices = pool.filter { previous?.targetLetter != $0 }
      let candidates =
        progress.letters?.candidates(choices, after: previous, lowercaseForm: level == .lowercase)
        ?? choices
      if let letter = candidates.randomElement(using: &random) {
        if level == .firstSounds,
          let word = KeyboardGameQuestion.soundWords[letter]?.first(where: {
            $0 != progress.exampleWords?[letter]
          })
        {
          progress.question = .firstSound(word)
        } else {
          progress.question = .findLetter(letter)
        }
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
