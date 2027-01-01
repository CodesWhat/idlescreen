import ImageIO
import SwiftUI

extension KeyboardGameRenderer.Frame {
  var image: CGImage? {
    let data = pixels.withUnsafeBytes { Data($0) }
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
      let provider = CGDataProvider(data: data as CFData)
    else { return nil }
    let bitmap = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
    return CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
      space: space, bitmapInfo: CGBitmapInfo(rawValue: bitmap), provider: provider,
      decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  }
}

struct KeyboardGameView: View {
  let display: KeyboardGameDisplay
  @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
  var preferReducedMotion = false

  var body: some View {
    let board = KeyboardGameBoard(
      display: display, reduceMotion: preferReducedMotion || systemReduceMotion)
    KeyboardGameSurface(board: board)
      .background(.black)
      .accessibilityRepresentation { labels }
  }

  private var labels: some View {
    VStack {
      if let counting = display.counting {
        countingLabels(counting)
      } else {
        lessonLabels
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Keyboard game")
  }

  @ViewBuilder private func countingLabels(_ group: KeyboardGameCounting) -> some View {
    let showingTotal = group.demonstration || display.celebrating
    if showingTotal {
      Text(String(group.target)).accessibilityAddTraits(.isHeader)
    } else {
      Text("How many?").accessibilityAddTraits(.isHeader)
        .accessibilityHint("Press a number, or press Space to count one at a time.")
    }
    if group.target == 0 {
      Text("No objects.")
    } else {
      ForEach(0..<group.visibleObjects, id: \.self) { index in
        let name = group.word.capitalized
        if index < group.counted && !display.celebrating {
          Text("\(name), \(index + 1)")
        } else {
          Text(name)
        }
      }
    }
    if let hint = display.countingHint { Text("Press \(hint.label).") }
  }

  @ViewBuilder private var lessonLabels: some View {
    switch display.visibleQuestion {
    case nil:
      Text("Press any letter or number.")
    case .explore(let letter):
      Text("Capital \(letter), lowercase \(letter.lowercased())")
      Text(display.reward?.spokenName ?? "")
    case .firstSound(let word):
      Text("Which letter makes the first sound in \(word.lowercased())?")
      if display.celebrating || display.showTap || display.revealKey {
        Text(String(word.prefix(1)))
      } else {
        Text("Press Space to hear the word again.")
      }
    case .findLetter(let letter):
      if display.lowercase && !display.celebrating {
        Text("Lowercase \(letter.lowercased())")
      } else {
        Text(letter)
      }
      if display.celebrating {
        Text("Lowercase \(letter.lowercased())")
        Text(display.reward?.spokenName ?? "")
      } else {
        if let miss = display.pressEffect?.comparedLetter { Text("You pressed \(miss)") }
        Text("Find \(letter) on the keyboard.")
      }
    case .spellWord(let word):
      Text(word).accessibilityHint(display.spellingHint)
      Text(display.reward?.spokenName ?? "")
      progress(word)
    case .matchWord(let word, let choices):
      Text(word).accessibilityAddTraits(.isHeader).accessibilityHint("Press 1, 2 or 3.")
      ForEach(choices.indices, id: \.self) { i in
        Text("\(i+1), \(choices[i].capitalized)")
      }
      if let hint = display.matchHint { Text("Press \(hint).") }
    case .readAndDo(let instruction, _):
      Text(instruction.title).accessibilityAddTraits(.isHeader)
      if case .word(let word) = instruction { progress(word) }
      if let key = display.showingReadHint {
        Text(key.label)
      } else if display.celebrating {
        Text(display.reward?.spokenName ?? "")
      }
    }
  }

  private func progress(_ word: String) -> some View {
    Text("\(display.typedCount) of \(word.count) letters typed")
  }
}

extension KeyboardGameKey {
  fileprivate var label: String {
    switch self {
    case .letter(let letter): letter
    case .number(let number): String(number)
    case .space: "Space bar"
    case .arrow(let arrow): "\(arrow.rawValue) arrow"
    }
  }
}

// Draw directly into the backing store. A resizable SwiftUI image can be
// filtered a second time when the hosting view composites its layers.
private struct KeyboardGameSurface: NSViewRepresentable {
  let board: KeyboardGameBoard

  func makeNSView(context: Context) -> KeyboardGameCanvas { KeyboardGameCanvas() }

  func updateNSView(_ view: KeyboardGameCanvas, context: Context) {
    view.show(board)
  }

  static func dismantleNSView(_ view: KeyboardGameCanvas, coordinator: ()) {
    view.stop()
  }
}

@MainActor
final class KeyboardGameCanvas: NSView {
  private var waitingSince: ContinuousClock.Instant?
  private var nextDraw = ContinuousClock.now
  private(set) var wake: Task<Void, Never>?
  private var board: KeyboardGameBoard?
  private var image: CGImage?
  private var hands: [KeyboardGameHand] = []
  private var glove: CGImage?

  // The atlas is six columns wide. Each tile is 26 board units at 8x resolution.
  static let gloveFrames: [CGImage] = {
    guard
      let url = KeyboardGameResources.bundle.url(
        forResource: "hand", withExtension: "png", subdirectory: "Meshes"),
      let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let sheet = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { return [] }
    let side = 26 * 8
    return (0..<KeyboardGameTap.count).compactMap { index in
      sheet.cropping(
        to: CGRect(
          x: (index % 6) * side, y: (index / 6) * side, width: side, height: side))
    }
  }()

  override var isOpaque: Bool { true }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    waitingSince = nil
    if window == nil { stop() } else if let board { start(board) }
  }

  func stop() {
    wake?.cancel()
    wake = nil
  }

  func show(_ next: KeyboardGameBoard) {
    guard next != board else { return }
    if next.display.visibleQuestion != board?.display.visibleQuestion { waitingSince = nil }
    board = next
    if window != nil { start(next) }
  }

  private func start(_ board: KeyboardGameBoard) {
    stop()
    let start = ContinuousClock.now
    let origin = waitingSince ?? start
    waitingSince = origin
    let initial = board.pose(at: 0, waiting: (start - origin) / .seconds(1))
    let deadline = nextDraw
    if start >= deadline {
      drawFrame(board, pose: initial, now: start)
      if !board.moves(at: 0) { return }
    }
    // Keep the deadline across lesson changes, even during rapid key presses.
    wake = Task { [weak self] in
      defer { if !Task.isCancelled { self?.wake = nil } }
      var previous = start >= deadline ? initial : nil
      while let deadline = self?.nextDraw {
        do { try await Task.sleep(until: deadline, clock: .continuous) } catch { return }
        guard let self, !Task.isCancelled else { return }
        let now = ContinuousClock.now
        let elapsed = (now - start) / .seconds(1)
        let pose = board.pose(at: elapsed, waiting: (now - origin) / .seconds(1))
        if pose != previous {
          drawFrame(board, pose: pose, now: now)
          previous = pose
        } else {
          nextDraw = now.advanced(by: Self.interval)
        }
        if !board.moves(at: elapsed) { return }
      }
    }
  }

  static let interval = Duration.seconds(1.0 / 30)

  private func drawFrame(
    _ board: KeyboardGameBoard, pose: KeyboardGameBoard.Pose, now: ContinuousClock.Instant
  ) {
    nextDraw = now.advanced(by: Self.interval)
    let frame = board.render(pose)
    image = frame.image
    hands = frame.hands
    glove =
      !hands.isEmpty && Self.gloveFrames.count == KeyboardGameTap.count
      ? Self.gloveFrames[pose.tap.index] : nil
    needsDisplay = true
  }

  static func target(in pixels: CGRect) -> CGRect {
    let scale = max(1, floor(min(pixels.width / 320, pixels.height / 200)))
    let width = 320 * scale
    let height = 200 * scale
    return CGRect(
      x: floor(pixels.midX - width / 2), y: floor(pixels.midY - height / 2), width: width,
      height: height)
  }

  override func draw(_ dirtyRect: NSRect) {
    guard let context = NSGraphicsContext.current?.cgContext else { return }
    context.setFillColor(CGColor.black)
    context.fill(bounds)
    guard let image else { return }
    let target = Self.target(in: convertToBacking(bounds))
    context.interpolationQuality = .none
    let rect = convertFromBacking(target)
    context.draw(image, in: rect)
    guard let glove else { return }
    context.interpolationQuality = .high
    let unit = rect.width / 320
    for hand in hands {
      context.saveGState()
      context.translateBy(x: rect.minX + hand.x * unit, y: rect.maxY - hand.y * unit)
      let scale = unit * CGFloat(hand.scale)
      context.scaleBy(x: hand.mirrored ? -scale : scale, y: scale)
      // The fingertip is six units from the left and two from the top.
      context.draw(glove, in: CGRect(x: -6, y: -24, width: 26, height: 26))
      context.restoreGState()
    }
  }
}
