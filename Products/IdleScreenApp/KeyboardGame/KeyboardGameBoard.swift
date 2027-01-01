import Foundation

extension KeyboardGameDisplay {
  var reward: KeyboardGamePicture? {
    switch visibleQuestion {
    case .explore(let letter): explorationPicture ?? KeyboardGamePicture.letterPictures[letter]
    case .firstSound(let word): KeyboardGamePicture(word: word)
    case .findLetter(let letter),
      .readAndDo(.letter(let letter), _):
      KeyboardGamePicture.letterPictures[letter]
    case .spellWord(let word), .readAndDo(.word(let word), _), .readAndDo(_, let word):
      KeyboardGamePicture.wordsByName[word]
    default: nil
    }
  }

  var showingReadHint: KeyboardGameKey? { pressedHint ?? hint }

  var countingHint: KeyboardGameKey? {
    guard let counting, !celebrating else { return nil }
    if counting.demonstration { return showTap ? .space : nil }
    if revealKey || (counting.counted > 0 && counting.counted == counting.target) {
      return .number(counting.target)
    }
    return showTap ? .space : nil
  }
}

struct KeyboardGameTap: Equatable {
  static let count = 51
  static let duration = 1.7
  // The resting pose touches the key without depressing it.
  var index = 6
  var lift = 0.0
  var pressure = 0.0

  init() {}

  init(elapsed: TimeInterval) {
    let phase = elapsed.truncatingRemainder(dividingBy: Self.duration) / Self.duration
    index = Int((phase * Double(Self.count)).rounded()) % Self.count
    let time = Double(min(index, Self.count - index)) / Double(Self.count)
    let rise = min(1, max(0, (time - 0.105) / 0.395))
    let release = min(1, max(0, (time - 0.025) / 0.08))
    lift = (1 - cos(.pi * rise)) / 2
    pressure = (1 + cos(.pi * release)) / 2
  }
}

struct KeyboardGameHand {
  let x, y: Double
  let scale: Int
  let mirrored: Bool
}

struct KeyboardGameBoard: Equatable {
  let display: KeyboardGameDisplay
  let reduceMotion: Bool

  static let swing = Float.pi * 8 / 180
  static let turnDuration = 0.8

  struct Pose: Equatable {
    var angle: Float = 0
    var tap = KeyboardGameTap()
    var retry = 0
  }

  private var turning: Bool {
    if let counting = display.counting { return display.celebrating && counting.target > 0 }
    return display.celebrating
      || (display.visibleQuestion?.stage == .explore && display.pressEffect == .explore)
  }

  private var retrying: Bool {
    display.pressEffect == .retry && display.pressedKey == nil && !display.showTap
  }

  private var swinging: Bool {
    if display.counting != nil { return false }
    return switch display.visibleQuestion {
    case .explore, .spellWord, .matchWord: true
    default: false
    }
  }

  private var tapping: Bool {
    if display.counting != nil { return display.countingHint != nil }
    return switch display.visibleQuestion {
    case nil: true
    case .readAndDo: display.pressedHint == nil && display.hint != nil
    case .findLetter, .firstSound: !display.celebrating && (display.showTap || display.revealKey)
    case .matchWord: display.showTap || display.matchHint != nil
    default: display.showTap
    }
  }

  func moves(at elapsed: TimeInterval) -> Bool {
    guard !reduceMotion else { return false }
    if turning {
      return display.pressedKey == nil && (!display.celebrating || elapsed < Self.turnDuration)
    }
    if tapping || (retrying && elapsed < 0.32) { return true }
    return swinging
  }

  // The lesson releases the key after 180 ms. Start the turn then, leaving
  // a short hold at home before the next round at 1.1 seconds.
  func pose(at elapsed: TimeInterval, waiting: TimeInterval) -> Pose {
    guard !reduceMotion else { return Pose() }
    var pose = Pose()
    if tapping {
      pose.tap = KeyboardGameTap(elapsed: elapsed)
    }
    if retrying && elapsed < 0.32 {
      pose.retry = Int((3 * sin(elapsed * .pi / 0.32)).rounded())
    }
    if turning {
      guard display.pressedKey == nil else { return pose }
      if elapsed < Self.turnDuration {
        let phase = Float(elapsed / Self.turnDuration)
        pose.angle = Float.pi * (1 - cos(phase * .pi))
      } else if !display.celebrating {
        pose.angle = Self.swing * sin(Float(elapsed - Self.turnDuration) * .pi / 3)
      }
    } else if swinging {
      pose.angle = Self.swing * sin(Float(waiting) * .pi / 3)
    }
    return pose
  }

  @MainActor
  func render(_ pose: Pose = Pose()) -> KeyboardGameRenderer.Frame {
    var frame = KeyboardGameRenderer.Frame(width: 320, height: 200)
    frame.tap = pose.tap
    if let counting = display.counting {
      frame.count(counting, display, pose)
      return frame
    }
    switch display.visibleQuestion {
    case nil:
      frame.keyboard(
        target: .letter(display.exampleLetter), layout: display.layout, top: 40, exact: true,
        pointing: true,
        showFunctionLegends: false)
      if display.question == nil {
        frame.text("A B C   OR   1 2 3", 160, 181, 2)
      }
    case .firstSound(let word):
      if display.celebrating || display.showTap || display.revealKey {
        frame.find(String(word.prefix(1)), display, pose)
      } else {
        frame.object(display.reward, y: 32, w: 80, h: 58, angle: 0)
        frame.keyboard(
          target: .letter(String(word.prefix(1))), layout: display.layout, top: 66, exact: false,
          pressed: display.pressedKey, showFunctionLegends: false, showRegion: !display.independent)
      }
    case .explore(let letter), .findLetter(let letter):
      frame.find(letter, display, pose)
    case .spellWord(let word):
      frame.spell(word, display, pose)
    case .matchWord(let word, let choices):
      frame.match(word, choices, display, pose)
    case .readAndDo(let instruction, _):
      frame.read(instruction, display, pose)
    }
    return frame
  }
}

@MainActor
extension KeyboardGameRenderer.Frame {
  fileprivate typealias Pose = KeyboardGameBoard.Pose
  fileprivate static var meshes: [String: KeyboardGameRenderer.Mesh] = [:]
  fileprivate static let green = KeyboardGameRenderer.inks[1][4]
  fileprivate static let dim = Dictionary(
    uniqueKeysWithValues: KeyboardGameRenderer.inks.flatMap { row in
      row.prefix(4).map { ($0, row[0]) }
    })

  fileprivate mutating func object(
    _ picture: KeyboardGamePicture?, x: Int = 160, y: Int, w: Int, h: Int, angle: Float,
    faded: Bool = false
  ) {
    guard let picture, let source = Self.pictureFrame(picture, w: w, h: h, angle: angle) else {
      return
    }
    draw(source, x: x, y: y, faded: faded)
  }

  private static func pictureFrame(
    _ picture: KeyboardGamePicture, w: Int, h: Int, angle: Float
  ) -> Self? {
    if meshes[picture.word] == nil, let url = picture.url,
      let data = try? Data(contentsOf: url)
    {
      meshes[picture.word] = try? KeyboardGameRenderer.Mesh(data: data)
    }
    guard let mesh = meshes[picture.word] else { return nil }
    return KeyboardGameRenderer.render(mesh, angle: angle, width: w, height: h)
  }

  private mutating func draw(_ source: Self, x: Int, y: Int, faded: Bool = false) {
    let w = source.width
    let h = source.height
    for row in 0..<h {
      let offset = (row + y - h / 2) * width + x - w / 2
      for col in 0..<w {
        let ink = source.pixels[row * w + col]
        if ink != 0xff00_0000 {
          pixels[offset + col] = faded ? Self.dim[ink] ?? ink : ink
        }
      }
    }
  }

  fileprivate mutating func count(
    _ group: KeyboardGameCounting, _ display: KeyboardGameDisplay, _ pose: Pose
  ) {
    let showingTotal = group.demonstration || display.celebrating
    if showingTotal {
      cap(
        String(group.target), x: 160, y: 40, size: 58, style: .target, scale: 5,
        pressed: display.pressedKey == .number(group.target))
      if group.demonstration, display.countingHint == .space || display.pressedKey == .space {
        cap(
          "SPACE", x: 251, y: 40, size: 24, style: .target, scale: 2,
          length: 100, pressed: display.pressedKey == .space, pointing: display.showTap)
        if display.showTap { hand(x: 286, y: 42, size: 24) }
      }
    } else {
      text("HOW MANY?", 160, 22 - pose.retry, 3)
      numberKeys(display)
    }
    let center = showingTotal ? 132 : 74
    guard group.target > 0 else {
      let rim = KeyboardGameRenderer.inks[4][0]
      rect(90, center - 28, 140, 56, rim)
      rect(92, center - 26, 136, 52, 0xff00_0000)
      return
    }

    let split = group.target > 5 || (group.target > 2 && group.arrangement != 0)
    var first = split ? (group.target + 1) / 2 : group.target
    if split && group.arrangement == 1 { first -= 1 }
    let columns = max(first, group.target - first)
    let pitch = min(showingTotal ? 116 : 86, 280 / columns)
    let rowHeight = (showingTotal ? 112 : 74) / (split ? 2 : 1)
    let diagonal = group.target == 2 && group.arrangement != 0
    let side = min(rowHeight - (diagonal ? 20 : 0), pitch - 6)
    guard
      let source = Self.pictureFrame(
        KeyboardGamePicture(word: group.word), w: side, h: side, angle: pose.angle)
    else { return }
    for i in 0..<group.visibleObjects {
      let bottom = i >= first
      let rowCount = bottom ? group.target - first : first
      let column = bottom ? i - first : i
      var x = 160 + (2 * column - rowCount + 1) * pitch / 2
      var y = center
      if split {
        y += (bottom ? rowHeight : -rowHeight) / 2
        if group.arrangement == 2 { x += bottom ? 12 : -12 }
      } else if diagonal {
        y += (i == 0) == (group.arrangement == 1) ? -10 : 10
      } else if group.arrangement != 0 {
        x += (group.arrangement == 1 ? -1 : 1) * 18
      }
      draw(source, x: x, y: y)
      if i < group.counted && !display.celebrating {
        cap(
          String(i + 1), x: x + side / 2 - 5, y: y + side / 2 - 8, size: 16, style: .target,
          scale: 1)
      }
    }
  }

  private mutating func numberKeys(_ display: KeyboardGameDisplay) {
    let hint = display.countingHint
    for i in 1...10 {
      let digit = i % 10
      let x = 34 + (i - 1) * 28
      let pointing = hint == .number(digit)
      cap(
        String(digit), x: x, y: 129, size: 26, style: pointing ? .target : .blue, scale: 2,
        pressed: display.pressedKey == .number(digit), pointing: pointing)
      if pointing {
        hand(x: x + (digit == 0 ? -8 : 8), y: 133, size: 26, mirrored: digit == 0)
      }
    }
    if case .number = hint { return }
    let pointing = hint == .space
    cap(
      "SPACE", x: 96, y: 161, size: 24, style: pointing ? .target : .blue, scale: 2,
      length: 110, pressed: display.pressedKey == .space, pointing: pointing)
    text("TO COUNT", 222, 160, 2)
    if pointing { hand(x: 137, y: 162, size: 24) }
  }

  fileprivate mutating func find(_ letter: String, _ display: KeyboardGameDisplay, _ pose: Pose) {
    if display.celebrating || display.visibleQuestion?.stage == .explore {
      cap(
        letter, x: 125, y: 45, size: 62, style: .target, scale: 5,
        pressed: display.pressedKey == .letter(letter))
      cap(letter.lowercased(), x: 195, y: 45, size: 62, style: .blue, scale: 5)
      object(display.reward, y: 137, w: 122, h: 100, angle: pose.angle)
      return
    }
    cap(
      display.lowercase ? letter.lowercased() : letter, x: 160, y: 34, size: 50, style: .target,
      scale: 4,
      pressed: display.pressedKey == .letter(letter),
      pointing: display.showTap && !display.revealKey)
    let miss = display.pressEffect?.comparedLetter
    if let miss {
      cap(
        miss, x: 211, y: 34, size: 32, style: .quiet, scale: 2, pressed: display.pressedKey != nil)
    }
    if display.showTap && !display.revealKey {
      hand(x: 173, y: 42, size: 50)
    }
    keyboard(
      target: .letter(letter), layout: display.layout, top: 66, exact: display.revealKey,
      pressed: display.pressedKey, pointing: display.revealKey,
      showFunctionLegends: false, showRegion: !display.independent || display.showTap)
  }

  fileprivate mutating func spell(_ word: String, _ display: KeyboardGameDisplay, _ pose: Pose) {
    object(display.reward, y: 106, w: 116, h: 86, angle: pose.angle)
    for (i, ch) in word.enumerated() {
      let letter = String(ch)
      let x = 160 + (i - 1) * 46
      let next = i == display.typedCount
      let down = i == display.typedCount - 1 && display.pressedKey == .letter(letter)
      cap(
        letter, x: x, y: 30 - (next ? pose.retry : 0), size: 38, style: next ? .target : .blue,
        scale: 3, pressed: down, pointing: next && display.showTap && !display.celebrating)
      if i < display.typedCount {
        cap(letter, x: x, y: 171, size: 38, style: .filled, scale: 3)
      } else {
        rect(x - 18, 153, 36, 36, next ? Self.green : KeyboardGameRenderer.inks[4][0])
        rect(x - 16, 155, 32, 32, 0xff00_0000)
      }
    }
    if display.showTap && !display.celebrating {
      hand(x: 169 + (display.typedCount - 1) * 46, y: 39, size: 38)
    }
  }

  fileprivate mutating func match(
    _ word: String, _ choices: [String], _ display: KeyboardGameDisplay, _ pose: Pose
  ) {
    text(word, 160, 31, 4, space: 3)
    let hint = display.matchHint
    for (i, name) in choices.enumerated() {
      let x = 56 + i * 104
      let faded = display.fadedChoices.contains(i + 1) || (display.celebrating && name != word)
      let pointing = !faded && (hint.map { $0 == i + 1 } ?? display.showTap)
      object(
        KeyboardGamePicture.wordsByName[name], x: x, y: 100, w: 100, h: 86,
        angle: faded ? 0 : pose.angle, faded: faded)
      cap(
        String(i + 1), x: x, y: 165, size: 32, style: faded ? .quiet : .target, scale: 2,
        pressed: display.pressedKey == .number(i + 1), pointing: pointing)
      if pointing { hand(x: x + 9, y: 169, size: 32) }
    }
  }

  fileprivate mutating func read(
    _ instruction: KeyboardGameInstruction, _ display: KeyboardGameDisplay, _ pose: Pose
  ) {
    let key = display.showingReadHint
    let reward = display.celebrating && key == nil
    let y = (reward ? 40 : readPromptCenter(key)) - pose.retry
    if case .word(let word) = instruction {
      text("TYPE", 118, y, 3)
      for (i, ch) in word.enumerated() {
        let ink = i < display.typedCount ? Self.green : KeyboardGameRenderer.inks[0][3]
        text(String(ch), 181 + i * 21, y, 3, ink)
      }
    } else {
      text(instruction.title, 160, y, instruction.title.count > 12 ? 2 : 3)
    }
    if reward {
      object(display.reward, y: 125, w: 136, h: 116, angle: pose.angle)
    } else if let key {
      let down = display.pressedHint != nil
      switch key {
      case .space, .arrow:
        keyboard(
          target: key, layout: display.layout, top: 46, exact: true, pressed: display.pressedHint,
          pointing: !down)
      case .letter(let letter):
        cap(
          letter, x: 160, y: 112, size: 52, style: .target, scale: 4, pressed: down, pointing: !down
        )
        if !down { hand(x: 174, y: 124, size: 52, scale: 2) }
      case .number: break
      }
    }
  }

  private func readPromptCenter(_ key: KeyboardGameKey?) -> Int {
    switch key {
    case .space, .arrow: 27
    case nil: 100
    default: 59
    }
  }
}
