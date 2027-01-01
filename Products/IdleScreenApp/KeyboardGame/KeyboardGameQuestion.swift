import Foundation

enum KeyboardGameLevel: String, CaseIterable {
  case freePlay, firstLetters, capitals, lowercase, firstSounds, countThree, countFive, countNine
  case spellWords, matchWords, similarWords, instructions

  static let itemGoal = 3
  static let streakGoal = 10

  var title: String {
    switch self {
    case .freePlay: "Free Play"
    case .firstLetters: "Find letters · S A T P I N"
    case .capitals: "Find capitals · A–Z"
    case .lowercase: "Find lowercase letters · a–z"
    case .firstSounds: "First sounds · S A T P I N"
    case .countThree: "Count · 1–3"
    case .countFive: "Count · 1–5"
    case .countNine: "Count · 0–9"
    case .spellWords: "Copy three-letter words"
    case .matchWords: "Match words to pictures"
    case .similarWords: "Match similar words"
    case .instructions: "Read instructions"
    }
  }

  var stage: KeyboardGameStage {
    switch self {
    case .firstLetters, .capitals, .lowercase, .firstSounds: .findLetter
    case .spellWords: .spellWord
    case .matchWords, .similarWords: .matchWord
    case .instructions: .readAndDo
    case .freePlay, .countThree, .countFive, .countNine: .explore
    }
  }

  var usesStarterLetters: Bool { self == .firstLetters || self == .firstSounds }

  var band: KeyboardGameCounting.Band? {
    switch self {
    case .countThree: .small
    case .countFive: .medium
    case .countNine: .all
    default: nil
    }
  }
}

enum KeyboardGameStage: Int, CaseIterable, Codable {
  case explore, findLetter, spellWord, matchWord, readAndDo

  var usesStreak: Bool { self == .spellWord || self == .matchWord || self == .readAndDo }
}

enum KeyboardGameArrow: String, CaseIterable, Codable {
  case up = "UP"
  case down = "DOWN"
  case left = "LEFT"
  case right = "RIGHT"
}

enum KeyboardGameKey: Equatable {
  case letter(String)
  case number(Int)
  case space
  case arrow(KeyboardGameArrow)
}

enum KeyboardGameInstruction: Equatable, Codable {
  case space
  case arrow(KeyboardGameArrow)
  case letter(String)
  case word(String)

  var title: String {
    switch self {
    case .space: "PRESS THE SPACE BAR"
    case .arrow(let arrow): "PRESS THE \(arrow.rawValue) ARROW"
    case .letter(let letter): "PRESS \(letter)"
    case .word(let word): "TYPE \(word)"
    }
  }

  var spoken: String {
    switch self {
    case .space: "Press the space bar."
    case .arrow(let arrow): "Press the \(arrow.rawValue.lowercased()) arrow."
    case .letter(let letter): "Press \(letter)."
    case .word(let word): "Type \(word.lowercased())."
    }
  }

  var answer: [KeyboardGameKey] {
    switch self {
    case .space: [.space]
    case .arrow(let arrow): [.arrow(arrow)]
    case .letter(let letter): [.letter(letter)]
    case .word(let word): word.map { .letter(String($0)) }
    }
  }

  fileprivate func isValid(wordExists: (String) -> Bool) -> Bool {
    switch self {
    case .letter(let letter): KeyboardGamePicture.alphabet.contains(letter)
    case .word(let word): wordExists(word)
    case .space, .arrow: true
    }
  }
}

enum KeyboardGameQuestion: Equatable, Codable {
  case explore(String)
  case findLetter(String)
  case firstSound(String)
  case spellWord(String)
  case matchWord(String, choices: [String])
  case readAndDo(KeyboardGameInstruction, picture: String)

  var stage: KeyboardGameStage {
    switch self {
    case .explore: .explore
    case .findLetter, .firstSound: .findLetter
    case .spellWord: .spellWord
    case .matchWord: .matchWord
    case .readAndDo: .readAndDo
    }
  }

  static let soundWords = [
    "S": ["SUN", "SAW"], "A": ["ANT", "APPLE"], "T": ["TOP", "TUB"],
    "P": ["PIG", "PIE"], "I": ["IGLOO", "INK"], "N": ["NET", "NOSE"],
  ]

  var targetLetter: String? {
    switch self {
    case .findLetter(let letter): letter
    case .firstSound(let word): String(word.prefix(1))
    default: nil
    }
  }

  var length: Int {
    switch self {
    case .spellWord(let word): word.count
    case .readAndDo(let instruction, _): instruction.answer.count
    default: 1
    }
  }

  var prompt: [String] {
    switch self {
    case .explore: ["Press any letter!"]
    case .firstSound(let word): ["Which letter makes the first sound in", "\(word.capitalized)."]
    case .findLetter(let letter): ["Can you find \(letter)?"]
    case .spellWord(let word): ["\(word.capitalized).", "Let's spell it!"]
    case .matchWord, .readAndDo: []
    }
  }

  func isValid(
    for group: Int, wordExists: (String) -> Bool = { KeyboardGamePicture.wordsByName[$0] != nil }
  ) -> Bool {
    switch self {
    case .explore(let letter):
      return KeyboardGamePicture.alphabet.contains(letter)
    case .firstSound(let word):
      return group == 0 && Self.soundWords[String(word.prefix(1))]?.contains(word) == true
    case .findLetter(let letter):
      return KeyboardGamePicture.groups.prefix(group + 1).joined().contains(letter)
    case .spellWord(let word):
      return wordExists(word)
    case .matchWord(let word, let choices):
      return choices.count == 3 && Set(choices).count == 3 && choices.contains(word)
        && choices.allSatisfy(wordExists)
    case .readAndDo(let instruction, let picture):
      return instruction.isValid(wordExists: wordExists) && wordExists(picture)
    }
  }
}

struct KeyboardGameCounting: Codable, Equatable {
  enum Band: String, Codable, CaseIterable {
    case small, medium, all

    var digits: ClosedRange<Int> {
      switch self {
      case .small: 1...3
      case .medium: 1...5
      case .all: 0...9
      }
    }
  }
  let band: Band
  private struct Skill: Codable, Equatable {
    // Older saves counted successes even when separated by misses.
    var independentAnswers: Int?
    var needsReview = false
    var lastWord: String?
    var lastArrangement: Int?
    var firstTryStreak: Int?

    var isValid: Bool {
      (0...2).contains(independentAnswers ?? 0)
        && (lastWord.map(KeyboardGameCounting.pictures.contains) ?? true)
        && (lastArrangement.map(KeyboardGameCounting.arrangements.contains) ?? true)
        && (0...KeyboardGameLevel.itemGoal).contains(firstTryStreak ?? 0)
    }

    var weight: Int {
      let goal = KeyboardGameLevel.itemGoal
      return 1 + goal - (firstTryStreak ?? 0) + (needsReview ? goal : 0)
    }
  }

  private static let digits = 0...9
  private static let arrangements = 0...2
  private static let pictures = [
    "APPLE", "BALL", "CAT", "DOG", "EGG", "FOX", "BEE", "PIG", "MUG", "KITE", "DRUM", "LEAF", "HAT",
    "BUS", "FISH", "SUN",
  ]

  var target = 1
  var word = Self.pictures[0]
  var arrangement = 0
  var counted = 0
  var demonstration = true
  var helped = false
  var revealed = false
  var misses = 0

  private var skills = Array(repeating: Skill(), count: Self.digits.count)
  private var recorded = false

  init(demonstrating digit: Int, band: Band = .small) {
    self.band = band
    demonstrate(digit)
  }

  var visibleObjects: Int { target }

  var readyDigits: Set<Int> {
    guard skills.count == Self.digits.count else { return [] }
    return Set(availableDigits.filter { skills[$0].firstTryStreak == KeyboardGameLevel.itemGoal })
  }

  var isValid: Bool {
    guard Self.digits.contains(target), Self.pictures.contains(word),
      Self.arrangements.contains(arrangement), (0...target).contains(counted),
      (0...2).contains(misses), skills.count == Self.digits.count,
      skills.allSatisfy(\.isValid)
    else { return false }
    return demonstration ? !recorded : availableDigits.contains(target)
  }

  private var availableDigits: ClosedRange<Int> { band.digits }

  mutating func demonstrate(_ digit: Int) {
    guard Self.digits.contains(digit) else { return }
    resetRound()
    target = digit
    word = Self.pictures[digit % Self.pictures.count]
    arrangement = 0
    demonstration = true
  }

  mutating func markHelped() {
    helped = true
    guard !demonstration, skills.indices.contains(target) else { return }
    skills[target].firstTryStreak = nil
    skills[target].needsReview = true
  }

  mutating func record(independent: Bool) {
    guard !demonstration, !recorded, isValid else { return }
    recorded = true
    let unassisted = independent && !helped && !revealed && misses == 0
    if unassisted {
      let streak = skills[target].firstTryStreak ?? 0
      skills[target].firstTryStreak = min(streak + 1, KeyboardGameLevel.itemGoal)
    } else {
      skills[target].firstTryStreak = nil
    }
    skills[target].needsReview = !unassisted
    skills[target].lastWord = word
    skills[target].lastArrangement = arrangement
  }

  mutating func nextRound(using random: inout some RandomNumberGenerator) {
    let choices = availableDigits.filter { $0 != target }
    let totalWeight = choices.reduce(0) { $0 + skills[$1].weight }
    var ticket = Int.random(in: 0..<totalWeight, using: &random)
    for digit in choices {
      ticket -= skills[digit].weight
      if ticket < 0 {
        target = digit
        break
      }
    }
    if let picture = Self.pictures.filter({ $0 != word && $0 != skills[target].lastWord })
      .randomElement(using: &random)
    {
      word = picture
    }
    if let layout = Self.arrangements.filter({
      $0 != arrangement && $0 != skills[target].lastArrangement
    }).randomElement(using: &random) {
      arrangement = layout
    }
    resetRound()
    demonstration = false
  }

  private mutating func resetRound() {
    counted = 0
    helped = false
    revealed = false
    misses = 0
    recorded = false
  }
}
