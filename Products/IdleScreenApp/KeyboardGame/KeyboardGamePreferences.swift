import Combine
import Foundation

enum KeyboardGameLayoutChoice: String, CaseIterable {
  case automatic, macBook, compact

  func resolve(detect: () -> KeyboardGameLayout) -> KeyboardGameLayout {
    switch self {
    case .automatic: detect()
    case .macBook: .macBook
    case .compact: .compact
    }
  }
}

enum KeyboardGameDelay: Int, CaseIterable {
  case five = 5
  case ten = 10
  case fifteen = 15
  case twenty = 20

  var seconds: TimeInterval { Double(rawValue * 60) }

  func screenSaverStartsFirst(after seconds: Int?) -> Bool {
    guard let seconds, seconds > 0 else { return false }
    return self.seconds >= Double(seconds)
  }
}

struct KeyboardGameIdleState {
  var enabled: Bool
  var idleSeconds: TimeInterval
  var delay: KeyboardGameDelay
  var screenLocked: Bool
  var sessionActive: Bool
  var displaySleepPrevented: Bool
  var gameOpen: Bool
  var inputSinceClose: Bool
  var setupOrFilePanelOpen: Bool

  var shouldStart: Bool {
    enabled && idleSeconds.isFinite && idleSeconds >= delay.seconds && !screenLocked
      && sessionActive
      && !displaySleepPrevented && !gameOpen && inputSinceClose && !setupOrFilePanelOpen
  }

  static func hasInputSinceClose(
    now: TimeInterval, idleSeconds: TimeInterval, closedAt: TimeInterval?
  )
    -> Bool
  {
    guard let closedAt else { return true }
    return idleSeconds.isFinite && idleSeconds >= 0 && now - idleSeconds > closedAt
  }
}

enum KeyboardGamePracticeProgress: Equatable {
  case freePlay
  case letters(recognized: Int, total: Int)
  case counting(independent: Int, required: Int)
  case firstTries(correct: Int, scored: Int, earned: Bool)

  private static let window = 10
  private static let firstTryGoal = 8

  var summary: String {
    switch self {
    case .freePlay:
      "Free Play lets kids explore."
    case .letters(let recognized, let total):
      "\(recognized) of \(total) letters found without help."
    case .counting(let independent, let required):
      "\(independent) of \(required) answers without help. Count each number twice."
    case .firstTries(_, _, true):
      "First-try goal reached."
    case .firstTries(_, 0, false):
      "Aim for \(Self.firstTryGoal) out of \(Self.window) rounds on the first try."
    case .firstTries(let correct, let scored, false):
      "\(correct) out of \(scored) right on the first try. Aim for \(Self.firstTryGoal) out of \(Self.window)."
    }
  }

  private var isReady: Bool {
    switch self {
    case .freePlay: true
    case .letters(let recognized, let total): recognized == total
    case .counting(let independent, let required): independent == required
    case .firstTries(_, _, let earned): earned
    }
  }

  static func reachedFirstTryGoal(correct: Int, scored: Int) -> Bool {
    scored == window && correct >= firstTryGoal
  }

  func suggestedLevel(after level: KeyboardGameLevel) -> KeyboardGameLevel? {
    guard isReady else { return nil }
    return KeyboardGameLevel.allCases.drop(while: { $0 != level }).dropFirst().first
  }
}

@MainActor
final class KeyboardGamePreferences: ObservableObject {
  private let defaults: UserDefaults?
  private let onChange: () -> Void
  private static let levelKey = "keyboardGame.level"
  @Published var level: KeyboardGameLevel {
    didSet { defaults?.set(level.rawValue, forKey: Self.levelKey) }
  }

  private static let numbersKey = "keyboardGame.numbers"
  private static let earnedKey = "keyboardGame.earned"
  static let progressKey = "keyboardGame.progress"
  private static let enabledKey = "keyboardGame.enabled"
  private static let layoutKey = "keyboardGame.layout"
  private static let delayKey = "keyboardGame.delay"

  @Published private(set) var screenSaverSeconds: Int?
  @Published private(set) var hasAccessibilityAccess = false

  @Published var enabled: Bool {
    didSet {
      defaults?.set(enabled, forKey: Self.enabledKey)
      onChange()
    }
  }

  @Published var layout: KeyboardGameLayoutChoice {
    didSet { defaults?.set(layout.rawValue, forKey: Self.layoutKey) }
  }

  @Published var delay: KeyboardGameDelay {
    didSet { defaults?.set(delay.rawValue, forKey: Self.delayKey) }
  }

  init(defaults: UserDefaults? = nil, onChange: @escaping () -> Void = {}) {
    self.defaults = defaults
    self.onChange = onChange
    level = KeyboardGameLevel(rawValue: defaults?.string(forKey: Self.levelKey) ?? "") ?? .freePlay
    layout =
      KeyboardGameLayoutChoice(rawValue: defaults?.string(forKey: Self.layoutKey) ?? "")
      ?? .automatic
    enabled = defaults?.bool(forKey: Self.enabledKey) ?? false
    delay = KeyboardGameDelay(rawValue: defaults?.integer(forKey: Self.delayKey) ?? 0) ?? .ten
  }

  func refreshSystemState(screenSaverDelay: () -> Int?, accessibilityAccess: () -> Bool) {
    screenSaverSeconds = screenSaverDelay()
    hasAccessibilityAccess = accessibilityAccess()
  }

  private func key(_ base: String, for level: KeyboardGameLevel) -> String {
    "\(base).\(level.rawValue)"
  }

  func loadProgress() -> KeyboardGameProgress {
    if let data = defaults?.data(forKey: key(Self.progressKey, for: level)) {
      guard let progress = try? JSONDecoder().decode(KeyboardGameProgress.self, from: data)
      else { return .init() }
      return KeyboardGameLesson.restoredProgress(progress)
    }
    guard let data = defaults?.data(forKey: Self.progressKey),
      let legacy = try? JSONDecoder().decode(KeyboardGameProgress.self, from: data),
      legacy.stage == level.stage
    else { return .init() }

    switch level {
    case .firstLetters where legacy.letterGroup != 0,
      .capitals where legacy.letterGroup != KeyboardGamePicture.groups.count - 1,
      .lowercase, .similarWords, .countThree, .countFive, .countNine:
      return .init()
    default:
      return KeyboardGameLesson.restoredProgress(legacy)
    }
  }

  func saveProgress(_ progress: KeyboardGameProgress) {
    objectWillChange.send()
    defaults?.set(try? JSONEncoder().encode(progress), forKey: key(Self.progressKey, for: level))
    switch level.stage {
    case .spellWord, .matchWord, .readAndDo:
      let earned = key(Self.earnedKey, for: level)
      let history = progress.firstTryHistory
      guard defaults?.bool(forKey: earned) == false, progress.stage == level.stage,
        KeyboardGamePracticeProgress.reachedFirstTryGoal(
          correct: history.count(where: { $0 }), scored: history.count),
        progress.isValid
      else { return }
      defaults?.set(true, forKey: earned)
    case .explore, .findLetter:
      break
    }
  }

  var practiceProgress: KeyboardGamePracticeProgress {
    if level == .freePlay { return .freePlay }
    if let band = level.band {
      let independent =
        if let round = numbers?.round, round.band == band { round.independentAnswerCount } else {
          0
        }
      return .counting(independent: independent, required: band.requiredIndependentAnswers)
    }

    let progress = loadProgress()
    switch level {
    case .firstLetters, .capitals, .lowercase:
      let targets =
        level == .firstLetters ? KeyboardGamePicture.groups[0] : KeyboardGamePicture.alphabet
      let known = level == .lowercase ? progress.letters?.lowercase : progress.letters?.capital
      let recognized = targets.count { known?.contains($0) == true }
      return .letters(recognized: recognized, total: targets.count)
    default:
      let history = progress.stage == level.stage ? progress.firstTryHistory : []
      let correct = history.count(where: { $0 })
      let earned = defaults?.bool(forKey: key(Self.earnedKey, for: level))
      return .firstTries(
        correct: correct, scored: history.count,
        earned: earned == true
          || KeyboardGamePracticeProgress.reachedFirstTryGoal(
            correct: correct, scored: history.count)
      )
    }
  }

  var numbers: KeyboardGameNumberPlay? {
    get {
      guard let data = defaults?.data(forKey: key(Self.numbersKey, for: level)),
        let saved = try? JSONDecoder().decode(KeyboardGameNumberPlay.self, from: data),
        saved.round.isValid
      else { return nil }
      return saved
    }
    set {
      objectWillChange.send()
      guard let newValue else {
        defaults?.removeObject(forKey: key(Self.numbersKey, for: level))
        return
      }
      defaults?.set(try? JSONEncoder().encode(newValue), forKey: key(Self.numbersKey, for: level))
    }
  }

  func startOver() {
    objectWillChange.send()
    for base in [Self.progressKey, Self.numbersKey, Self.earnedKey] {
      defaults?.removeObject(forKey: base)
      for choice in KeyboardGameLevel.allCases {
        defaults?.removeObject(forKey: key(base, for: choice))
      }
    }
  }
}
