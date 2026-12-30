import CoreText
import Foundation

enum KeyboardGameKeyboard {
  private static let rows = ["QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM"]
  private static let pitch = 18
  private static let rowPitch = 18
  private static let left = 16

  enum Legend: Equatable {
    case text(String, shifted: String? = nil)
    case arrow(KeyboardGameArrow)
    case blank
  }

  struct Key {
    let legend: Legend
    let input: KeyboardGameKey?
    let isFunctionRow: Bool
    let x: Int
    let y: Int
    let width: Int
    let height: Int
  }

  private struct KeySpec {
    let legend: Legend
    let quarters: Int
    let input: KeyboardGameKey?

    init(_ legend: Legend, quarters: Int = 4, input: KeyboardGameKey? = nil) {
      self.legend = legend
      self.quarters = quarters
      self.input = input
    }

    init(_ label: String, quarters: Int = 4) {
      self.init(.text(label), quarters: quarters)
    }
  }

  // ANSI 75% layout. Widths are in quarter-key units.
  static let keys: [Key] = {
    let functions = ["ESC"] + (1...12).map { "F\($0)" } + ["PRT", "DEL", "LED"]
    let numberRow =
      paired("`1234567890-=", "~!@#$%^&*()_+") + [.init("BKSP", quarters: 8), .init("HOM")]
    let upperRow =
      [KeySpec("TAB", quarters: 6)] + letters(rows[0]) + paired("[]", "{}")
      + [.init(.text("\\", shifted: "|"), quarters: 6), .init("PGU")]
    let homeRow =
      [KeySpec("CAPS", quarters: 7)] + letters(rows[1]) + paired(";'", ":\"")
      + [.init("RET", quarters: 9), .init("PGD")]
    let lowerRow =
      [KeySpec("SHIFT", quarters: 9)] + letters(rows[2]) + paired(",./", "<>?")
      + [.init("SHIFT", quarters: 7), arrow(.up), .init("END")]
    let bottomRow: [KeySpec] = [
      .init("CTL", quarters: 5), .init("OPT", quarters: 5), .init("CMD", quarters: 5),
      .init(.blank, quarters: 25, input: .space), .init("CMD"), .init("FN"), .init("CTL"),
      arrow(.left), arrow(.down), arrow(.right),
    ]
    return row(functions.map { KeySpec($0) }, index: 0)
      + row(numberRow, index: 1)
      + row(upperRow, index: 2)
      + row(homeRow, index: 3)
      + row(lowerRow, index: 4)
      + row(bottomRow, index: 5)
  }()

  private static func arrow(_ direction: KeyboardGameArrow) -> KeySpec {
    KeySpec(.arrow(direction), input: .arrow(direction))
  }

  private static func paired(_ labels: String, _ shifted: String) -> [KeySpec] {
    zip(labels, shifted).map { primary, alternate in
      KeySpec(
        .text(String(primary), shifted: String(alternate)),
        input: Int(String(primary)).map {
          .number($0)
        })
    }
  }

  private static func letters(_ row: String) -> [KeySpec] {
    row.map { KeySpec(.text(String($0)), input: .letter(String($0))) }
  }

  private static func row(_ keys: [KeySpec], index: Int) -> [Key] {
    var quarters = 0
    return keys.map { key in
      let start = left + quarters * pitch / 4
      quarters += key.quarters
      let span = left + quarters * pitch / 4 - start
      return Key(
        legend: key.legend, input: key.input, isFunctionRow: index == 0,
        x: start + span / 2, y: index * rowPitch + 8,
        width: span - 2, height: 16)
    }
  }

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
}

private let white = KeyboardGameRenderer.inks[0][3]
private let black: UInt32 = 0xff00_0000

// Departure Mono's native grid. Rasterize the bundled outlines only on first use.
private struct Glyph {
  static let alphabet: [Character: Glyph] = {
    guard
      let url = KeyboardGameResources.bundle.url(
        forResource: "DepartureMono-Regular", withExtension: "otf", subdirectory: "Fonts"),
      let provider = CGDataProvider(url: url as CFURL), let face = CGFont(provider)
    else { return [:] }
    let font = CTFontCreateWithGraphicsFont(face, 11, nil, nil)
    var result = [Character: Glyph]()
    for letter in #"ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789`~!@#$%^&*()-_=+[]{}\|;:'",.<>/?"# {
      result[letter] = Glyph(letter, font: font)
    }
    return result
  }()

  let dots: [(Int, Int)]
  let center: Int

  init?(_ letter: Character, font: CTFont) {
    var glyph: CGGlyph = 0
    guard var c = letter.utf16.first,
      CTFontGetGlyphsForCharacters(font, &c, &glyph, 1),
      let path = CTFontCreatePathForGlyph(font, glyph, nil),
      let gray = CGContext(
        data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 16,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0),
      let bytes = gray.data?.assumingMemoryBound(to: UInt8.self)
    else { return nil }
    gray.setShouldAntialias(false)
    gray.setShouldSmoothFonts(false)
    gray.setFillColor(gray: 1, alpha: 1)
    gray.translateBy(x: 2, y: 3)
    gray.addPath(path)
    gray.fillPath()
    dots = withExtendedLifetime(gray) {
      (0..<256).filter { bytes[$0] != 0 }.map { ($0 % 16 - 2, $0 / 16 - 5) }
    }
    guard let left = dots.map(\.0).min(), let right = dots.map(\.0).max() else { return nil }
    center = left + right + 1
  }
}

// Narrow key legends use a 3×5 grid with a full pixel between letters.
private let compactGlyphs: [Character: UInt16] = [
  "A": 0b010_101_111_101_101, "B": 0b110_101_110_101_110,
  "C": 0b011_100_100_100_011, "D": 0b110_101_101_101_110,
  "E": 0b111_100_110_100_111, "F": 0b111_100_110_100_100,
  "G": 0b011_100_101_101_011, "H": 0b101_101_111_101_101,
  "I": 0b111_010_010_010_111, "K": 0b101_101_110_101_101,
  "L": 0b100_100_100_100_111, "M": 0b101_111_111_101_101,
  "N": 0b101_111_111_111_101, "O": 0b010_101_101_101_010,
  "P": 0b110_101_110_100_100, "R": 0b110_101_110_101_101,
  "S": 0b011_100_010_001_110, "T": 0b111_010_010_010_010,
  "U": 0b101_101_101_101_111, "0": 0b111_101_101_101_111,
  "1": 0b010_110_010_010_111, "2": 0b110_001_010_100_111,
]

extension KeyboardGameRenderer.Frame {
  mutating func rect(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ color: UInt32) {
    precondition(x >= 0 && x + w <= width && y >= 0 && y + h <= height)
    for py in y..<(y + h) {
      for px in x..<(x + w) { pixels[py * width + px] = color }
    }
  }
  mutating func text(
    _ s: String, _ x: Int, _ y: Int, _ scale: Int = 1, _ color: UInt32 = white, space: Int = 0
  ) {
    let advance = 7 * scale + space
    let origin = x - (s.count * advance - space) / 2
    for (i, letter) in s.enumerated() where letter != " " {
      guard let glyph = Glyph.alphabet[letter] else { continue }
      let offset = (7 - glyph.center) * scale / 2
      for (u, v) in glyph.dots {
        rect(
          origin + i * advance + offset + u * scale, y - 4 * scale + v * scale, scale, scale, color)
      }
    }
  }
}

enum KeyboardGameCap {
  case blue, quiet, target, filled, keyboard
  var ink: [UInt32] {
    let p = KeyboardGameRenderer.inks
    switch self {
    case .blue: return [p[4][3], p[4][0], p[7][1], p[7][0], p[4][1], white]
    case .quiet: return [p[4][1], p[7][0], p[5][2], p[5][1], p[4][0], p[0][1]]
    case .target: return [p[1][3], p[1][4], p[1][1], p[1][0], p[1][2], black]
    case .filled: return [white, p[0][2], p[0][0], p[5][3], p[0][1], p[7][0]]
    case .keyboard: return [p[5][3], p[5][2], p[5][1], p[5][1], p[5][3], white]
    }
  }
}

extension KeyboardGameRenderer.Frame {
  mutating func cap(
    _ label: String, x: Int, y: Int, size: Int, style: KeyboardGameCap, scale: Int,
    length: Int? = nil, pressed: Bool = false
  ) {
    let w = length ?? size
    let x0 = x - w / 2
    let y0 = y - size / 2
    let bevel = max(2, size / 13)
    let travel = keyTravel(size)
    let shift = pressed ? travel : 0
    let h = size - travel
    let colors = style.ink
    // The stem stays put. The skirt recedes as the finger presses.
    for j in shift..<size {
      let row = j - shift
      let outer = max(0, bevel - row, bevel - (size - 1 - j))
      rect(x0 + outer, y0 + j, w - 2 * outer, 1, colors[3])
      let corner = max(0, bevel - row, bevel - (h - 1 - row))
      if row >= h { continue }
      rect(x0 + corner, y0 + j, w - 2 * corner, 1, colors[2])
      if row < bevel {
        rect(x0 + corner, y0 + j, w - 2 * corner, 1, colors[0])
      } else if row < h - bevel {
        let off = bevel + max(0, bevel - 1 - min(row - bevel, h - 1 - bevel - row))
        rect(x0, y0 + j, off, 1, colors[4])
        rect(x0 + off, y0 + j, w - 2 * off, 1, colors[1])
      }
    }
    if !label.isEmpty { text(label, x, y0 + shift + h / 2, scale, colors[5]) }
  }

  // A hand-drawn pointer sprite. The first finger's contact pixel is the anchor.
  mutating func hand(x: Int, y: Int, scale: Int = 1, mirrored: Bool = false) {
    let sprite = [
      " ####",
      "#WWWW#",
      "#WWWW#",
      " #WWWW#",
      "  #WWWW#",
      "  #WWWW#",
      "   #WWWW####",
      "   #WWWW#WWW###",
      "    #WWWW#WW#WW##",
      "    #WWWW#WWW#WW##",
      " ### #WWWWWWW#WW#S#",
      "#WWW#WWWWWWWWWWWWWS#",
      "#WWWWWWWWWWWWWWWWWS#",
      " #SWWWWWWWWWWWWWWWS#",
      "  #SWWWWWWWWWWWWWSS#",
      "   #SSWWWWWWWWWWSS#",
      "    ##SSWWWWWWWSSS#",
      "      ##SSSSSSSSSS#",
      "        ###########",
      "        #BBBBBBBBB#",
      "        #DDDDDDDWD#",
      "        ###########",
    ]
    let ink: [Character: UInt32] = [
      "#": black, "W": white, "S": KeyboardGameRenderer.inks[0][1],
      "B": KeyboardGameRenderer.inks[4][2], "D": KeyboardGameRenderer.inks[7][1],
    ]
    for (v, row) in sprite.enumerated() {
      for (u, ch) in row.enumerated() {
        if let color = ink[ch] {
          let offset = mirrored ? 2 - u : u - 2
          rect(x + offset * scale, y + v * scale, scale, scale, color)
        }
      }
    }
  }

  mutating func keyboard(
    target: KeyboardGameKey, top: Int, exact: Bool, pressed: KeyboardGameKey? = nil,
    lift: Int? = nil, showFunctionLegends: Bool = true
  ) {
    let region: Set<String>
    if !exact, case .letter(let letter) = target {
      region = KeyboardGameKeyboard.region(for: letter)
    } else {
      region = []
    }
    for key in KeyboardGameKeyboard.keys {
      let matches = key.input == target
      let active: Bool
      if exact {
        active = matches
      } else if case .letter(let letter) = key.input {
        active = region.contains(letter)
      } else {
        active = false
      }
      let down = pressed != nil && key.input == pressed
      keyboardKey(
        key, top: top, active ? .target : down ? .blue : .keyboard, pressed: down,
        showLegend: showFunctionLegends || !key.isFunctionRow)
    }
    if let lift, let key = KeyboardGameKeyboard.keys.first(where: { $0.input == target }) {
      let mirror = key.x > width - 34
      let reach = 6 + lift / 3
      hand(x: key.x + (mirror ? -reach : reach), y: top + key.y + 3 + lift / 2, mirrored: mirror)
    }
  }

  private mutating func keyboardKey(
    _ key: KeyboardGameKeyboard.Key, top: Int, _ style: KeyboardGameCap, pressed: Bool,
    showLegend: Bool
  ) {
    let y = top + key.y
    cap(
      "", x: key.x, y: y, size: key.height, style: style, scale: 1,
      length: key.width, pressed: pressed)
    guard showLegend else { return }
    let travel = keyTravel(key.height)
    let center = y - travel / 2 + (pressed ? travel : 0)
    let ink = style.ink[5]
    switch key.legend {
    case .blank:
      break
    case .text(let label, let shifted):
      if let shifted {
        text(shifted, key.x - 4, center - 2, 1, KeyboardGameRenderer.inks[0][1])
        text(label, key.x + 4, center + 2, 1, ink)
      } else if label.count >= 3 {
        compactText(label, x: key.x, y: center, ink)
      } else {
        text(label, key.x, center, 1, ink)
      }
    case .arrow(let direction):
      keyboardArrow(direction, x: key.x, y: center, ink)
    }
  }

  private mutating func compactText(_ label: String, x: Int, y: Int, _ ink: UInt32) {
    let start = x - (label.count * 4 - 1) / 2
    for (i, character) in label.enumerated() {
      guard let glyph = compactGlyphs[character] else { continue }
      for bit in 0..<15 where glyph & (1 << (14 - bit)) != 0 {
        rect(start + i * 4 + bit % 3, y - 2 + bit / 3, 1, 1, ink)
      }
    }
  }

  private mutating func keyboardArrow(
    _ direction: KeyboardGameArrow, x: Int, y: Int, _ ink: UInt32
  ) {
    for (u, v) in [(0, -2), (-1, -1), (0, -1), (1, -1), (-2, 0), (0, 0), (2, 0), (0, 1), (0, 2)] {
      let dx: Int
      let dy: Int
      switch direction {
      case .up: (dx, dy) = (u, v)
      case .down: (dx, dy) = (u, -v)
      case .left: (dx, dy) = (v, u)
      case .right: (dx, dy) = (-v, u)
      }
      rect(x + dx, y + dy, 1, 1, ink)
    }
  }
}

private func keyTravel(_ size: Int) -> Int {
  max(3, size / 7)
}
