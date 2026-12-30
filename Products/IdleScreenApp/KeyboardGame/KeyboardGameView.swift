import SwiftUI

private struct GameMotionKey: EnvironmentKey {
  static let defaultValue = false
}

extension EnvironmentValues {
  var gameReduceMotion: Bool {
    get { self[GameMotionKey.self] }
    set { self[GameMotionKey.self] = newValue }
  }
}

struct KeyboardGameView: View {
  let display: KeyboardGameDisplay
  @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
  var preferReducedMotion = false
  private var reduceMotion: Bool { systemReduceMotion || preferReducedMotion }

  var body: some View {
    GeometryReader { geometry in
      let unit = min(geometry.size.width / 16, geometry.size.height / 10)
      board(unit: unit)
        .frame(width: geometry.size.width, height: geometry.size.height)
    }
    .environment(\.gameReduceMotion, reduceMotion)
    .foregroundStyle(DesignPalette.ink)
    .background(DesignPalette.bg)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Keyboard game")
  }

  @ViewBuilder
  private func board(unit: CGFloat) -> some View {
    switch display.visibleQuestion {
    case nil:
      KeyboardGameKeyboard(
        target: nil, exact: false, pressed: nil, keySize: unit * 1.19,
        exampleLetter: display.exampleLetter)
    case .explore(let letter):
      VStack(spacing: unit * 0.36) {
        picture(KeyboardGamePicture.letterPictures[letter], size: 4.15 * unit)
        letterKey(letter, unit: unit)
      }
      .padding(.bottom, unit * 0.24)
    case .findLetter(let letter):
      find(letter, unit: unit)
    case .spellWord(let word):
      spell(word, unit: unit)
    case .matchWord(let word, let choices):
      match(word, choices: choices, unit: unit)
    case .readAndDo(let instruction, let word):
      read(instruction, picture: word, unit: unit)
    }
  }

  private func letterKey(_ letter: String, unit: CGFloat) -> some View {
    KeyboardGameKeycap(
      key: .letter(letter), size: unit * 2.95,
      pressed: display.pressedKey == .letter(letter), tap: display.showTap)
  }

  private func find(_ letter: String, unit: CGFloat) -> some View {
    VStack(spacing: 0.22 * unit) {
      letterKey(letter, unit: unit)
      ZStack {
        if !display.celebrating {
          VStack(spacing: 0.12 * unit) {
            let comparison = display.pressEffect?.comparedLetter
            Text(comparison ?? " ")
              .font(DesignFont.sans(unit * 0.75, .semibold))
              .foregroundStyle(DesignPalette.ink2)
              .accessibilityLabel("You pressed \(comparison ?? "")")
              .accessibilityHidden(comparison == nil)
              .modifier(pulse(when: comparison != nil, size: unit, opacityOnly: true))
            KeyboardGameKeyboard(
              target: letter, exact: display.revealKey, pressed: comparison, keySize: unit * 0.9)
          }
        }
        picture(KeyboardGamePicture.letterPictures[letter], size: 4.5 * unit)
          .opacity(display.celebrating ? 1 : 0)
          .accessibilityHidden(!display.celebrating)
      }
      .frame(height: 5.35 * unit)
    }
  }

  private func spell(_ word: String, unit: CGFloat) -> some View {
    let size = unit * 1.56
    return VStack(spacing: unit * 0.44) {
      HStack(spacing: unit * 0.25) {
        ForEach(0..<word.count, id: \.self) { index in
          let letter = String(Array(word)[index])
          let next = index == display.typedCount
          let typed = index == display.typedCount - 1 && display.pressedKey == .letter(letter)
          KeyboardGameKeycap(
            key: .letter(letter), size: size, accent: next, pressed: typed,
            tap: next && display.showTap
          )
          .modifier(pulse(when: next && display.pressEffect == .retry, size: size))
          .zIndex(next ? 1 : 0)
        }
      }
      .padding(.bottom, unit * 0.36)
      .zIndex(1)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(word)
      .accessibilityHint(display.spellingHint)
      picture(KeyboardGamePicture.wordsByName[word], size: unit * 4.15)
      HStack(spacing: unit * 0.25) {
        ForEach(0..<word.count, id: \.self) { index in
          slot(String(Array(word)[index]), index: index, size: size)
        }
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("\(display.typedCount) of \(word.count) letters typed")
    }
  }

  private func slot(_ letter: String, index: Int, size: CGFloat) -> some View {
    let next = index == display.typedCount
    let shape = RoundedRectangle(cornerRadius: size * 0.16)
    return ZStack {
      shape.fill(next ? DesignPalette.accentSoft : DesignPalette.sel)
      shape.strokeBorder(
        next ? DesignPalette.accentMark : DesignPalette.hair,
        lineWidth: size * (next ? 0.03 : 0.014))
      if index < display.typedCount {
        KeyboardGameKeycap(key: .letter(letter), size: size, accent: false)
      }
    }
    .frame(width: size, height: size)
  }

  private func match(_ word: String, choices: [String], unit: CGFloat) -> some View {
    VStack(spacing: unit * 0.46) {
      title(word, size: unit * 1.7)
      HStack(spacing: unit * 0.7) {
        ForEach(0..<choices.count, id: \.self) { index in
          let choice = choices[index]
          let number = index + 1
          let faded =
            display.fadedChoices.contains(number) || (display.celebrating && word != choice)
          VStack(spacing: unit * 0.38) {
            picture(
              KeyboardGamePicture.wordsByName[choice], size: unit * 3.95, reacts: word == choice)
            KeyboardGameKeycap(
              key: .number(number), size: unit * 1.4,
              pressed: display.pressedKey == .number(number), tap: display.showTap && !faded)
          }
          .opacity(faded ? 0.28 : 1)
          .accessibilityElement(children: .ignore)
          .accessibilityLabel("\(number), \(choice.capitalized)")
        }
      }
    }
    .padding(.bottom, unit * 0.55)
    .accessibilityHint("Press 1, 2 or 3.")
  }

  private func read(_ instruction: KeyboardGameInstruction, picture word: String, unit: CGFloat)
    -> some View
  {
    VStack(spacing: unit * 0.62) {
      Group {
        if case .word(let target) = instruction {
          HStack(spacing: unit * 0.3) {
            title("TYPE", size: unit * 1.25)
            wordLabel(target, size: unit * 1.25)
          }
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(instruction.title)
          .accessibilityValue("\(display.typedCount) of \(target.count) letters typed")
        } else {
          title(instruction.title, size: unit * 1.1)
        }
      }
      .modifier(pulse(when: display.pressEffect == .retry, size: unit))
      if display.celebrating || display.hint != nil || display.pressedHint != nil {
        ZStack {
          if let key = display.pressedHint ?? display.hint {
            KeyboardGameKeycap(
              key: key, size: unit * 2.35, pressed: display.pressedHint != nil,
              tap: display.pressedHint == nil)
          }
          if display.celebrating {
            picture(reward(for: instruction, word: word), size: unit * 4.5)
              .opacity(display.pressedHint == nil ? 1 : 0)
          }
        }
        .frame(height: unit * (display.celebrating && display.pressedHint == nil ? 4.5 : 2.35))
      }
    }
    .frame(maxWidth: unit * 14.8)
  }

  private func reward(for instruction: KeyboardGameInstruction, word: String)
    -> KeyboardGamePicture?
  {
    switch instruction {
    case .letter(let letter): KeyboardGamePicture.letterPictures[letter]
    case .word(let target): KeyboardGamePicture.wordsByName[target]
    default: KeyboardGamePicture.wordsByName[word]
    }
  }

  private func wordLabel(_ word: String, size: CGFloat) -> some View {
    HStack(spacing: size * 0.045) {
      ForEach(0..<word.count, id: \.self) { index in
        let active = index < display.typedCount
        Text(String(Array(word)[index]))
          .font(DesignFont.sans(size, .semibold))
          .foregroundStyle(active ? DesignPalette.accentMark : DesignPalette.ink)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(word)
  }

  private func title(_ text: String, size: CGFloat) -> some View {
    Text(text)
      .font(DesignFont.sans(size, .semibold))
      .lineLimit(1)
      .minimumScaleFactor(0.6)
      .accessibilityAddTraits(.isHeader)
  }

  private func picture(_ picture: KeyboardGamePicture?, size: CGFloat, reacts: Bool = true)
    -> some View
  {
    let animate = reacts && (display.celebrating || display.pressEffect == .explore)
    return Group {
      if let url = picture?.url, let image = NSImage(contentsOf: url) {
        Image(nsImage: image)
          .resizable()
          .interpolation(.high)
          .scaledToFit()
          .accessibilityLabel(picture?.spokenName ?? "")
      }
    }
    .frame(width: size, height: size)
    .modifier(pulse(when: animate, size: size))
  }

  private func pulse(when active: Bool, size: CGFloat, opacityOnly: Bool = false)
    -> KeyboardGamePulse
  {
    KeyboardGamePulse(
      // Trigger on release so a newly arrived picture also gets its first bounce.
      pressCount: display.pressCount - (display.pressedKey == nil ? 0 : 1), active: active,
      size: size,
      reduceMotion: reduceMotion || opacityOnly)
  }
}

struct KeyboardGamePulse: ViewModifier {
  let pressCount: Int
  let active: Bool
  let size: CGFloat
  let reduceMotion: Bool

  nonisolated func appearance(at amount: CGFloat) -> (offset: CGFloat, opacity: Double) {
    let pulse = active ? amount : 0
    return reduceMotion ? (0, 1 - 0.25 * Double(pulse)) : (-pulse * 0.045 * size, 1)
  }

  func body(content: Content) -> some View {
    content.keyframeAnimator(initialValue: CGFloat.zero, trigger: pressCount) {
      view, amount in
      let appearance = appearance(at: amount)
      view.offset(y: appearance.offset).opacity(appearance.opacity)
    } keyframes: { _ in
      MoveKeyframe(0)
      CubicKeyframe(1, duration: 0.12)
      CubicKeyframe(0, duration: 0.20)
    }
  }
}
