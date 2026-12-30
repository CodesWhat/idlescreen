import CoreText
import Foundation

enum KeyboardGameKeyboard {
  static let rows = ["QWERTYUIOP", "ASDFGHJKL", "ZXCVBNM"]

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
    for letter in "ABCDEFGHIJKLMNOPQRSTUVWXYZ123" {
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
  case blue, quiet, target, filled
  var ink: [UInt32] {
    let p = KeyboardGameRenderer.inks
    switch self {
    case .blue: return [p[4][3], p[4][0], p[7][1], p[7][0], p[4][1], white]
    case .quiet: return [p[4][1], p[7][0], p[5][2], p[5][1], p[4][0], p[0][1]]
    case .target: return [p[1][3], p[1][4], p[1][1], p[1][0], p[1][2], black]
    case .filled: return [white, p[0][2], p[0][0], p[5][3], p[0][1], p[7][0]]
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
    let travel = max(3, size / 7)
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
  mutating func hand(x: Int, y: Int, scale: Int = 1) {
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
        if let color = ink[ch] { rect(x + (u - 2) * scale, y + v * scale, scale, scale, color) }
      }
    }
  }

  mutating func keyboard(
    target: String, intro: Bool, exact: Bool, pressed: String?, lift: Int?
  ) {
    let rows = KeyboardGameKeyboard.rows
    let area = KeyboardGameKeyboard.region(for: target)
    let size = intro ? 28 : 20
    let step = size + 2
    let x0 = 160 - step * 9 / 2
    let y0 = intro ? 54 : 105
    let offsets = [0, step / 4, 3 * step / 4]
    var anchor: (Int, Int)?
    for (i, row) in rows.enumerated() {
      for (j, key) in row.enumerated() {
        let letter = String(key)
        let x = x0 + offsets[i] + j * step
        let y = y0 + step * i
        let active = exact ? letter == target : area.contains(letter)
        let style: KeyboardGameCap = intro || letter == pressed ? .blue : .quiet
        cap(
          letter, x: x, y: y, size: size, style: active ? .target : style, scale: intro ? 2 : 1,
          pressed: letter == pressed)
        if letter == target { anchor = (x, y) }
      }
    }
    cap(
      "", x: 160, y: y0 + step * 3 - size / 8 + (intro ? 0 : 4), size: 3 * size / 4,
      style: intro ? .blue : .quiet, scale: 1, length: 5 * step - 2)
    if let (x, y) = anchor, let lift {
      hand(
        x: x + (intro ? 8 : 5) + lift / 3, y: y + (intro ? 7 : 2) + lift,
        scale: intro ? 2 : 1)
    }
  }

  mutating func arrow(_ direction: KeyboardGameArrow, x: Int, y: Int) {
    for i in -9...9 {
      let delta = abs(i)
      for j in -10...10 where j >= delta - 10 && (delta < 2 || j <= delta - 6) {
        let dx: Int
        let dy: Int
        switch direction {
        case .up: (dx, dy) = (i, j)
        case .down: (dx, dy) = (i, -j)
        case .left: (dx, dy) = (j, i)
        case .right: (dx, dy) = (-j, i)
        }
        rect(x + dx, y + dy, 1, 1, black)
      }
    }
  }
}
