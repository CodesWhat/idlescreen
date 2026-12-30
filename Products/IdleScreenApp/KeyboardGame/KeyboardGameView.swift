import SwiftUI

struct KeyboardGameDisplay {
  var question: KeyboardGameQuestion?
  var typedCount = 0
  var showKeyboard = false
  var celebrating = false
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
    let question = display.question ?? .explore("A")
    VStack(spacing: 0.36 * unit) {
      switch question {
      case .explore(let letter):
        title(letter, unit: unit)
        picture(KeyboardGamePicture.letterPictures[letter], size: 3.6 * unit)
      case .findLetter(let letter):
        title(letter, unit: unit)
        picture(KeyboardGamePicture.letterPictures[letter], size: 3.6 * unit)
          .opacity(display.celebrating ? 1 : 0)
          .frame(height: display.celebrating ? nil : 0)
          .accessibilityHidden(!display.celebrating)
        if display.showKeyboard && !display.celebrating {
          keyboard(highlight: letter, unit: unit)
        }
      case .spellWord(let word):
        spelling(word, unit: unit)
        picture(KeyboardGamePicture.wordsByName[word], size: 3.6 * unit)
      case .matchWord(let word, let choices):
        title(word, unit: unit)
        matchChoices(word: word, choices: choices, unit: unit)
      case .readAndDo(let instruction, let word):
        title(instruction.title, unit: unit, instruction: true)
        picture(KeyboardGamePicture.wordsByName[word], size: 3.6 * unit)
      }
    }
    .padding(unit * 0.5)
    .frame(maxWidth: unit * 15)
  }

  private func title(_ text: String, unit: CGFloat, instruction: Bool = false) -> some View {
    Text(text)
      .font(DesignFont.sans(unit * (instruction ? 0.93 : 2.35), .semibold))
      .multilineTextAlignment(.center)
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityAddTraits(.isHeader)
  }

  private func spelling(_ word: String, unit: CGFloat) -> some View {
    HStack(spacing: unit * 0.22) {
      ForEach(Array(word.enumerated()), id: \.offset) { index, letter in
        let next = index == display.typedCount && !display.celebrating
        Text(String(letter))
          .font(DesignFont.sans(unit * 2.1, .semibold))
          .foregroundStyle(next ? DesignPalette.accentMark : DesignPalette.ink)
          .overlay(alignment: .bottom) {
            if next {
              Capsule().fill(DesignPalette.accentMark).frame(height: unit * 0.07)
            }
          }
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(word)
    .accessibilityHint(
      display.typedCount < word.count && !display.celebrating
        ? "Next letter \(String(Array(word)[display.typedCount]))" : ""
    )
  }

  private func picture(_ picture: KeyboardGamePicture?, size: CGFloat, canMove: Bool = true)
    -> some View
  {
    KeyboardGamePictureView(
      picture: picture, size: size, moving: display.celebrating && !reduceMotion && canMove)
  }

  private func matchChoices(word: String, choices: [String], unit: CGFloat) -> some View {
    HStack(spacing: unit * 0.52) {
      ForEach(Array(choices.enumerated()), id: \.offset) { index, choice in
        let image = KeyboardGamePicture.wordsByName[choice]
        VStack(spacing: unit * 0.24) {
          picture(image, size: unit * 2.45, canMove: choice == word)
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

private struct KeyboardGamePictureView: View {
  let picture: KeyboardGamePicture?
  let size: CGFloat
  let moving: Bool
  var body: some View {
    Text(picture?.emoji ?? "")
      .font(.system(size: size))
      .accessibilityLabel(picture?.spokenName ?? "")
      .keyframeAnimator(initialValue: CGFloat.zero, trigger: moving) { view, lift in
        view.offset(y: moving ? -lift * size : 0)
      } keyframes: { _ in
        CubicKeyframe(0.045, duration: 0.16)
        CubicKeyframe(0, duration: 0.22)
      }
  }
}
