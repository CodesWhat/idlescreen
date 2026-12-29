import CoreGraphics
import Foundation
import Testing

@testable import IdleScreenRenderer

@Suite("Demo scroller")
struct DemoScrollerTests {
  typealias Scroller = IdleScreenDemoScroller

  static let vga: [[UInt8]] = [
    [0x00, 0x00, 0x00], [0x00, 0x00, 0xAA], [0x00, 0xAA, 0x00], [0x00, 0xAA, 0xAA],
    [0xAA, 0x00, 0x00], [0xAA, 0x00, 0xAA], [0xAA, 0x55, 0x00], [0xAA, 0xAA, 0xAA],
    [0x55, 0x55, 0x55], [0x55, 0x55, 0xFF], [0x55, 0xFF, 0x55], [0x55, 0xFF, 0xFF],
    [0xFF, 0x55, 0x55], [0xFF, 0x55, 0xFF], [0xFF, 0xFF, 0x55], [0xFF, 0xFF, 0xFF],
  ]

  static func hash(_ frame: Scroller.Frame) -> UInt64 {
    var value: UInt64 = 0xcbf2_9ce4_8422_2325
    for index in frame.indices {
      value = (value ^ UInt64(index)) &* 0x0000_0100_0000_01b3
    }
    return value
  }

  @Test("the palette is exactly the standard 16 VGA colours")
  func vgaPalette() {
    #expect(Scroller.palette.count == 16)
    #expect(Scroller.palette.map { [$0.x, $0.y, $0.z] } == Self.vga)
    #expect(Set(Scroller.palette.map { [$0.x, $0.y, $0.z] }).count == 16)
  }

  @Test("every rendered pixel is one of the 16 palette colours")
  func onlyPaletteColours() {
    let allowed = Set(
      Scroller.palette.map {
        SIMD4<Float>(Float($0.x) / 255, Float($0.y) / 255, Float($0.z) / 255, 1)
      }.map { [$0.x, $0.y, $0.z] })
    for (columns, rows) in [(192, 108), (320, 180), (64, 36)] {
      for time in [0.0, 1.3, 7.9, 61.2] {
        let frame = Scroller.frame(columns: columns, rows: rows, time: time, text: "12:34")
        #expect(frame.indices.count == columns * rows)
        for index in Set(frame.indices) {
          #expect(index < 16)
          let color = Scroller.color(forIndex: index)
          #expect(allowed.contains([color.x, color.y, color.z]))
        }
      }
    }
    #expect(Scroller.color(forIndex: 200) == Scroller.color(forIndex: Scroller.fieldIndex))
  }

  @Test("the field is flat and letters, shadows and field use palette entries")
  func fieldIsFlat() {
    let frame = Scroller.frame(columns: 192, rows: 108, time: 0, text: "")
    #expect(frame.indices.allSatisfy { $0 == Scroller.fieldIndex })
    #expect(Scroller.fieldIndex == 7)
  }

  @Test("adjacent letters take different hues from the palette ring")
  func adjacentHuesDiffer() {
    let ring = Scroller.hueRing
    #expect(ring.count >= 3)
    #expect(Set(ring).count == ring.count)
    for index in ring.indices {
      #expect(ring[index] != ring[(index + 1) % ring.count])
    }
    let frame = Scroller.frame(
      columns: 192, rows: 108, time: 0, text: "IIII", reduceMotion: true)
    let hues = Set(frame.indices).intersection(ring)
    #expect(hues.count == 4)
  }

  @Test("hues rotate in discrete palette steps")
  func hueRotation() {
    let a = Scroller.frame(columns: 192, rows: 108, time: 0, text: "II", reduceMotion: false)
    let b = Scroller.frame(columns: 192, rows: 108, time: 0.5, text: "II", reduceMotion: false)
    #expect(Set(a.indices).isSubset(of: Set(0..<16)))
    #expect(a != b)
  }

  @Test("every shadow pixel is hard black, one font pixel down and right of a letter pixel")
  func dropShadow() {
    for (columns, rows) in [(192, 108), (96, 48)] {
      let offset = Scroller.blockSize(rows: rows)
      let frame = Scroller.frame(
        columns: columns, rows: rows, time: 0, text: "HI", reduceMotion: true)
      var shadowCount = 0
      for row in 0..<rows {
        for column in 0..<columns
        where frame.index(column: column, row: row) == Scroller.shadowColor {
          shadowCount += 1
          let source = frame.index(column: column - offset, row: row - offset)
          #expect(source != Scroller.fieldIndex && source != Scroller.shadowColor)
        }
      }
      #expect(shadowCount > 0)
    }
    func sum(_ index: UInt8) -> Int {
      Int(Scroller.palette[Int(index)].x) + Int(Scroller.palette[Int(index)].y)
        + Int(Scroller.palette[Int(index)].z)
    }
    #expect(Scroller.shadowColor == 0)
    #expect(sum(Scroller.shadowColor) < sum(Scroller.fieldIndex))
    for hue in Scroller.hueRing {
      #expect(sum(Scroller.highlightIndex(for: hue)) > sum(hue))
      #expect(hue != Scroller.fieldIndex && hue != Scroller.shadowColor)
    }
  }

  @Test("letters carry a bright bevel on their top-left edge")
  func bevel() {
    let frame = Scroller.frame(
      columns: 192, rows: 108, time: 0, text: "HI", reduceMotion: true)
    let highlights = Set(Scroller.hueRing.map(Scroller.highlightIndex(for:)))
    let present = Set(frame.indices).intersection(highlights)
    #expect(present.count == 2)
    for row in 0..<108 {
      for column in 0..<192 {
        let value = frame.index(column: column, row: row)
        guard highlights.contains(value) else { continue }
        // A bevel pixel sits on the edge: the pixel above or left is not letter.
        let above = frame.index(column: column, row: row - 1)
        let left = frame.index(column: column - 1, row: row)
        let isLetter = { (v: UInt8) in v != Scroller.fieldIndex && v != Scroller.shadowColor }
        #expect(!isLetter(above) || !isLetter(left))
      }
    }
  }

  @Test("reduce motion is static across time and centred")
  func reduceMotionIsStatic() {
    let first = Scroller.frame(
      columns: 192, rows: 108, time: 0, text: "12:34", reduceMotion: true)
    for time in [0.4, 3.0, 99.9, 12_345.6, .infinity, .nan, -4] {
      #expect(
        Scroller.frame(
          columns: 192, rows: 108, time: time, text: "12:34", reduceMotion: true) == first)
    }
    var minX = Int.max
    var maxX = Int.min
    for row in 0..<108 {
      for column in 0..<192 where first.index(column: column, row: row) != Scroller.fieldIndex {
        minX = min(minX, column)
        maxX = max(maxX, column)
      }
    }
    // Centred within a letter's shear and shadow allowance.
    #expect(abs((minX + maxX) / 2 - 96) <= 12)
    #expect(minX >= 0 && maxX <= 191)
  }

  @Test("motion changes the frame and the text scrolls right to left")
  func motion() {
    let a = Scroller.frame(columns: 192, rows: 108, time: 1, text: "12:34")
    let b = Scroller.frame(columns: 192, rows: 108, time: 2, text: "12:34")
    #expect(a != b)
    func leftmost(_ frame: Scroller.Frame) -> Int? {
      for column in 0..<frame.columns {
        for row in 0..<frame.rows where frame.index(column: column, row: row) != Scroller.fieldIndex
        {
          return column
        }
      }
      return nil
    }
    // One short step: the leading edge only ever moves left until a copy wraps.
    let early = Scroller.frame(columns: 640, rows: 108, time: 0.1, text: "A")
    let later = Scroller.frame(columns: 640, rows: 108, time: 0.2, text: "A")
    let first = leftmost(early)
    let second = leftmost(later)
    #expect(first != nil && second != nil)
    if let first, let second { #expect(second < first) }
  }

  @Test("empty, long, odd and degenerate input never traps")
  func robustLayout() {
    let long = String(repeating: "THE QUICK BROWN FOX! ", count: 80)
    let odd = "héllo wörld ☃ \n\t\u{0}lowercase 0-9 .:!-"
    for text in ["", " ", "A", long, odd] {
      for (columns, rows) in [(1, 1), (7, 3), (192, 108), (640, 360), (3, 500)] {
        for time in stride(from: 0.0, through: 200.0, by: 13.7) {
          for reduce in [false, true] {
            let frame = Scroller.frame(
              columns: columns, rows: rows, time: time, text: text, reduceMotion: reduce)
            #expect(frame.indices.count == columns * rows)
          }
        }
      }
    }
    for time in [-1.0, .infinity, -.infinity, .nan, 1e15] {
      #expect(
        Scroller.frame(columns: 192, rows: 108, time: time, text: long).indices.count == 192 * 108)
    }
    for (columns, rows) in [(0, 0), (-3, 5), (5, -3), (100_000, 4)] {
      #expect(Scroller.frame(columns: columns, rows: rows, time: 1, text: "A").indices.isEmpty)
    }
  }

  @Test("lowercase draws as uppercase and unsupported characters draw blank")
  func textNormalisation() {
    let upper = Scroller.frame(columns: 192, rows: 108, time: 3, text: "ABC")
    #expect(Scroller.frame(columns: 192, rows: 108, time: 3, text: "abc") == upper)
    let blank = Scroller.frame(columns: 192, rows: 108, time: 3, text: "☃☃☃")
    #expect(blank == Scroller.frame(columns: 192, rows: 108, time: 3, text: "   "))
    #expect(blank.indices.allSatisfy { $0 == Scroller.fieldIndex })
  }

  @Test("every supported character has a glyph with at least one lit pixel")
  func fontCoverage() {
    for character in "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789:.!-" {
      let glyph = Scroller.BitmapFont.glyph(for: character)
      #expect(glyph.rows.count == 7, "\(character)")
      #expect(glyph.rows.contains { $0 != 0 }, "\(character)")
      #expect(glyph.rows.allSatisfy { $0 < 32 }, "\(character)")
    }
    #expect(Scroller.BitmapFont.glyph(for: " ").rows.allSatisfy { $0 == 0 })
  }

  @Test("pixel scale is a whole number and shared across a panorama")
  func integerScale() {
    #expect(Scroller.pixelScale(sceneHeight: 0) == 1)
    #expect(Scroller.pixelScale(sceneHeight: .nan) == 1)
    #expect(Scroller.pixelScale(sceneHeight: 50) == 1)
    #expect(Scroller.pixelScale(sceneHeight: 1080) == 10)
    #expect(Scroller.pixelScale(sceneHeight: 2160) == 20)
    let size = CGSize(width: 1920, height: 1080)
    let full = Scroller.sceneLayout(for: size, viewport: .full)
    #expect(full.columns == 192 && full.rows == 108)
    #expect(full.originColumn == 0 && full.originRow == 0)
    let left = IdleScreenRendererViewport(x: 0, y: 0, width: 0.5, height: 1)
    let right = IdleScreenRendererViewport(x: 0.5, y: 0, width: 0.5, height: 1)
    let a = Scroller.sceneLayout(for: size, viewport: left)
    let b = Scroller.sceneLayout(for: size, viewport: right)
    #expect(a.sceneColumns == b.sceneColumns && a.sceneRows == b.sceneRows)
    #expect(a.originColumn + a.columns == b.originColumn)
    let tiny = Scroller.sceneLayout(for: .zero, viewport: .full)
    #expect(tiny.columns >= 1 && tiny.rows >= 1)
  }

  @Test("a longest phrase under Reduce Motion fits a finer grid; short phrases keep theirs")
  func reduceMotionLongPhraseFits() throws {
    let size = CGSize(width: 1920, height: 1080)
    let text = String(repeating: "W", count: 32)
    let need = Scroller.stillTextCells(characterCount: 32)
    #expect(need > 192)

    // Before: the usual grid is too narrow and both ends clip.
    let coarse = Scroller.sceneLayout(for: size, viewport: .full)
    #expect(coarse.sceneColumns == 192)
    let clipped = Scroller.frame(
      columns: coarse.sceneColumns, rows: coarse.sceneRows, time: 0, text: text,
      reduceMotion: true)
    #expect(Self.inkExtent(clipped).first == 0)

    let layout = Scroller.sceneLayout(for: size, viewport: .full, minimumSceneColumns: need)
    #expect(layout.sceneColumns >= need)
    let frame = Scroller.frame(
      columns: layout.sceneColumns, rows: layout.sceneRows, time: 0, text: text,
      reduceMotion: true)
    let ink = Self.inkExtent(frame)
    let block = Scroller.blockSize(rows: layout.sceneRows)
    let origin = (layout.sceneColumns - need) / 2
    #expect(block >= 1)
    #expect(origin >= 0)
    #expect(origin + need <= layout.sceneColumns)
    let inkFirst = try #require(ink.first)
    let inkLast = try #require(ink.last)
    #expect(inkFirst >= 0 && inkLast < layout.sceneColumns)
    #expect(inkFirst > 0 && inkLast < layout.sceneColumns - 1)

    // A short phrase already fits, so its layout is the same as before.
    let shortNeed = Scroller.stillTextCells(characterCount: 5)
    #expect(shortNeed <= 192)
    #expect(
      Scroller.sceneLayout(for: size, viewport: .full, minimumSceneColumns: shortNeed)
        == coarse)
    #expect(Scroller.sceneLayout(for: size, viewport: .full, minimumSceneColumns: 0) == coarse)

    // Displays still share one scene when the grid gets finer.
    let left = IdleScreenRendererViewport(x: 0, y: 0, width: 0.5, height: 1)
    let right = IdleScreenRendererViewport(x: 0.5, y: 0, width: 0.5, height: 1)
    let a = Scroller.sceneLayout(
      for: CGSize(width: 960, height: 1080), viewport: left, minimumSceneColumns: need)
    let b = Scroller.sceneLayout(
      for: CGSize(width: 960, height: 1080), viewport: right, minimumSceneColumns: need)
    #expect(a.sceneColumns == b.sceneColumns && a.sceneColumns >= need)
    #expect(a.originColumn + a.columns == b.originColumn)
  }

  /// First and last columns that hold any non-field pixel.
  static func inkExtent(_ frame: Scroller.Frame) -> [Int] {
    var first = Int.max
    var last = Int.min
    for row in 0..<frame.rows {
      for column in 0..<frame.columns
      where frame.index(column: column, row: row) != Scroller.fieldIndex {
        first = min(first, column)
        last = max(last, column)
      }
    }
    return [first, last]
  }

  @Test("an uneven panorama split shares one scene and tiles it with no seam")
  func unevenSplitSharesScene() {
    let left = IdleScreenRendererViewport(x: 0, y: 0, width: 1505.0 / 3425, height: 1)
    let right = IdleScreenRendererViewport(
      x: 1505.0 / 3425, y: 0, width: 1920.0 / 3425, height: 1)
    let a = Scroller.sceneLayout(for: CGSize(width: 1505, height: 1080), viewport: left)
    let b = Scroller.sceneLayout(for: CGSize(width: 1920, height: 1080), viewport: right)
    #expect(a.sceneColumns == b.sceneColumns && a.sceneRows == b.sceneRows)
    #expect(a.cellPixels == b.cellPixels)
    #expect((342...343).contains(a.sceneColumns))
    #expect(a.originColumn == 0)
    // Cells keep their whole size, so a slice no longer ends on a cell edge.
    // The right display's first pixel sits exactly where the left one's last
    // pixel ends, and its slice reaches the end of the scene.
    #expect(b.originColumn * b.cellPixels + b.offsetX == 1505)
    #expect(a.columns * a.cellPixels >= 1505)
    #expect(b.originColumn + b.columns == b.sceneColumns)
  }

  /// Where the renderer puts column `column`'s left edge, in the display's own
  /// device pixels, through the same helpers `prepareInstances` and
  /// `fillScrollerInstances` use.
  static func deviceEdge(
    _ layout: Scroller.SceneLayout, _ column: Int, width: Double, backing: Double
  ) -> Float {
    Scroller.deviceEdge(
      column: column, layout: layout, viewDevicePixels: SIMD2(width * backing, 1080 * backing))
  }

  @Test("cells are whole device pixels, so spacing never drifts at any width or scale")
  func noCumulativeDrift() {
    let widths: [Double] = [800, 1280, 1440, 1505, 1512, 1728, 1920, 2056, 2560, 3008, 3425]
    let scales: [Double] = [1, 1.5, 2, 3]
    for width in widths {
      for backing in scales {
        let size = CGSize(width: width, height: 1080)
        let layout = Scroller.sceneLayout(for: size, viewport: .full, backingScale: backing)
        let tag = "\(width) @ \(backing)x"
        let cell = Double(layout.cellPixels)
        let ideal = Double(Scroller.pixelScale(sceneHeight: 1080)) * backing

        // The cell is a whole number of device pixels within one pixel of the
        // size the layout aims for.
        #expect(layout.cellPixels >= 1, "\(tag)")
        #expect(abs(cell - ideal) <= 1, "\(tag): cell \(cell) vs \(ideal)")
        #expect(layout.offsetX == 0 && layout.offsetY == 0, "\(tag)")

        // Every column's device edge is a whole pixel, exactly one cell from
        // the next. Nothing accumulates, whatever the width or scale.
        let first = Self.deviceEdge(layout, 0, width: width, backing: backing)
        // Float arithmetic leaves a few thousandths of a pixel, far below
        // anything the rasteriser shows; a wrong extent or origin is off by
        // whole pixels.
        let tolerance: Float = 0.01
        #expect(abs(first + Float(layout.offsetX)) < tolerance, "\(tag)")
        for column in 0...layout.columns {
          let edge = Self.deviceEdge(layout, column, width: width, backing: backing)
          #expect(abs(edge - edge.rounded()) < tolerance, "\(tag) column \(column): \(edge)")
          #expect(
            abs(edge - first - Float(column * layout.cellPixels)) < tolerance,
            "\(tag) column \(column): \(edge)")
        }

        // The grid covers the display and overshoots it by less than one cell.
        let displayPixels = Int((width * backing).rounded())
        let covered = layout.columns * layout.cellPixels
        #expect(covered >= displayPixels, "\(tag)")
        #expect(covered - displayPixels < layout.cellPixels, "\(tag)")
        let displayRows = Int((1080 * backing).rounded())
        #expect(layout.rows * layout.cellPixels >= displayRows, "\(tag)")
        #expect(layout.rows * layout.cellPixels - displayRows < layout.cellPixels, "\(tag)")
      }
    }
  }

  @Test("the old stretched grid drifted; the pixel-snapped grid doesn't")
  func stretchedGridWouldDrift() {
    // 1505 points at scale 10 is 150.5 cells. The old layout rounded to 151
    // columns and stretched them over the display, so each cell was 9.967
    // points and the last letter sat 0.3% off where its neighbours predict.
    let size = CGSize(width: 1505, height: 1080)
    let layout = Scroller.sceneLayout(for: size, viewport: .full)
    let stretched = size.width / 151
    #expect(stretched != Double(layout.cellPixels))
    #expect(layout.cellPixels == 10)
    #expect(layout.columns == 151)
    // Now the 151st column starts at exactly 1500 device pixels.
    #expect(abs(Self.deviceEdge(layout, 150, width: 1505, backing: 1) - 1500) < 0.01)
  }

  @Test("a display's slice starts on the shared scene coordinate at any backing scale")
  func sliceOffsetsAreWholePixels() {
    for backing in [1.0, 2.0, 3.0] {
      let left = IdleScreenRendererViewport(x: 0, y: 0, width: 1505.0 / 3425, height: 1)
      let right = IdleScreenRendererViewport(
        x: 1505.0 / 3425, y: 0, width: 1920.0 / 3425, height: 1)
      let a = Scroller.sceneLayout(
        for: CGSize(width: 1505, height: 1080), viewport: left, backingScale: backing)
      let b = Scroller.sceneLayout(
        for: CGSize(width: 1920, height: 1080), viewport: right, backingScale: backing)
      #expect(a.sceneColumns == b.sceneColumns, "\(backing)x")
      #expect(b.offsetX >= 0 && b.offsetX < b.cellPixels, "\(backing)x")
      let edge = Int((1505 * backing).rounded())
      #expect(b.originColumn * b.cellPixels + b.offsetX == edge, "\(backing)x")
      #expect(b.originColumn + b.columns == b.sceneColumns, "\(backing)x")
    }
  }

  @Test("bad backing scales fall back to 1")
  func badBackingScale() {
    let size = CGSize(width: 1920, height: 1080)
    let base = Scroller.sceneLayout(for: size, viewport: .full)
    for bad in [0.0, -2.0, .nan, .infinity] {
      #expect(Scroller.sceneLayout(for: size, viewport: .full, backingScale: bad) == base)
    }
  }

  @Test("an oversize scene reads as field rather than trapping")
  func oversizeFrameIsSafe() {
    let frame = Scroller.frame(columns: 9000, rows: 10, time: 0, text: "HI")
    #expect(frame.index(column: 0, row: 0) == Scroller.fieldIndex)
  }

  @Test("a 24-hour clock is zero-padded HH:MM")
  func clockText() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
    let date = Date(timeIntervalSince1970: 1_700_000_000 + 7 * 3600 + 5 * 60 - 22 * 3600)
    let locale = Locale(identifier: "en_GB")
    let text = Scroller.clockText(at: date, calendar: calendar, locale: locale)
    #expect(text.count == 5)
    #expect(text[text.index(text.startIndex, offsetBy: 2)] == ":")
    #expect(
      Scroller.clockText(
        at: Date(timeIntervalSince1970: 0), calendar: calendar, locale: locale) == "00:00")
  }

  @Test(
    "the clock follows the locale's hour cycle",
    arguments: [
      ("en_GB", 14, "14:05"), ("en_GB", 2, "02:05"), ("en_US", 14, "2:05"), ("en_US", 2, "2:05"),
      ("en_US", 0, "12:05"), ("en_US", 12, "12:05"), ("en_US", 23, "11:05"),
      ("en_US@hours=h11", 0, "12:05"), ("en_US@hours=h11", 12, "12:05"),
      ("en_US@hours=h24", 0, "00:05"), ("en_US@hours=h23", 14, "14:05"),
    ])
  func clockHourCycle(identifier: String, hour: Int, expected: String) throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
    let date = Date(timeIntervalSince1970: TimeInterval(hour * 3600 + 5 * 60))
    #expect(
      Scroller.clockText(at: date, calendar: calendar, locale: Locale(identifier: identifier))
        == expected)
  }

  // Goldens captured from this implementation. Any layout, font, wave, palette
  // or shadow change must update them on purpose.
  struct Case {
    let name: String
    let columns: Int
    let rows: Int
    let time: Double
    let text: String
    let reduce: Bool
  }
  static let cases: [Case] = [
    .init(name: "192x108-t0", columns: 192, rows: 108, time: 0, text: "12:34", reduce: false),
    .init(name: "192x108-t2.5", columns: 192, rows: 108, time: 2.5, text: "12:34", reduce: false),
    .init(name: "192x108-t37.2", columns: 192, rows: 108, time: 37.2, text: "12:34", reduce: false),
    .init(name: "320x180-t0", columns: 320, rows: 180, time: 0, text: "12:34", reduce: false),
    .init(name: "320x180-t11.1", columns: 320, rows: 180, time: 11.1, text: "12:34", reduce: false),
    .init(name: "96x48-t4", columns: 96, rows: 48, time: 4, text: "23:59", reduce: false),
    .init(name: "192x108-reduce", columns: 192, rows: 108, time: 9, text: "12:34", reduce: true),
    .init(name: "320x180-reduce", columns: 320, rows: 180, time: 9, text: "12:34", reduce: true),
  ]
  static let expected: [String: UInt64] = [
    "192x108-t0": 0x6c9b_a537_89ce_ea9d,
    "192x108-t2.5": 0xa1c1_c733_c3f9_9fd6,
    "192x108-t37.2": 0x4706_f330_c0a7_1df9,
    "320x180-t0": 0xe724_4367_06e7_46fd,
    "320x180-t11.1": 0x600f_47bf_59a0_dd3f,
    "96x48-t4": 0x7a92_ccf7_c428_cab1,
    "192x108-reduce": 0x20b0_14aa_bf4d_12a9,
    "320x180-reduce": 0x63c5_3667_d80b_6ea5,
  ]

  @Test func framesMatchTheCapturedGoldens() {
    var mismatches: [String] = []
    for item in Self.cases {
      let hash = Self.hash(
        Scroller.frame(
          columns: item.columns, rows: item.rows, time: item.time, text: item.text,
          reduceMotion: item.reduce))
      if Self.expected[item.name] != hash {
        mismatches.append("\(item.name) \(String(hash, radix: 16))")
      }
    }
    #expect(mismatches.isEmpty, "pixel drift in \(mismatches)")
  }

  @Test("a mismatched drawable height gives rows their own backing scale")
  func verticalBackingScale() {
    let size = CGSize(width: 1920, height: 1080)
    let layout = Scroller.sceneLayout(
      for: size, viewport: .full, backingScale: 2, backingScaleY: 2.004)
    let device = SIMD2(1920.0 * 2, 1080.0 * 2.004)
    let extent = Scroller.cellExtent(layout: layout, viewDevicePixels: device)
    #expect(abs(Double(extent.y) * device.y - Double(layout.cellPixels)) < 0.01)
    #expect(layout.rows * layout.cellPixels >= Int(device.y.rounded()))
    #expect(
      Scroller.sceneLayout(for: size, viewport: .full, backingScale: 2, backingScaleY: 2)
        == Scroller.sceneLayout(for: size, viewport: .full, backingScale: 2))
  }
}
