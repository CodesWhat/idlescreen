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
  case letters(ready: Int, total: Int)
  case quantities(ready: Int, total: Int)
  case streak(Int)

  var summary: String {
    switch self {
    case .freePlay:
      "Free Play lets kids explore."
    case .letters(let ready, let total):
      "\(ready) of \(total) letters ready. Each needs \(KeyboardGameLevel.itemGoal) first-try answers in a row without help."
    case .quantities(let ready, let total):
      "\(ready) of \(total) quantities ready. Each needs \(KeyboardGameLevel.itemGoal) first-try answers in a row without help."
    case .streak(let consecutive):
      "\(consecutive) of \(KeyboardGameLevel.streakGoal) questions right in a row on the first try without help."
    }
  }

  func suggestedLevel(after level: KeyboardGameLevel) -> KeyboardGameLevel? {
    switch self {
    case .freePlay:
      return .firstLetters
    case .letters(let ready, let total), .quantities(let ready, let total):
      guard ready == total else { return nil }
    case .streak(let consecutive):
      guard consecutive == KeyboardGameLevel.streakGoal else { return nil }
    }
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

  var picturePractice: KeyboardGamePicture.Practice {
    func ready(_ activity: KeyboardGameLevel) -> Set<String> {
      let progress = loadProgress(for: activity)
      guard progress.stage == .findLetter, let letters = progress.letters else { return [] }
      let known = activity == .lowercase ? letters.lowercase : letters.capital
      return letters.readyLetters.intersection(known).subtracting(letters.review)
    }
    let first = ready(.firstLetters).intersection(KeyboardGamePicture.groups[0])
    return .init(capitals: first.union(ready(.capitals)), lowercase: ready(.lowercase))
  }

  func loadProgress() -> KeyboardGameProgress {
    loadProgress(for: level)
  }

  private func loadProgress(for level: KeyboardGameLevel) -> KeyboardGameProgress {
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
      .lowercase, .firstSounds, .similarWords, .countThree, .countFive, .countNine:
      return .init()
    default:
      return KeyboardGameLesson.restoredProgress(legacy)
    }
  }

  func saveProgress(_ progress: KeyboardGameProgress) {
    objectWillChange.send()
    defaults?.set(try? JSONEncoder().encode(progress), forKey: key(Self.progressKey, for: level))
  }

  var practiceProgress: KeyboardGamePracticeProgress {
    if level == .freePlay { return .freePlay }
    if let band = level.band {
      let ready =
        if let round = numbers?.round, !round.demonstration, round.band == band {
          round.readyDigits.count
        } else {
          0
        }
      return .quantities(ready: ready, total: band.digits.count)
    }

    let progress = loadProgress()
    if level.stage == .findLetter {
      let targets =
        level.usesStarterLetters ? KeyboardGamePicture.groups[0] : KeyboardGamePicture.alphabet
      let ready = progress.letters?.readyLetters.intersection(targets).count ?? 0
      return .letters(ready: ready, total: targets.count)
    }
    guard progress.stage == level.stage else { return .streak(0) }
    return .streak(progress.streak ?? 0)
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
    for base in [Self.progressKey, Self.numbersKey] {
      defaults?.removeObject(forKey: base)
      for choice in KeyboardGameLevel.allCases {
        defaults?.removeObject(forKey: key(base, for: choice))
      }
    }
  }
}
