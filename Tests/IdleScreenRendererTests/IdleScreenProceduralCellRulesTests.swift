import Testing

@testable import IdleScreenRenderer

@Suite("Procedural cell rules")
struct IdleScreenProceduralCellRulesTests {
  private static let columns = 40
  private static let rows = 30
  private static let cobaltForeground = SIMD3<Float>(0.70, 0.74, 0.82)
  private static let cobaltAccent = SIMD3<Float>(0.231, 0.424, 0.941)

  private func rules(
    palette: String = "Cobalt",
    framing: IdleScreenRendererFraming = .none,
    viewport: IdleScreenRendererViewport = .full,
    sceneSeed: UInt64 = 0,
    sceneBrightness: Double = 1
  ) -> IdleScreenProceduralCellRules {
    IdleScreenProceduralCellRules(
      configuration: .init(
        glyphScale: 0.38, contrast: 0.58, palette: palette, patternRawValue: "terrain",
        viewport: viewport, sceneSeed: sceneSeed, sceneBrightness: sceneBrightness,
        framing: framing),
      columns: Self.columns, rows: Self.rows, glyphCount: 10)
  }

  private func cells(
    _ rules: IdleScreenProceduralCellRules
  ) -> [IdleScreenProceduralCellRules.Cell] {
    (0..<Self.rows).flatMap { row in
      (0..<Self.columns).map { column in
        rules.cell(column: column, row: row, elapsed: 5.5, autoCycleOffset: 0)
      }
    }
  }

  @Test("framing dims the sky and leaves the far ground alone")
  func framing() {
    let framed = rules(framing: .horizon)
    #expect(framed.horizonRow == 18)
    #expect(rules().horizonRow == nil)
    let plain = cells(rules())
    let masked = cells(framed)
    for row in 0..<Self.rows {
      for column in 0..<Self.columns {
        let i = row * Self.columns + column
        if row < 18 {
          #expect(masked[i].brightness <= plain[i].brightness * 0.24 + 1e-6)
          #expect(masked[i].brightness >= plain[i].brightness * 0.10 - 1e-6)
        } else if row >= 26 {
          #expect(masked[i] == plain[i])
        }
      }
    }
    #expect(masked != plain)
  }

  @Test("a horizon outside this display's slice draws no line")
  func horizonOutOfView() {
    let upper = IdleScreenRendererViewport(x: 0, y: 0.5, width: 1, height: 0.5)
    #expect(rules(framing: .horizon, viewport: upper).horizonRow == nil)
  }

  @Test("the accent applies inside its band, and only for a palette that has one")
  func accent() {
    let cobalt = cells(rules())
    let inBand = cobalt.filter { $0.brightness >= 0.80 && $0.brightness <= 0.905 }
    let outside = cobalt.filter { $0.brightness < 0.80 || $0.brightness > 0.905 }
    #expect(!inBand.isEmpty && !outside.isEmpty)
    #expect(inBand.allSatisfy { $0.foreground == Self.cobaltAccent })
    #expect(outside.allSatisfy { $0.foreground == Self.cobaltForeground })
    #expect(
      cells(rules(palette: "Phosphor")).allSatisfy {
        $0.foreground == SIMD3<Float>(0.28, 1, 0.38)
      })
  }

  @Test("a partial viewport and a scene seed each change the cells")
  func viewportAndSeed() {
    let plain = cells(rules())
    let right = IdleScreenRendererViewport(x: 0.5, y: 0, width: 0.5, height: 1)
    #expect(cells(rules(viewport: right)) != plain)
    #expect(cells(rules(sceneSeed: 7)) != plain)
  }

  @Test("scene brightness scales cells and colours")
  func sceneBrightness() {
    let full = cells(rules())
    let half = cells(rules(sceneBrightness: 0.5))
    for (dim, bright) in zip(half, full) {
      #expect(abs(dim.brightness - bright.brightness * 0.5) < 1e-6)
      #expect(dim.glyphIndex == bright.glyphIndex)
    }
    #expect(rules(sceneBrightness: 0.5).foreground == Self.cobaltForeground * 0.5)
    #expect(rules(sceneBrightness: 0.5).background == SIMD3<Float>(0.008, 0.01, 0.0175))
  }
}
