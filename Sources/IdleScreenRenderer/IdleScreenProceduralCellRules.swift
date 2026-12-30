import Foundation
import simd

/// The CPU rules that turn a procedural pattern into glyph cells: contrast,
/// horizon framing, palette and accent. Build one per frame; the renderer's CPU
/// fill and Studio's cell loupe both evaluate cells through it.
public struct IdleScreenProceduralCellRules: Sendable {
  public struct Cell: Equatable, Sendable {
    public let brightness: Float
    public let glyphIndex: Int
    public let foreground: SIMD3<Float>

    public init(brightness: Float, glyphIndex: Int, foreground: SIMD3<Float>) {
      self.brightness = brightness
      self.glyphIndex = glyphIndex
      self.foreground = foreground
    }
  }

  public let background: SIMD3<Float>
  public let foreground: SIMD3<Float>
  /// The horizon in this grid's row coordinates, when the scene is framed and
  /// the horizon is in view.
  public let horizonRow: Float?
  /// Palettes without an accent draw the horizon line in foreground.
  public let horizonLineColor: SIMD3<Float>

  private let configuration: IdleScreenRendererConfiguration
  private let columns: Int
  private let rows: Int
  private let glyphCount: Int
  private let contrast: Float
  private let framing: Bool
  private let maskHorizonRow: Float
  private let sceneOriginRow: Int
  private let accent: SIMD3<Float>?

  public init(
    configuration: IdleScreenRendererConfiguration,
    columns: Int,
    rows: Int,
    glyphCount: Int
  ) {
    self.configuration = configuration
    self.columns = columns
    self.rows = rows
    self.glyphCount = glyphCount
    contrast = Float(0.6 + max(0, min(1, configuration.contrast)) * 1.6)
    framing = configuration.framing == .horizon
    maskHorizonRow = IdleScreenSceneFramingMask.horizonRow(
      viewport: configuration.viewport,
      columns: columns,
      rows: rows
    )
    sceneOriginRow =
      configuration.viewport.coordinate(
        column: 0, row: 0, columns: columns, rows: rows
      ).row
    let colors = configuration.paletteColors
    background = colors.background
    foreground = colors.foreground
    accent = colors.hasAccent ? colors.accent : nil
    horizonRow =
      framing && maskHorizonRow > 0 && maskHorizonRow <= Float(rows)
      ? maskHorizonRow : nil
    horizonLineColor =
      colors.background
      + (colors.accent - colors.background) * Float(configuration.sceneBrightness)
  }

  public func cell(
    column: Int,
    row: Int,
    elapsed: TimeInterval,
    autoCycleOffset: TimeInterval
  ) -> Cell {
    let sample = IdleScreenProceduralPatterns.cellSample(
      patternRawValue: configuration.patternRawValue,
      settings: configuration.proceduralSettings,
      column: column,
      row: row,
      columns: columns,
      rows: rows,
      glyphCount: glyphCount,
      time: elapsed,
      viewport: configuration.viewport,
      sceneSeed: configuration.sceneSeed,
      sceneBrightness: 1,
      autoCycleOffset: autoCycleOffset
    )
    var brightness = sample.brightness
    var glyphIndex = sample.glyphIndex
    let sourceBrightness = brightness
    brightness = min(
      1,
      max(0, (brightness - 0.5) * contrast + 0.5)
    )
    if framing {
      let mask = IdleScreenSceneFramingMask.mask(
        row: row, horizonRow: maskHorizonRow, originRow: sceneOriginRow)
      brightness *= mask
      // A glyph picked by brightness follows the mask; a shuffled glyph
      // (matrix rain) is left alone.
      if glyphIndex == Int(sourceBrightness * Float(glyphCount - 1)) {
        glyphIndex = min(
          glyphCount - 1,
          Int(sourceBrightness * mask * Float(glyphCount - 1))
        )
      }
    }
    var cellForeground = foreground
    if let accent, IdleScreenSceneFramingMask.isAccent(brightness) {
      cellForeground = accent
    }
    brightness *= Float(configuration.sceneBrightness)
    return Cell(brightness: brightness, glyphIndex: glyphIndex, foreground: cellForeground)
  }
}
