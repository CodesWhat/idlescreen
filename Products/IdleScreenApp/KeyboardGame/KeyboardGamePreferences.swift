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

@MainActor
final class KeyboardGamePreferences: ObservableObject {
  private let defaults: UserDefaults?
  private let onChange: () -> Void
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

  func loadProgress() -> KeyboardGameProgress {
    guard let data = defaults?.data(forKey: Self.progressKey),
      let progress = try? JSONDecoder().decode(KeyboardGameProgress.self, from: data)
    else { return .init() }
    return KeyboardGameLesson.restoredProgress(progress)
  }

  func saveProgress(_ progress: KeyboardGameProgress) {
    defaults?.set(try? JSONEncoder().encode(progress), forKey: Self.progressKey)
  }

  var numbers: KeyboardGameNumberPlay? {
    get {
      guard let data = defaults?.data(forKey: Self.numbersKey),
        let saved = try? JSONDecoder().decode(KeyboardGameNumberPlay.self, from: data),
        saved.round.isValid
      else { return nil }
      return saved
    }
    set {
      guard let newValue else {
        defaults?.removeObject(forKey: Self.numbersKey)
        return
      }
      defaults?.set(try? JSONEncoder().encode(newValue), forKey: Self.numbersKey)
    }
  }

  func startOver() {
    numbers = nil
    defaults?.removeObject(forKey: Self.progressKey)
  }
}
