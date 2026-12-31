import Foundation
import Testing

@Suite("Keyboard game lessons")
struct KeyboardGameLessonTests {
  @Test func exploreNeedsTwelvePressesAndSixDifferentLetters() {
    var random = LessonRandom()
    var lesson = KeyboardGameLesson()
    let firstB = lesson.press(.letter("B"), using: &random)
    #expect(firstB == .changed(speech: ["B is for ball!"]))
    for _ in 0..<11 { _ = lesson.press(.letter("B"), using: &random) }
    #expect(lesson.progress.stage == .explore)
    #expect(lesson.progress.explorationPresses == 12)
    #expect(lesson.pressCount == 12)
    let space = lesson.press(.space, using: &random)
    #expect(space == .ignored)
    let repeatedA = lesson.press(.letter("A"), isRepeat: true, using: &random)
    #expect(repeatedA == .ignored)
    #expect(lesson.pressCount == 12)
    for letter in ["A", "C", "D", "E"] { _ = lesson.press(.letter(letter), using: &random) }
    #expect(lesson.progress.stage == .explore)
    _ = lesson.press(.letter("F"), using: &random)
    #expect(lesson.progress.stage == .findLetter)
    #expect(lesson.progress.letterGroup == 0)
    #expect(lesson.progress.firstTryHistory.isEmpty)
    #expect(lesson.progress.question?.isValid(for: 0) == true)

    var fresh = KeyboardGameLesson()
    for letter in ["A", "B", "C", "D", "E", "F", "A", "B", "C", "D", "E"] {
      _ = fresh.press(.letter(letter), using: &random)
    }
    #expect(fresh.progress.stage == .explore)
    _ = fresh.press(.letter("A"), using: &random)
    #expect(fresh.progress.stage == .findLetter)
  }

  @Test func comparisonExpiresOnlyForThePressThatShowedIt() {
    var random = LessonRandom()
    var lesson = lesson(for: .findLetter("B"))
    _ = lesson.press(.letter("D"), using: &random)
    let firstPress = lesson.pressCount
    #expect(lesson.pressEffect?.comparedLetter == "D")
    let number = lesson.press(.number(1), using: &random)
    #expect(number == .ignored)
    #expect(lesson.pressCount == firstPress)
    #expect(lesson.pressEffect?.comparedLetter == "D")

    _ = lesson.press(.letter("P"), using: &random)
    let clearedByOldPress = lesson.clearComparison(afterPress: firstPress)
    #expect(!clearedByOldPress)
    #expect(lesson.pressEffect?.comparedLetter == "P")
    let clearedByLatestPress = lesson.clearComparison(afterPress: lesson.pressCount)
    #expect(clearedByLatestPress)
    #expect(lesson.pressEffect == nil)
    #expect(lesson.progress.question == .findLetter("B"))
    #expect(lesson.progress.misses == 2)

    _ = lesson.press(.letter("D"), using: &random)
    _ = lesson.press(.letter("B"), using: &random)
    #expect(lesson.pressEffect == nil)
  }

  @Test func findLetterHintsOnSecondMissAndCountsOnlyTheFirstTry() {
    var random = LessonRandom()
    var lesson = lesson(for: .findLetter("B"), group: 2)
    #expect(lesson.progress.question?.prompt == ["Can you find B?"])
    let number = lesson.press(.number(1), using: &random)
    #expect(number == .ignored)
    let wrongD = lesson.press(.letter("D"), using: &random)
    #expect(wrongD == .changed(speech: ["That's D.", "Let's find B."]))
    #expect(lesson.progress.misses == 1)
    let repeatedD = lesson.press(.letter("D"), isRepeat: true, using: &random)
    #expect(repeatedD == .ignored)
    #expect(lesson.progress.misses == 1)
    _ = lesson.press(.letter("D"), using: &random)
    let play = lesson.progress
    #expect(play.misses == 2)
    #expect(play.question == .findLetter("B"))
    if case .completed(.findLetter("B"), _) = lesson.press(.letter("B"), using: &random) {
      #expect(lesson.progress.firstTryHistory == [false])
      #expect(lesson.progress.misses == 0)
      #expect(lesson.progress.question != play.question)
    } else {
      Issue.record("Expected a completed B prompt")
    }
  }

  @Test func spellingTracksTheNextLetterAndSpeaksTheCompletedWord() {
    var random = LessonRandom()
    var lesson = lesson(for: .spellWord("CAT"))
    let arrow = lesson.press(.arrow(.left), using: &random)
    #expect(arrow == .ignored)
    let firstLetter = lesson.press(.letter("C"), using: &random)
    #expect(firstLetter == .changed(speech: ["C."]))
    #expect(lesson.progress.typedCount == 1)
    let repeatedA = lesson.press(.letter("A"), isRepeat: true, using: &random)
    #expect(repeatedA == .ignored)
    let wrongLetter = lesson.press(.letter("D"), using: &random)
    #expect(wrongLetter == .changed(speech: []))
    #expect(lesson.progress.typedCount == 1)
    #expect(lesson.pressEffect == .retry)
    let wrongPress = lesson.pressCount
    let secondMiss = lesson.press(.letter("D"), using: &random)
    #expect(secondMiss == .changed(speech: []))
    #expect(lesson.pressCount == wrongPress + 1)
    let secondLetter = lesson.press(.letter("A"), using: &random)
    #expect(secondLetter == .changed(speech: ["A."]))
    #expect(lesson.pressEffect == nil)
    let lastLetter = lesson.press(.letter("T"), using: &random)
    #expect(
      lastLetter == .completed(.spellWord("CAT"), speech: ["T.", "Cat."])
    )
    #expect(lesson.progress.firstTryHistory == [false])
    #expect(lesson.progress.typedCount == 0)
    #expect(lesson.progress.question != .spellWord("CAT"))
  }

  @Test func matchWordStaysSilentUntilTheCorrectNumber() {
    var random = LessonRandom()
    let question = KeyboardGameQuestion.matchWord("CAT", choices: ["DOG", "CAT", "PIG"])
    var lesson = lesson(for: question)
    #expect(question.prompt.isEmpty)
    let letter = lesson.press(.letter("C"), using: &random)
    #expect(letter == .ignored)
    let zero = lesson.press(.number(0), using: &random)
    #expect(zero == .ignored)
    let repeatedNumber = lesson.press(.number(2), isRepeat: true, using: &random)
    #expect(repeatedNumber == .ignored)
    #expect(lesson.progress.fadedChoices == nil)
    let wrongOne = lesson.press(.number(1), using: &random)
    #expect(wrongOne == .changed(speech: []))
    #expect(lesson.progress.fadedChoices == [1])
    let wrongThree = lesson.press(.number(3), using: &random)
    #expect(wrongThree == .changed(speech: []))
    let space = lesson.press(.space, using: &random)
    #expect(space == .ignored)
    #expect(lesson.progress.fadedChoices == [1, 3])
    #expect(lesson.progress.question == question)
    let correct = lesson.press(.number(2), using: &random)
    #expect(correct == .completed(question, speech: ["Cat."]))
    #expect(lesson.progress.fadedChoices == nil)
    #expect(lesson.progress.firstTryHistory == [false])
  }

  @Test func savedFadesMustBelongToAnIncorrectChoiceInAValidRound() {
    let question = KeyboardGameQuestion.matchWord("CAT", choices: ["DOG", "CAT", "PIG"])
    var progress = KeyboardGameProgress(stage: .matchWord, question: question, fadedChoices: [1])
    #expect(progress.isValid)
    progress.fadedChoices = [2]
    #expect(!progress.isValid)
    progress.fadedChoices = [Int.min]
    #expect(!progress.isValid)
    progress.question = .matchWord("CAT", choices: [])
    #expect(!progress.isValid)
  }

  @MainActor
  @Test(arguments: [
    KeyboardGameQuestion.spellWord("LIP"),
    .matchWord("LEG", choices: ["EAR", "LEG", "GEM"]),
    .matchWord("EGG", choices: ["PEN", "EGG", "TUB"]),
    .readAndDo(.word("MAP"), picture: "DOG"),
    .readAndDo(.space, picture: "ICE"),
  ])
  func removedWordsReplaceOnlyTheSavedRound(question: KeyboardGameQuestion) throws {
    let name = "com.idlescreen.game-tests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let preferences = KeyboardGamePreferences(defaults: defaults)
    let saved = KeyboardGameProgress(
      stage: question.stage, letterGroup: 3, exploredLetters: ["A", "B", "C", "D", "E", "F"],
      explorationPresses: 12, firstTryHistory: [true, false],
      question: question, misses: 1, typedCount: question.length - 1,
      fadedChoices: question.stage == .matchWord ? [1] : nil)
    #expect(!saved.isValid)
    preferences.saveProgress(saved)

    let restored = preferences.loadProgress()
    #expect(restored.isValid)
    #expect(restored.question?.stage == question.stage)
    #expect(restored.question != saved.question)
    var expected = saved
    expected.question = restored.question
    expected.misses = 0
    expected.typedCount = 0
    expected.fadedChoices = nil
    #expect(restored == expected)
    #expect(KeyboardGameLesson(progress: restored).progress == expected)
  }

  @Test func removedWordsDoNotRescueInvalidRounds() {
    let rounds: [(KeyboardGameQuestion, Set<Int>)] = [
      (.matchWord("LEG", choices: ["EAR", "LEG", "TUB"]), [1]),
      (.matchWord("LEG", choices: ["EAR", "LEG", "EAR"]), [1]),
      (.matchWord("LEG", choices: ["EAR", "LEG", "GEM"]), [2]),
    ]
    for (question, fades) in rounds {
      let saved = KeyboardGameProgress(
        stage: .matchWord, letterGroup: 3, firstTryHistory: [true],
        question: question, misses: 1, fadedChoices: fades)
      #expect(KeyboardGameLesson.restoredProgress(saved) == .init())
    }
    let overtyped = KeyboardGameProgress(
      stage: .spellWord, letterGroup: 3, question: .spellWord("LIP"), typedCount: 3)
    #expect(KeyboardGameLesson.restoredProgress(overtyped) == .init())
  }

  @Test(arguments: [
    KeyboardGameInstruction.space, .arrow(.up), .letter("M"), .word("CAT"),
  ])
  func readAndDoReactsAndSpeaksOnlyAfterTheInstruction(instruction: KeyboardGameInstruction) {
    var random = LessonRandom()
    let question = KeyboardGameQuestion.readAndDo(instruction, picture: "DOG")
    var lesson = lesson(for: question)
    #expect(question.prompt.isEmpty)
    let modifier = lesson.press(nil, using: &random)
    #expect(modifier == .ignored)
    let number = lesson.press(.number(1), using: &random)
    #expect(number == .ignored)
    let wrongArrow = lesson.press(.arrow(.right), using: &random)
    #expect(wrongArrow == .changed(speech: []))
    #expect(lesson.progress.typedCount == 0)
    #expect(lesson.pressEffect == .retry)
    for (offset, key) in instruction.answer.dropLast().enumerated() {
      let partial = lesson.press(key, using: &random)
      #expect(partial == .changed(speech: []))
      #expect(lesson.progress.typedCount == offset + 1)
      #expect(lesson.pressEffect == nil)
    }
    let last = lesson.press(instruction.answer.last, using: &random)
    #expect(last == .completed(question, speech: [instruction.spoken]))
    #expect(lesson.progress.firstTryHistory == [false])
  }

  @Test func firstTryAnswersAdvanceThroughGroupsAndEveryStage() {
    let ready = Array(repeating: true, count: 7) + [false, false]
    let steps: [(KeyboardGameQuestion, Int, KeyboardGameStage, Int)] = [
      (.findLetter("S"), 0, .findLetter, 1),
      (.findLetter("M"), 1, .findLetter, 2),
      (.findLetter("E"), 2, .findLetter, 3),
      (.findLetter("J"), 3, .spellWord, 3),
      (.spellWord("CAT"), 3, .matchWord, 3),
      (.matchWord("CAT", choices: ["CAT", "DOG", "PIG"]), 3, .readAndDo, 3),
    ]
    var random = LessonRandom()
    for (question, group, nextStage, nextGroup) in steps {
      var lesson = lesson(for: question, group: group, firstTryHistory: ready)
      complete(question, in: &lesson, using: &random)
      #expect(lesson.progress.stage == nextStage)
      #expect(lesson.progress.letterGroup == nextGroup)
      #expect(lesson.progress.firstTryHistory.isEmpty)
      if nextStage == .matchWord, case .matchWord(let word, _) = lesson.progress.question {
        #expect(word != "CAT")
      }
    }
  }

  @Test func lowFirstTryAccuracyStepsBackOneAndNeverReturnsToExplore() {
    let struggling = [true, true] + Array(repeating: false, count: 7)
    let steps: [(KeyboardGameQuestion, Int, KeyboardGameStage, Int)] = [
      (.readAndDo(.space, picture: "CAT"), 3, .matchWord, 3),
      (.matchWord("CAT", choices: ["CAT", "DOG", "PIG"]), 3, .spellWord, 3),
      (.spellWord("CAT"), 3, .findLetter, 3),
      (.findLetter("J"), 3, .findLetter, 2),
      (.findLetter("S"), 0, .findLetter, 0),
    ]
    var random = LessonRandom()
    for (question, group, nextStage, nextGroup) in steps {
      var lesson = lesson(for: question, group: group, firstTryHistory: struggling)
      complete(question, in: &lesson, using: &random)
      #expect(lesson.progress.stage == nextStage)
      #expect(lesson.progress.letterGroup == nextGroup)
      #expect(lesson.progress.firstTryHistory.count == (group == 0 ? 10 : 0))
    }
  }

  @Test func firstTryHistoryUsesOnlyTheMostRecentTenCompletedRounds() {
    let middle = [false, false, true, true, true, true, true, true, true, false]
    var random = LessonRandom()
    var lesson = lesson(for: .findLetter("S"), group: 0, firstTryHistory: middle)
    _ = lesson.press(.letter("D"), using: &random)
    #expect(lesson.progress.firstTryHistory == middle)
    _ = lesson.press(.letter("S"), using: &random)
    #expect(lesson.progress.firstTryHistory == Array(middle.dropFirst()) + [false])
    #expect(lesson.progress.letterGroup == 0)
    if let next = lesson.progress.question {
      complete(next, in: &lesson, using: &random)
    }
    #expect(lesson.progress.letterGroup == 1)
    #expect(lesson.progress.firstTryHistory.isEmpty)
  }

  @Test func missedLetterReturnsAfterAnotherQuestionUntilAnsweredIndependently() throws {
    var random = LessonRandom()
    var lesson = lesson(for: .findLetter("S"), group: 0)
    _ = lesson.press(.letter("A"), using: &random)
    _ = lesson.press(.letter("S"), using: &random)
    let data = try JSONEncoder().encode(lesson.progress)
    lesson = KeyboardGameLesson(
      progress: try JSONDecoder().decode(KeyboardGameProgress.self, from: data))
    let intervening = try #require(lesson.progress.question)
    #expect(intervening != .findLetter("S"))
    complete(intervening, in: &lesson, using: &random)
    #expect(lesson.progress.question == .findLetter("S"))
    #expect(lesson.progress.letters?.review == ["S"])
    _ = lesson.press(.letter("S"), using: &random)
    #expect(lesson.progress.letters?.review.isEmpty == true)
    #expect(lesson.progress.letters?.capital.contains("S") == true)
  }

  @Test func twoDifficultLettersCannotCrowdOutTheRestOfTheGroup() throws {
    var random = LessonRandom()
    var lesson = lesson(for: .findLetter("S"), group: 0)
    var seen = Set<String>()
    for _ in 0..<20 {
      guard case .findLetter(let letter) = lesson.progress.question else {
        Issue.record("Advanced before practicing the whole group")
        return
      }
      seen.insert(letter)
      if letter == "S" || letter == "A" { _ = lesson.markAssisted() }
      _ = lesson.press(.letter(letter), using: &random)
    }
    #expect(seen == Set(KeyboardGamePicture.groups[0]))
    #expect(lesson.progress.letters?.review == ["S", "A"])
  }

  @Test func laterGroupsMixInEarlierLetters() {
    var random = LessonRandom()
    var lesson = lesson(for: .findLetter("J"), group: 3)
    var earlier = 0
    for _ in 0..<120 {
      guard case .findLetter(let letter) = lesson.progress.question else {
        Issue.record("Expected a letter question")
        return
      }
      if !KeyboardGamePicture.groups[3].contains(letter) { earlier += 1 }
      // Each round has a miss, so reset the window each time to stay in this group.
      _ = lesson.press(.letter(letter == "A" ? "B" : "A"), using: &random)
      _ = lesson.press(.letter(letter), using: &random)
      var saved = lesson.progress
      saved.firstTryHistory = []
      lesson = KeyboardGameLesson(progress: saved)
    }
    #expect((18...42).contains(earlier))
  }

  @Test func picturesCoverTheAlphabetAndAllWords() {
    let alphabet = Set(KeyboardGamePicture.alphabet)
    let letterPictures = KeyboardGamePicture.letterPictures
    let words = KeyboardGamePicture.words
    #expect(
      KeyboardGamePicture.groups.map { $0.joined() } == ["SATPIN", "MDGOCK", "EURHBFL", "JVWXYZQ"])
    #expect(Set(letterPictures.keys) == alphabet)
    #expect(words.count == 40)
    #expect(Set(words.map(\.word)).count == words.count)
    for entry in Array(letterPictures.values) + words {
      #expect(!entry.word.isEmpty && entry.word.allSatisfy { alphabet.contains(String($0)) })
      #expect(entry.url != nil)
    }
    for (letter, picture) in letterPictures {
      #expect(letter == "X" ? picture.word == "FOX" : picture.word.hasPrefix(letter))
    }
    #expect(words.allSatisfy { $0.word.count == 3 })
  }

  @Test func pictureMatchingChecksBeyondTheFirstLetterAfterIndependentSuccess() {
    var random = LessonRandom()
    let question = KeyboardGameQuestion.matchWord("CAT", choices: ["CAT", "DOG", "PIG"])
    let cases = [
      ([true, true], 1), ([true, true, true], 2), ([false, true, true, true], 2),
      ([true, true, true, false, false], 1),
    ]
    for (history, expected) in cases {
      for _ in 0..<40 {
        var lesson = lesson(for: question, firstTryHistory: history)
        complete(question, in: &lesson, using: &random)
        guard case .matchWord(let target, let choices) = lesson.progress.question else {
          Issue.record("Expected a picture match")
          return
        }
        #expect(target != "CAT" && lesson.progress.isValid)
        let matches = choices.filter { $0.first == target.first }
        #expect(matches.count == expected)
      }
    }
  }

  @Test func generatedMatchChoicesHaveThreeDistinctPictures() {
    var random = LessonRandom()
    var lesson = lesson(for: .matchWord("CAT", choices: ["CAT", "DOG", "PIG"]))
    for _ in 0..<50 {
      guard case .matchWord(let word, let choices) = lesson.progress.question,
        let answer = choices.firstIndex(of: word)
      else {
        Issue.record("Expected a match with the answer among its choices")
        return
      }
      #expect(choices.count == 3)
      #expect(Set(choices.compactMap { KeyboardGamePicture.wordsByName[$0]?.url }).count == 3)
      let different = choices.indices.first { $0 != answer } ?? 0
      _ = lesson.press(.number(different + 1), using: &random)
      _ = lesson.press(.number(answer + 1), using: &random)
      var saved = lesson.progress
      saved.firstTryHistory = []
      lesson = KeyboardGameLesson(progress: saved)
    }
  }

  private func lesson(
    for question: KeyboardGameQuestion, group: Int = 3, firstTryHistory: [Bool] = []
  ) -> KeyboardGameLesson {
    let known = Set(KeyboardGamePicture.groups[group])
    let reviewed = KeyboardGameLetters(capital: known, lowercase: known)
    return KeyboardGameLesson(
      progress: .init(
        stage: question.stage, letterGroup: group, firstTryHistory: firstTryHistory,
        question: question, letters: firstTryHistory.isEmpty ? nil : reviewed))
  }

  private func complete(
    _ question: KeyboardGameQuestion, in lesson: inout KeyboardGameLesson,
    using random: inout LessonRandom
  ) {
    let keys: [KeyboardGameKey]
    switch question {
    case .explore(let letter), .findLetter(let letter): keys = [.letter(letter)]
    case .spellWord(let word): keys = word.map { .letter(String($0)) }
    case .matchWord(let word, let choices):
      keys = choices.firstIndex(of: word).map { [.number($0 + 1)] } ?? []
    case .readAndDo(let instruction, _): keys = instruction.answer
    }
    for key in keys { _ = lesson.press(key, using: &random) }
  }
}

struct LessonRandom: RandomNumberGenerator {
  private var state: UInt64 = 753

  mutating func next() -> UInt64 {
    state = 2_862_933_555_777_941_757 &* state &+ 3_037_000_493
    return state
  }
}

@Suite("Keyboard game counting")
struct KeyboardGameCountingTests {
  @Test func startsWithSmallSetsAndVaryingScenes() {
    var counting = KeyboardGameCounting(demonstrating: 8)
    var random = LessonRandom()
    #expect(counting.demonstration)
    #expect(counting.target == 8)

    var seen: Set<Int> = []
    for _ in 0..<30 {
      let prior = counting
      counting.nextRound(using: &random)
      #expect(counting.isValid)
      #expect(!counting.demonstration)
      #expect(counting.target != prior.target)
      #expect(counting.word != prior.word)
      #expect(counting.arrangement != prior.arrangement)
      seen.insert(counting.target)
    }
    #expect(seen == [1, 2, 3])
  }

  @Test func revisitingAQuantityChangesItsObjectsAndArrangementAcrossSessions() throws {
    var counting = KeyboardGameCounting(demonstrating: 6)
    var random = LessonRandom()
    var seen: [Int: (String, Int)] = [:]
    for _ in 0..<90 {
      counting.nextRound(using: &random)
      if let previous = seen[counting.target] {
        #expect(previous.0 != counting.word)
        #expect(previous.1 != counting.arrangement)
      }
      seen[counting.target] = (counting.word, counting.arrangement)
      counting.record(independent: true)
      counting = try JSONDecoder().decode(
        KeyboardGameCounting.self, from: JSONEncoder().encode(counting))
      #expect(counting.isValid)
    }
    #expect(seen.count == 10)
  }

  @Test func expandsAfterIndependentAnswersForEveryDigit() {
    var counting = KeyboardGameCounting(demonstrating: 9)
    var random = LessonRandom()
    var successes: [Int: Int] = [:]
    var seen: Set<Int> = []
    for _ in 0..<200 {
      counting.nextRound(using: &random)
      let target = counting.target
      if target > 3 { #expect((1...3).allSatisfy { successes[$0, default: 0] >= 2 }) }
      if target == 0 || target > 5 {
        #expect((1...5).allSatisfy { successes[$0, default: 0] >= 2 })
      }
      counting.record(independent: true)
      counting.record(independent: true)
      successes[target, default: 0] += 1
      seen.insert(target)
      if seen.count == 10 { break }
    }
    #expect(seen == Set(0...9))
  }

  @Test func demosAndAssistedAnswersDoNotEarnIndependentCredit() {
    var counting = KeyboardGameCounting(demonstrating: 1)
    var random = LessonRandom()
    for digit in 1...9 {
      counting.demonstrate(digit)
      counting.counted = digit
      #expect(counting.isValid)
      counting.record(independent: true)
    }
    for round in 0..<30 {
      counting.nextRound(using: &random)
      #expect((1...3).contains(counting.target))
      #expect(counting.counted == 0)
      #expect(!counting.helped)
      #expect(counting.misses == 0)
      switch round % 3 {
      case 0:
        counting.helped = true
        counting.counted = counting.target
        counting.record(independent: true)
      case 1:
        counting.misses = 1
        counting.record(independent: true)
      default:
        counting.record(independent: false)
      }
    }
  }

  @Test func assistedDigitsStayAvailableAndGetMoreReview() {
    var counting = KeyboardGameCounting(demonstrating: 1)
    var random = LessonRandom()
    var successes: [Int: Int] = [:]
    for _ in 0..<150 {
      counting.nextRound(using: &random)
      counting.record(independent: true)
      successes[counting.target, default: 0] += 1
      if (0...9).allSatisfy({ successes[$0, default: 0] >= 2 }) { break }
    }
    #expect((0...9).allSatisfy { successes[$0, default: 0] >= 2 })

    counting.nextRound(using: &random)
    var assisted = counting
    let reviewed = counting.target
    assisted.record(independent: false)
    var reviewRandom = random
    var regularHits = 0
    var reviewHits = 0
    for _ in 0..<300 {
      counting.nextRound(using: &random)
      if counting.target == reviewed { regularHits += 1 }
      assisted.nextRound(using: &reviewRandom)
      if assisted.target == reviewed { reviewHits += 1 }
    }
    #expect(reviewHits > regularHits)
    #expect(assisted.isValid)
  }

  @Test func demonstrationResetsOnlyTheRound() throws {
    var counting = KeyboardGameCounting(demonstrating: 7)
    var random = LessonRandom()
    for _ in 0..<150 {
      counting.nextRound(using: &random)
      counting.record(independent: true)
      if counting.target > 5 { break }
    }
    #expect(counting.target > 5)

    counting.helped = true
    counting.counted = counting.target
    counting.misses = 2
    counting.demonstrate(0)
    #expect(counting.demonstration)
    #expect(counting.target == 0)
    #expect(counting.counted == 0)
    #expect(!counting.helped)
    #expect(counting.misses == 0)

    let restored = try JSONDecoder().decode(
      KeyboardGameCounting.self, from: JSONEncoder().encode(counting))
    #expect(restored == counting)
    #expect(restored.isValid)
    var resumed = restored
    var expanded = false
    for _ in 0..<40 {
      resumed.nextRound(using: &random)
      if resumed.target > 5 {
        expanded = true
        break
      }
    }
    #expect(expanded)
  }

  @Test func restoreRejectsBadRoundAndHistoryFields() throws {
    let valid = KeyboardGameCounting(demonstrating: 2)
    let data = try JSONEncoder().encode(valid)
    let fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    let malformed: [(String, Any)] = [
      ("target", -1), ("target", 10), ("word", "MISSING"), ("arrangement", 3),
      ("counted", -1), ("counted", 3), ("misses", -1), ("misses", 3),
      ("recorded", true), ("skills", []),
      (
        "skills",
        Array(repeating: ["independentAnswers": Int.max, "needsReview": false], count: 10)
      ),
    ]
    for (name, value) in malformed {
      var damaged = fields
      damaged[name] = value
      let restored = try JSONDecoder().decode(
        KeyboardGameCounting.self, from: JSONSerialization.data(withJSONObject: damaged))
      #expect(!restored.isValid, "unexpectedly accepted changed field \(name)")
    }

    var quiz = KeyboardGameCounting(demonstrating: 8)
    quiz.demonstration = false
    #expect(!quiz.isValid)
  }
}
