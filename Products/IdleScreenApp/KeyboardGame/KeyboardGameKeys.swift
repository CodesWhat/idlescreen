import SwiftUI

struct KeyboardGameKeycap: View {
  let key: KeyboardGameKey
  let size: CGFloat
  var accent = true
  var pressed = false
  var tap = false
  var handScale: CGFloat = 0.65
  @Environment(\.gameReduceMotion) private var reduceMotion

  private var width: CGFloat {
    switch key {
    case .space: size * 3.6
    case .arrow: size * 1.45
    default: size
    }
  }

  var body: some View {
    let face = RoundedRectangle(cornerRadius: size * 0.16)
    let travel = size * 0.085
    let fill = accent ? DesignPalette.accent : DesignPalette.surface
    ZStack(alignment: .bottom) {
      face.fill(accent ? DesignPalette.accent : DesignPalette.track)
        .overlay(face.fill(.black.opacity(accent ? 0.26 : 0.07)))
      legend
        .foregroundStyle(accent ? DesignPalette.onAccent : DesignPalette.ink)
        .frame(width: width, height: size - travel)
        .background(face.fill(fill))
        .overlay(face.strokeBorder(DesignPalette.hair, lineWidth: max(1, size * 0.008)))
        .offset(y: pressed && !reduceMotion ? 0 : -travel)
        .opacity(pressed && reduceMotion ? 0.62 : 1)
        .animation(.easeOut(duration: 0.09), value: pressed)
    }
    .frame(width: width, height: size)
    .overlay {
      if tap {
        KeyboardGameHand(size: size * handScale)
          .offset(x: size * (0.18 + handScale * 0.4), y: size * (0.2 + handScale * 0.5))
      }
    }
  }

  @ViewBuilder private var legend: some View {
    switch key {
    case .letter(let letter):
      Text(letter).font(DesignFont.sans(size * 0.68, .semibold))
    case .number(let number):
      Text(String(number)).font(DesignFont.sans(size * 0.68, .semibold))
    case .space:
      Color.clear.accessibilityLabel("Space bar")
    case .arrow(let arrow):
      Image(systemName: "arrow.\(arrow.rawValue.lowercased())")
        .font(.system(size: size * 0.52, weight: .semibold))
        .accessibilityLabel("\(arrow.rawValue) arrow")
    }
  }
}

struct KeyboardGameHand: View {
  let size: CGFloat
  @Environment(\.gameReduceMotion) private var reduceMotion

  var body: some View {
    let travel = reduceMotion ? 0 : size
    ZStack {
      Image(systemName: "hand.point.up.left.fill")
        .foregroundStyle(DesignPalette.onAccent)
      Image(systemName: "hand.point.up.left")
        .foregroundStyle(DesignPalette.previewGround)
    }
    .font(.system(size: size, weight: .medium))
    .accessibilityHidden(true)
    .keyframeAnimator(initialValue: CGFloat.zero, repeating: !reduceMotion) { hand, amount in
      let distance = travel * amount
      hand.offset(x: distance * 0.10, y: distance * 0.16)
    } keyframes: { _ in
      CubicKeyframe(1, duration: 0.65)
      CubicKeyframe(0, duration: 0.35)
      LinearKeyframe(0, duration: 0.7)
    }
  }
}

struct KeyboardGameKeyboard: View {
  let target: String?
  let exact: Bool
  let pressed: String?
  let keySize: CGFloat
  var exampleLetter = "B"
  private static let rows = ["QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM"]

  static func region(for target: String) -> Set<String> {
    for row in rows {
      let keys = row.map(String.init)
      if let index = keys.firstIndex(of: target) {
        let start = min(max(index - 1, 0), keys.count - 3)
        return Set(keys[start..<(start + 3)])
      }
    }
    return []
  }

  var body: some View {
    let region = target.map(Self.region) ?? []
    VStack(alignment: .leading, spacing: keySize * 0.10) {
      ForEach(Self.rows, id: \.self) { row in
        HStack(spacing: keySize * 0.10) {
          ForEach(row.map(String.init), id: \.self) { letter in
            let marked = exact ? target == letter : region.contains(letter)
            KeyboardGameKeycap(
              key: .letter(letter), size: keySize,
              accent: target == nil ? letter == exampleLetter : marked,
              pressed: pressed == letter, tap: target == nil && letter == exampleLetter,
              handScale: 1.1
            )
            .opacity(target == nil || marked || pressed == letter ? 1 : 0.55)
            .zIndex(letter == exampleLetter ? 1 : 0)
          }
        }
        .padding(.leading, row.first == "Q" ? 0 : keySize * (row.first == "A" ? 0.28 : 0.83))
        .zIndex(row.first == "Z" ? 1 : 0)
      }
      RoundedRectangle(cornerRadius: keySize * 0.14)
        .fill(DesignPalette.surface)
        .frame(width: keySize * 5.4, height: keySize * 0.72)
        .padding(.leading, keySize * 2.2)
        .opacity(0.65)
    }
    .padding(keySize * 0.24)
    .background(DesignPalette.sel, in: .rect(cornerRadius: keySize * 0.35))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(target.map { "Find \($0) on the keyboard." } ?? "Press any letter.")
  }
}
