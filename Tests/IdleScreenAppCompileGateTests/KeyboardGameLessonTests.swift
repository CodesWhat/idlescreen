import Foundation
import Testing

@Suite("Keyboard game lessons")
struct KeyboardGameLessonTests {
  @Test func explorationStaysInFreePlayAfterEveryLetter() {
    var random = LessonRandom()
    var lesson = KeyboardGameLesson()
    let firstB = lesson.press(.letter("B"), using: &random)
    #expect(firstB == .changed(speech: ["B is for ball!"]))
    for _ in 0..<11 { _ = lesson.press(.letter("B"), using: &random) }
    let space = lesson.press(.space, using: &random)
    #expect(space == .ignored)
    let repeatedA = lesson.press(.letter("A"), isRepeat: true, using: &random)
    #expect(repeatedA == .ignored)
    #expect(lesson.pressCount == 12)

    for letter in KeyboardGamePicture.alphabet {
      _ = lesson.press(.letter(letter), using: &random)
      #expect(lesson.progress.stage == .explore)
      #expect(lesson.progress.question == .explore(letter))
    }
    #expect(lesson.progress.letterGroup == 0)
    #expect(lesson.progress.firstTryHistory.isEmpty)
    #expect(lesson.progress.streak == nil)
  }

  @Test func everyApprovedPictureMatchesItsSpokenIntroductionAndSurvivesReload() throws {
    let all = Set(KeyboardGamePicture.alphabet)
    let practice = KeyboardGamePicture.Practice(capitals: all, lowercase: all)
    var random = LessonRandom()
    var lesson = KeyboardGameLesson(picturePractice: practice)
    #expect(lesson.explorationPicture == nil)
    for letter in KeyboardGamePicture.alphabet {
      let examples = try #require(KeyboardGamePicture.examples[letter])
      for expected in examples + Array(examples.prefix(1)) {
        let feedback = lesson.press(.letter(letter), using: &random)
        #expect(feedback == .changed(speech: [expected.introduction(for: letter)]))
        let data = try JSONEncoder().encode(lesson.progress)
        let saved = try JSONDecoder().decode(KeyboardGameProgress.self, from: data)
        lesson = KeyboardGameLesson(
          progress: KeyboardGameLesson.restoredProgress(saved), picturePractice: practice)
        #expect(lesson.explorationPicture == expected)
      }
    }
  }

  @Test func bicycleKeepsTheSavedBikePositionAndOtherLetters() {
    let saved = KeyboardGameProgress(
      exploredLetters: ["B", "Q"], question: .explore("B"),
      exampleWords: ["B": "BIKE", "Q": "QUAD BIKE"])
    var expected = saved
    expected.exampleWords?["B"] = "BICYCLE"
    let restored = KeyboardGameLesson.restoredProgress(saved)
    #expect(restored == expected)
    #expect(KeyboardGameLesson.restoredProgress(restored) == restored)
    var lesson = KeyboardGameLesson(
      progress: restored, picturePractice: .init(capitals: ["B"], lowercase: ["B"]))
    #expect(lesson.explorationPicture?.introduction(for: "B") == "B is for bicycle!")
    var random = LessonRandom()
    #expect(lesson.press(.letter("B"), using: &random) == .changed(speech: ["B is for balloon!"]))
  }

  @Test func olderCyclesRestoreByWordAndSkipRetiredPictures() {
    let saved = KeyboardGameProgress(
      exploredLetters: ["B", "S", "X"], question: .explore("X"),
      exampleIndices: ["B": 2, "S": 3, "X": 5])
    let restored = KeyboardGameLesson.restoredProgress(saved)
    #expect(restored.exampleIndices == nil)
    #expect(restored.exampleWords == ["B": "BAT", "S": "SUB", "X": "XYLOPHONE"])
    #expect(KeyboardGameLesson.restoredProgress(restored) == restored)
    #expect(KeyboardGameLesson(progress: restored).explorationPicture?.word == "XYLOPHONE")
    var invalid = saved
    invalid.exampleIndices?["B"] = Int.max
    #expect(KeyboardGameLesson.restoredProgress(invalid) == .init())
    invalid = restored
    invalid.exampleWords?["X"] = "FOX"
    #expect(KeyboardGameLesson.restoredProgress(invalid) == .init())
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

  @Test func highAndLowFirstTryAccuracyKeepTheCurrentGroupAndStage() {
    let histories = [
      Array(repeating: true, count: 7) + [false, false],
      [true, true] + Array(repeating: false, count: 7),
    ]
    let rounds: [(KeyboardGameQuestion, Int)] = [
      (.findLetter("S"), 0),
      (.findLetter("M"), 1),
      (.findLetter("E"), 2),
      (.findLetter("J"), 3),
      (.spellWord("CAT"), 3),
      (.matchWord("CAT", choices: ["CAT", "DOG", "PIG"]), 3),
      (.readAndDo(.space, picture: "CAT"), 3),
    ]
    var random = LessonRandom()
    for history in histories {
      for (question, group) in rounds {
        var lesson = lesson(for: question, group: group, firstTryHistory: history)
        complete(question, in: &lesson, using: &random)
        #expect(lesson.progress.stage == question.stage)
        #expect(lesson.progress.letterGroup == group)
        #expect(lesson.progress.firstTryHistory == history + [true])
      }
    }
  }

  @Test func firstTryHistoryUsesOnlyTheMostRecentTenCompletedRounds() throws {
    let middle = [false, false, true, true, true, true, true, true, true, false]
    var random = LessonRandom()
    var lesson = lesson(for: .findLetter("S"), group: 0, firstTryHistory: middle)
    _ = lesson.press(.letter("D"), using: &random)
    #expect(lesson.progress.firstTryHistory == middle)
    _ = lesson.press(.letter("S"), using: &random)
    #expect(lesson.progress.firstTryHistory == Array(middle.dropFirst()) + [false])
    #expect(lesson.progress.letterGroup == 0)
    let next = try #require(lesson.progress.question)
    complete(next, in: &lesson, using: &random)
    #expect(lesson.progress.letterGroup == 0)
    #expect(lesson.progress.firstTryHistory == Array(middle.dropFirst(2)) + [false, true])
  }

  @Test(arguments: [
    KeyboardGameQuestion.spellWord("CAT"), .readAndDo(.word("CAT"), picture: "DOG"),
  ])
  func wholeWordAddsOnlyOneToTheStreak(question: KeyboardGameQuestion) throws {
    var random = LessonRandom()
    let goal = KeyboardGameLevel.streakGoal
    var lesson = lesson(for: question, streak: goal - 1)
    _ = lesson.press(.letter("C"), using: &random)
    _ = lesson.press(.letter("A"), using: &random)
    #expect(lesson.progress.typedCount == 2)
    #expect(lesson.progress.streak == goal - 1)
    _ = lesson.press(.letter("T"), using: &random)
    #expect(lesson.progress.streak == goal)
    #expect(lesson.progress.isValid)
    let next = try #require(lesson.progress.question)
    complete(next, in: &lesson, using: &random)
    #expect(lesson.progress.streak == goal)
    #expect(lesson.progress.stage == question.stage)
  }

  @Test func aMissOrHelpImmediatelyResetsTheStreakAndTheRoundCannotAddToIt() throws {
    var random = LessonRandom()
    let question = KeyboardGameQuestion.matchWord("CAT", choices: ["DOG", "CAT", "PIG"])
    var lesson = lesson(for: question, streak: KeyboardGameLevel.streakGoal - 1)
    _ = lesson.press(.space, using: &random)
    #expect(lesson.progress.streak == KeyboardGameLevel.streakGoal - 1)
    _ = lesson.press(.number(1), using: &random)
    #expect(lesson.progress.streak == 0)
    _ = lesson.press(.number(2), using: &random)
    #expect(lesson.progress.streak == 0)
    complete(try #require(lesson.progress.question), in: &lesson, using: &random)
    #expect(lesson.progress.streak == 1)
    let assisted = lesson.markAssisted()
    #expect(assisted)
    #expect(lesson.progress.streak == 0)
    complete(try #require(lesson.progress.question), in: &lesson, using: &random)
    #expect(lesson.progress.streak == 0)
    complete(try #require(lesson.progress.question), in: &lesson, using: &random)
    #expect(lesson.progress.streak == 1)
  }

  @Test func lessonStreakRestoresAndAcceptsLegacySavesWithoutIt() throws {
    let original = lesson(for: .spellWord("CAT")).progress
    let legacy = try JSONDecoder().decode(
      KeyboardGameProgress.self, from: JSONEncoder().encode(original))
    #expect(legacy.isValid && legacy.streak == nil)

    var progress = original
    progress.streak = KeyboardGameLevel.streakGoal - 1
    let restored = try JSONDecoder().decode(
      KeyboardGameProgress.self, from: JSONEncoder().encode(progress))
    #expect(restored.isValid && restored.streak == KeyboardGameLevel.streakGoal - 1)
    for invalid in [-1, KeyboardGameLevel.streakGoal + 1, Int.max] {
      progress.streak = invalid
      #expect(!progress.isValid)
    }
  }

  @Test func onlyTheLetterThatWasMissedOrHelpedLosesReadiness() throws {
    var letters = KeyboardGameLetters(capital: ["S", "A"])
    let legacy = try JSONDecoder().decode(
      KeyboardGameLetters.self, from: JSONEncoder().encode(letters))
    #expect(legacy.readyLetters.isEmpty)
    for _ in 1..<KeyboardGameLevel.itemGoal {
      letters.recognize("S", lowercaseForm: false)
      letters.recognize("A", lowercaseForm: false)
    }
    #expect(letters.readyLetters.isEmpty)
    letters.recognize("S", lowercaseForm: false)
    letters.recognize("A", lowercaseForm: false)
    #expect(letters.readyLetters == ["S", "A"])

    var random = LessonRandom()
    var first = KeyboardGameLesson(
      progress: .init(stage: .findLetter, question: .findLetter("S"), letters: letters),
      level: .firstLetters)
    _ = first.press(.letter("A"), using: &random)
    #expect(first.progress.letters?.readyLetters == ["A"])
    #expect(first.progress.letters?.review == ["S"])
    _ = first.press(.letter("S"), using: &random)
    #expect(first.progress.letters?.readyLetters == ["A"])
    #expect(first.progress.question != .findLetter("S"))
    #expect(first.progress.question != .findLetter("A"))

    let saved = try JSONDecoder().decode(
      KeyboardGameProgress.self, from: JSONEncoder().encode(first.progress))
    #expect(saved.isValid && saved.letters?.readyLetters == ["A"])
    var second = KeyboardGameLesson(
      progress: .init(stage: .findLetter, question: .findLetter("A"), letters: saved.letters),
      level: .firstLetters)
    let assisted = second.markAssisted()
    #expect(assisted && second.progress.letters?.readyLetters.isEmpty == true)
    #expect(second.progress.letters?.review == ["A", "S"])
  }

  @Test func missedLetterReturnsAfterAnotherQuestionUntilAnsweredIndependently() throws {
    var random = LessonRandom()
    var lesson = lesson(for: .findLetter("S"), group: 0)
    _ = lesson.press(.letter("A"), using: &random)
    _ = lesson.press(.letter("S"), using: &random)
    let data = try JSONEncoder().encode(lesson.progress)
    lesson = KeyboardGameLesson(
      progress: try JSONDecoder().decode(KeyboardGameProgress.self, from: data),
      level: .firstLetters)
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

  @Test(arguments: [KeyboardGameLevel.firstLetters, .capitals, .lowercase])
  func selectedLetterLevelCoversItsWholeAlphabet(level: KeyboardGameLevel) {
    var random = LessonRandom()
    var lesson = KeyboardGameLesson(level: level)
    lesson.startSelectedLevel(using: &random)
    let expected = Set(
      level == .firstLetters ? KeyboardGamePicture.groups[0] : KeyboardGamePicture.alphabet)
    let group = level == .firstLetters ? 0 : KeyboardGamePicture.groups.count - 1
    var seen = Set<String>()
    for _ in 0..<expected.count * 2 {
      guard case .findLetter(let letter) = lesson.progress.question else {
        Issue.record("Expected a letter question")
        return
      }
      seen.insert(letter)
      _ = lesson.press(.letter(letter), using: &random)
      #expect(lesson.progress.stage == .findLetter)
      #expect(lesson.progress.letterGroup == group)
    }
    #expect(seen == expected)
    #expect(lesson.progress.letters?.capital == (level == .lowercase ? [] : expected))
    #expect(lesson.progress.letters?.lowercase == (level == .lowercase ? expected : []))
  }

  @Test func picturesCoverTheAlphabetAndAllWords() {
    let alphabet = Set(KeyboardGamePicture.alphabet)
    let letterPictures = KeyboardGamePicture.letterPictures
    let examples = KeyboardGamePicture.examples
    let words = KeyboardGamePicture.words
    #expect(
      KeyboardGamePicture.groups.map { $0.joined() } == ["SATPIN", "MDGOCK", "EURHBFL", "JVWXYZQ"])
    #expect(Set(letterPictures.keys) == alphabet)
    #expect(Set(examples.keys) == alphabet)
    #expect(words.count == 40)
    #expect(Set(words.map(\.word)).count == words.count)
    for entry in examples.values.flatMap({ $0 }) + words {
      #expect(!entry.word.isEmpty)
      #expect(entry.url != nil)
    }
    #expect(examples.values.flatMap { $0 }.count == 254)
    for (letter, pictures) in examples {
      #expect(pictures.count >= 8)
      #expect(Set(pictures.map(\.word)).count == pictures.count)
      #expect(pictures.first == letterPictures[letter])
      #expect(pictures.allSatisfy { $0.word.hasPrefix(letter) })
    }
    #expect(words.allSatisfy { $0.word.count == 3 })
  }

  @Test func freePlayAloneAlwaysStaysWithFamiliarPictures() throws {
    for layout in KeyboardGameLayout.allCases {
      let letters = KeyboardGameKeyboard.keys(for: layout).compactMap { key -> String? in
        guard case .letter(let letter) = key.input else { return nil }
        return letter
      }
      #expect(Set(letters) == Set(KeyboardGamePicture.alphabet))
      var lesson = KeyboardGameLesson()
      var random = LessonRandom()
      for letter in letters {
        var seen: Set<String> = []
        for _ in 0..<100 {
          _ = lesson.press(.letter(letter), using: &random)
          let picture = try #require(lesson.explorationPicture)
          #expect(picture.word.hasPrefix(letter))
          seen.insert(picture.word)
        }
        #expect(seen.count == (letter == "X" ? 2 : 3))
        if letter == "X" { #expect(seen == ["X-RAY", "XYLOPHONE"]) }
        if letter == "A" { #expect(seen == ["APPLE", "ANT", "AIRPLANE"]) }
      }
      #expect(lesson.progress.letters == nil)
      #expect(lesson.level == .freePlay)
    }
  }

  @MainActor
  @Test func independentPracticeBroadensOnlyTheRecognizedLetter() throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let preferences = KeyboardGamePreferences(defaults: defaults)
    var random = LessonRandom()
    func practice(_ level: KeyboardGameLevel, assisted: Bool = false) {
      preferences.level = level
      var lesson = KeyboardGameLesson(
        progress: .init(
          stage: .findLetter, letterGroup: level == .firstLetters ? 0 : 3,
          question: .findLetter("A"), letters: preferences.loadProgress().letters),
        level: level)
      if assisted { _ = lesson.markAssisted() }
      _ = lesson.press(.letter("A"), using: &random)
      preferences.saveProgress(lesson.progress)
    }
    practice(.firstLetters, assisted: true)
    for _ in 0..<2 { practice(.firstLetters) }
    #expect(preferences.picturePractice.pictures(for: "A").count == 3)
    practice(.firstLetters)
    #expect(preferences.picturePractice.pictures(for: "A").count == 6)
    #expect(preferences.picturePractice.pictures(for: "B").count == 3)
    for _ in 0..<3 { practice(.lowercase) }
    #expect(preferences.level == .lowercase)
    #expect(preferences.picturePractice.pictures(for: "A").count == 8)
    preferences.level = .freePlay
    let game = KeyboardGamePlay(preferences: preferences, speech: SilentKeyboardGameSpeech())
    defer { game.close() }
    for _ in 0..<8 { game.press(.letter("A")) }
    #expect(game.display.explorationPicture?.word == "ARMADILLO")
    practice(.lowercase, assisted: true)
    #expect(preferences.picturePractice.pictures(for: "A").count == 6)
    preferences.startOver()
    #expect(preferences.picturePractice.pictures(for: "A").count == 3)
  }

  @Test func sameInitialChoicesDependOnTheSelectedLevel() {
    var random = LessonRandom()
    let levels: [(KeyboardGameLevel, Int)] = [(.matchWords, 1), (.similarWords, 2)]
    for (level, initialCount) in levels {
      var lesson = KeyboardGameLesson(level: level)
      lesson.startSelectedLevel(using: &random)
      for _ in 0..<40 {
        guard case .matchWord(let word, _) = lesson.progress.question,
          let current = lesson.progress.question
        else {
          Issue.record("Expected a picture match")
          return
        }
        complete(current, in: &lesson, using: &random)
        guard case .matchWord(let target, let choices) = lesson.progress.question else {
          Issue.record("Expected another picture match")
          return
        }
        #expect(target != word && lesson.progress.isValid)
        #expect(choices.filter { $0.first == target.first }.count == initialCount)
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
    }
  }

  private func lesson(
    for question: KeyboardGameQuestion, group: Int = 3, firstTryHistory: [Bool] = [],
    streak: Int? = nil
  ) -> KeyboardGameLesson {
    let known = Set(KeyboardGamePicture.groups[group])
    let reviewed = KeyboardGameLetters(capital: known, lowercase: known)
    let level: KeyboardGameLevel =
      switch question.stage {
      case .explore: .freePlay
      case .findLetter: group == 0 ? .firstLetters : .capitals
      case .spellWord: .spellWords
      case .matchWord: .matchWords
      case .readAndDo: .instructions
      }
    return KeyboardGameLesson(
      progress: .init(
        stage: question.stage, letterGroup: group, firstTryHistory: firstTryHistory,
        question: question, letters: firstTryHistory.isEmpty ? nil : reviewed, streak: streak),
      level: level)
  }

  private func complete(
    _ question: KeyboardGameQuestion, in lesson: inout KeyboardGameLesson,
    using random: inout LessonRandom
  ) {
    let keys: [KeyboardGameKey]
    switch question {
    case .firstSound(let word): keys = [.letter(String(word.prefix(1)))]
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
    var counting = KeyboardGameCounting(demonstrating: 6, band: .all)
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

  @Test func countingAnswersKeepTheSelectedBand() {
    let choices = [
      (KeyboardGameCounting(demonstrating: 9, band: .small), Set(1...3)),
      (KeyboardGameCounting(demonstrating: 9, band: .medium), Set(1...5)),
      (KeyboardGameCounting(demonstrating: 9, band: .all), Set(0...9)),
    ]
    for (startingCount, expected) in choices {
      var random = LessonRandom()
      var counting = startingCount
      for independent in [true, false] {
        var seen: Set<Int> = []
        for _ in 0..<200 {
          counting.nextRound(using: &random)
          #expect(counting.isValid)
          #expect(expected.contains(counting.target))
          counting.record(independent: independent)
          let recorded = counting
          counting.record(independent: independent)
          #expect(counting == recorded)
          #expect(counting.band == startingCount.band)
          seen.insert(counting.target)
        }
        #expect(seen == expected)
      }
    }
  }

  @Test func demosAndAssistedAnswersDoNotEarnIndependentCredit() throws {
    var counting = KeyboardGameCounting(demonstrating: 1)
    var random = LessonRandom()
    for digit in 1...9 {
      counting.demonstrate(digit)
      counting.counted = digit
      #expect(counting.isValid)
      counting.record(independent: true)
      #expect(counting.readyDigits.isEmpty)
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
      #expect(counting.readyDigits.isEmpty)
    }
    let skills = try savedSkills(in: counting)
    #expect(skills.count == 10)
    #expect(skills.allSatisfy { $0["firstTryStreak"] == nil })
  }

  @Test func onlyTheHelpedQuantityLosesReadinessAndNeedsThreeNewIndependentAnswers() throws {
    var counting = KeyboardGameCounting(demonstrating: 0, band: .small)
    var random = LessonRandom()
    let goal = KeyboardGameLevel.itemGoal
    var independentAnswers: [Int: Int] = [:]
    for _ in 0..<100 {
      counting.nextRound(using: &random)
      counting.record(independent: true)
      let recorded = counting
      counting.record(independent: true)
      #expect(counting == recorded)
      independentAnswers[counting.target, default: 0] += 1
      #expect(counting.readyDigits == Set(independentAnswers.filter { $0.value >= goal }.keys))
      if counting.readyDigits == [1, 2, 3] { break }
    }

    counting = try JSONDecoder().decode(
      KeyboardGameCounting.self, from: JSONEncoder().encode(counting))
    #expect(counting.isValid && counting.readyDigits == [1, 2, 3])
    let encoded = try JSONEncoder().encode(counting)
    var oldSave = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    var oldSkills = try #require(oldSave["skills"] as? [[String: Any]])
    for index in oldSkills.indices {
      oldSkills[index].removeValue(forKey: "firstTryStreak")
      oldSkills[index]["independentAnswers"] = 2
    }
    oldSave["skills"] = oldSkills
    let legacy = try JSONDecoder().decode(
      KeyboardGameCounting.self, from: JSONSerialization.data(withJSONObject: oldSave))
    #expect(legacy.isValid && legacy.readyDigits.isEmpty)
    #expect(legacy.word == counting.word && legacy.target == counting.target)

    counting.nextRound(using: &random)
    let helpedDigit = counting.target
    let untouched = Set(1...3).subtracting([helpedDigit])
    counting.markHelped()
    #expect(counting.readyDigits == untouched)
    counting.record(independent: true)
    #expect(counting.readyDigits == untouched)
    var retries = 0
    for _ in 0..<100 {
      counting.nextRound(using: &random)
      counting.record(independent: true)
      if counting.target == helpedDigit { retries += 1 }
      if retries == goal { break }
      #expect(counting.readyDigits == untouched)
    }
    #expect(retries == goal && counting.readyDigits == [1, 2, 3])
  }

  @Test func assistedDigitsStayAvailableAndGetMoreReview() {
    var counting = KeyboardGameCounting(demonstrating: 1, band: .all)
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
    var counting = KeyboardGameCounting(demonstrating: 7, band: .all)
    var random = LessonRandom()
    for _ in 0..<150 {
      counting.nextRound(using: &random)
      counting.record(independent: true)
      if counting.target > 5 { break }
    }
    #expect(counting.target > 5)

    let previousSkills = try savedSkills(in: counting)
    counting.helped = true
    counting.revealed = true
    counting.counted = counting.target
    counting.misses = 2
    counting.demonstrate(0)
    #expect(counting.demonstration)
    #expect(counting.target == 0)
    #expect(counting.counted == 0)
    #expect(!counting.helped)
    #expect(!counting.revealed)
    #expect(counting.misses == 0)
    #expect(counting.band == .all)
    let currentSkills = try savedSkills(in: counting)
    #expect(NSArray(array: currentSkills).isEqual(to: previousSkills))

    let restored = try JSONDecoder().decode(
      KeyboardGameCounting.self, from: JSONEncoder().encode(counting))
    #expect(restored == counting)
    #expect(restored.isValid)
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
      (
        "skills",
        Array(
          repeating: ["independentAnswers": 0, "needsReview": false, "firstTryStreak": Int.max],
          count: 10)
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

  private func savedSkills(in counting: KeyboardGameCounting) throws -> [[String: Any]] {
    let data = try JSONEncoder().encode(counting)
    let fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    return try #require(fields["skills"] as? [[String: Any]])
  }

}
