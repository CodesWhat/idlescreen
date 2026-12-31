import Foundation

enum KeyboardGameStage: Int, CaseIterable, Codable {
  case explore, findLetter, spellWord, matchWord, readAndDo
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
  case spellWord(String)
  case matchWord(String, choices: [String])
  case readAndDo(KeyboardGameInstruction, picture: String)

  var stage: KeyboardGameStage {
    switch self {
    case .explore: .explore
    case .findLetter: .findLetter
    case .spellWord: .spellWord
    case .matchWord: .matchWord
    case .readAndDo: .readAndDo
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
