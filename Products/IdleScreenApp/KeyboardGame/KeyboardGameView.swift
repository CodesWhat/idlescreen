import SwiftUI

struct KeyboardGameDisplay: Equatable {
  var question: KeyboardGameQuestion?
  var typedCount = 0
  var showKeyboard = false
  var celebrating = false
  var pressCount = 0
  var pressEffect: KeyboardGamePressEffect?
  var fadedChoices: Set<Int> = []
}

extension KeyboardGameDisplay {
  init(lesson: KeyboardGameLesson) {
    let progress = lesson.progress
    self.init(
      question: progress.question, typedCount: progress.typedCount,
      showKeyboard: progress.stage == .findLetter && progress.misses >= 2,
      pressCount: lesson.pressCount, pressEffect: lesson.pressEffect,
      fadedChoices: progress.fadedChoices ?? [])
  }
}

struct KeyboardGameView: View {
  let display: KeyboardGameDisplay
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    GeometryReader { geometry in
      let unit = min(geometry.size.width / 16, geometry.size.height / 10)
      board(unit: unit)
        .frame(width: geometry.size.width, height: geometry.size.height)
    }
    .foregroundStyle(DesignPalette.ink)
    .background(DesignPalette.bg)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Keyboard game")
  }

  @ViewBuilder
  private func board(unit: CGFloat) -> some View {
    VStack(spacing: 0.36 * unit) {
      switch display.question {
      case nil:
        Text("⌨️")
          .font(.system(size: 4.8 * unit))
          .accessibilityLabel("Press a letter.")
      case .explore(let letter):
        title(letter, unit: unit)
        picture(KeyboardGamePicture.letterPictures[letter], size: 3.6 * unit, canMove: false)
      case .findLetter(let letter):
        title(letter, unit: unit)
        ZStack(alignment: .top) {
          picture(KeyboardGamePicture.letterPictures[letter], size: 3.6 * unit)
            .opacity(display.celebrating ? 1 : 0)
            .accessibilityHidden(!display.celebrating)
          let comparison = display.pressEffect?.comparedLetter
          VStack(spacing: 0.36 * unit) {
            Text(comparison ?? " ")
              .font(DesignFont.sans(unit * 0.84, .semibold))
              .foregroundStyle(DesignPalette.ink2)
              .accessibilityLabel("You pressed \(comparison ?? "")")
              .accessibilityHidden(comparison == nil)
              .modifier(
                pulse(when: comparison != nil, size: unit * 0.84, opacityOnly: true))
            if display.showKeyboard {
              keyboard(highlight: letter, unit: unit)
            }
          }
          .opacity(display.celebrating ? 0 : 1)
          .accessibilityHidden(display.celebrating)
        }
      case .spellWord(let word):
        wordLetters(word, unit: unit)
        picture(KeyboardGamePicture.wordsByName[word], size: 3.6 * unit)
      case .matchWord(let word, let choices):
        title(word, unit: unit)
        matchChoices(word: word, choices: choices, unit: unit)
      case .readAndDo(let instruction, let word):
        self.instruction(instruction, unit: unit)
        picture(KeyboardGamePicture.wordsByName[word], size: 3.6 * unit)
      }
    }
    .padding(unit * 0.5)
    .frame(maxWidth: unit * 15)
    .modifier(pulse(when: display.pressEffect == .explore, size: 3.6 * unit))
  }

  private func title(_ text: String, unit: CGFloat, instruction: Bool = false) -> some View {
    Text(text)
      .font(DesignFont.sans(unit * (instruction ? 0.93 : 2.35), .semibold))
      .multilineTextAlignment(.center)
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityAddTraits(.isHeader)
  }

  private func wordLetters(_ word: String, unit: CGFloat, inInstruction: Bool = false) -> some View
  {
    HStack(spacing: unit * (inInstruction ? 0.08 : 0.22)) {
      ForEach(Array(word.enumerated()), id: \.offset) { index, letter in
        let next = index == display.typedCount && !display.celebrating
        let typed = inInstruction && index < display.typedCount
        let size = unit * (inInstruction ? 0.93 : 2.1)
        Text(String(letter))
          .font(DesignFont.sans(size, .semibold))
          .foregroundStyle(
            typed || (!inInstruction && next) ? DesignPalette.accentMark : DesignPalette.ink
          )
          .overlay(alignment: .bottom) {
            if next {
              Capsule().fill(DesignPalette.accentMark).frame(height: unit * 0.07)
            }
          }
          .modifier(
            pulse(when: !inInstruction && next && display.pressEffect == .retry, size: size))
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(word)
    .accessibilityHint(
      display.typedCount < word.count && !display.celebrating
        ? "Next letter \(String(Array(word)[display.typedCount]))" : ""
    )
  }

  private func instruction(_ instruction: KeyboardGameInstruction, unit: CGFloat) -> some View {
    Group {
      if case .word(let word) = instruction {
        HStack(spacing: unit * 0.25) {
          title("TYPE", unit: unit, instruction: true)
          wordLetters(word, unit: unit, inInstruction: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(instruction.title)
        .accessibilityValue("\(display.typedCount) of \(word.count) letters typed")
        .accessibilityAddTraits(.isHeader)
      } else {
        title(instruction.title, unit: unit, instruction: true)
      }
    }
    .modifier(pulse(when: display.pressEffect == .retry, size: unit * 0.93))
  }

  private func picture(_ picture: KeyboardGamePicture?, size: CGFloat, canMove: Bool = true)
    -> some View
  {
    Text(picture?.emoji ?? "")
      .font(.system(size: size))
      .accessibilityLabel(picture?.spokenName ?? "")
      .modifier(pulse(when: display.celebrating && canMove, size: size))
  }

  private func pulse(when active: Bool, size: CGFloat, opacityOnly: Bool = false)
    -> KeyboardGamePulse
  {
    KeyboardGamePulse(
      pressCount: display.pressCount, active: active, size: size,
      reduceMotion: reduceMotion || opacityOnly)
  }

  private func matchChoices(word: String, choices: [String], unit: CGFloat) -> some View {
    HStack(spacing: unit * 0.52) {
      ForEach(Array(choices.enumerated()), id: \.offset) { index, choice in
        let image = KeyboardGamePicture.wordsByName[choice]
        VStack(spacing: unit * 0.24) {
          picture(image, size: unit * 2.45, canMove: choice == word)
            .opacity(display.fadedChoices.contains(index + 1) ? 0.35 : 1)
          Text("\(index + 1)").font(DesignFont.sans(unit * 0.64, .semibold))
        }
        .frame(width: unit * 3.65)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(index + 1), \(image?.spokenName ?? "")")
      }
    }
  }

  private func keyboard(highlight: String, unit: CGFloat) -> some View {
    VStack(spacing: unit * 0.075) {
      ForEach(["QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM"], id: \.self) { row in
        HStack(spacing: unit * 0.075) {
          ForEach(Array(row), id: \.self) { character in
            let letter = String(character)
            let marked = letter == highlight
            Text(letter)
              .font(DesignFont.sans(unit * 0.39, .semibold))
              .foregroundStyle(marked ? DesignPalette.onAccent : DesignPalette.ink)
              .frame(width: unit * 0.67, height: unit * 0.59)
              .background(marked ? DesignPalette.accent : DesignPalette.surface)
              .clipShape(.rect(cornerRadius: unit * 0.09))
          }
        }
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Keyboard hint. Press \(highlight).")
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
    content.keyframeAnimator(initialValue: CGFloat.zero, trigger: active ? pressCount : 0) {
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
