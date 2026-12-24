import Foundation
import simd

/// Which agent a sprite stands for. Claude is the orange spark creature,
/// Codex is the terminal bot.
public enum IdleScreenAgentSpriteKind: String, Equatable, Sendable {
  case claude
  case codex

  public var badgePixels: [[SIMD3<Float>?]] { AgentSpriteLayout.badge(self) }
}

public enum IdleScreenAgentSpriteState: String, Equatable, Sendable {
  case working
  case needsAttention
  case done
  case error
}

/// One agent sprite in the glyph scene. Neutral by default: the renderer
/// configuration carries an empty list and output is unchanged.
///
/// `startedAt` is when the current state began; the renderer derives the pose
/// from the time elapsed since then, so a host never has to push animation
/// frames.
public struct IdleScreenAgentSprite: Equatable, Sendable {
  public var kind: IdleScreenAgentSpriteKind
  public var state: IdleScreenAgentSpriteState
  public var startedAt: Date
  public var reduceMotion: Bool

  public init(
    kind: IdleScreenAgentSpriteKind,
    state: IdleScreenAgentSpriteState,
    startedAt: Date,
    reduceMotion: Bool = false
  ) {
    self.kind = kind
    self.state = state
    self.startedAt = startedAt
    self.reduceMotion = reduceMotion
  }

  /// The most sprites a scene ever draws.
  public static let maximumCount = 2
}

/// One sparse cell change applied after the main scene kernel. The layout is
/// shared byte for byte with the Metal `IdleScreenAgentSpriteOverride`.
///
/// The sprites use mode 0 only, to thin the glyphs around a sprite (a halo).
/// A halo cell keeps its brightness but flips it negative; the fragment stage
/// applies `haloFactor` after the tone floors, so the glyph really clears.
/// Mode 1 replaces brightness, glyph and foreground. Overrides are unique per
/// cell, so the GPU can apply them in parallel with no ordering.
struct AgentSpriteCellOverride: Equatable {
  var cell: UInt32
  var mode: UInt32
  var brightness: Float
  var glyph: Float
  var color: SIMD4<Float>

  /// The single definition of what an override does to one cell. The GPU
  /// kernel mirrors it and the CPU fallback calls it directly.
  func applied(
    brightness sceneBrightness: Float,
    glyph sceneGlyph: Float,
    color sceneColor: SIMD4<Float>
  ) -> (brightness: Float, glyph: Float, color: SIMD4<Float>) {
    if mode == 0 {
      return (-abs(sceneBrightness), sceneGlyph, sceneColor)
    }
    return (brightness, glyph, color)
  }
}

/// A pose of one sprite at one instant. A pure function of
/// (state, elapsed since, column count, reduce motion, seed).
///
/// Position is in scene cells; everything the sprite carries with it (markers,
/// sparkle) is in lattice pixels relative to the sprite, so a pose never
/// depends on the display it is drawn on.
struct AgentSpritePose: Equatable {
  struct Mark: Equatable {
    var name: String
    /// Left edge, in lattice pixels from the sprite's centre line.
    var dx: Int
    /// Bottom edge, in lattice pixels above the ground.
    var bottom: Int
    var color: SIMD3<Float>
  }

  struct Sparkle: Equatable {
    var pattern: [String]
    var dx: Int
    var bottom: Int
  }

  var kind: IdleScreenAgentSpriteKind
  /// Centre column in scene cells, fractional.
  var x: Double
  /// Hop height above the ground, in sprite units.
  var up = 0.0
  /// Rotation in degrees (tipped over = 90).
  var angle = 0.0
  /// 0 or 1 = a foot lifted, 2 = standing on both.
  var frame = 2
  var state: IdleScreenAgentSpriteState = .working
  var brightness = 1.0
  var squash = 1.0
  var marks: [Mark] = []
  var sparkle: Sparkle?
  var visible = true
}

/// One solid rectangle of the sprite layer, in view points from the top-left:
/// `edges` is (left, top, right, bottom) and `color` is final opaque RGBA.
/// The layout is shared byte for byte with the Metal `IdleScreenSpriteQuad`.
/// Edges, not sizes, so two neighbours share one computed value and the
/// rasteriser can never open a seam between them.
struct AgentSpriteQuad: Equatable {
  var edges: SIMD4<Float>
  var color: SIMD4<Float>
}

/// What the sprites contribute to one frame: solid lattice quads, drawn in
/// order with their own instance buffer, and the sparse cell halo that clears
/// the glyph field around them.
struct AgentSpriteLayer: Equatable {
  var quads: [AgentSpriteQuad] = []
  var halo: [AgentSpriteCellOverride] = []

  var isEmpty: Bool { quads.isEmpty && halo.isEmpty }
}

/// Gives every live sprite its entrance, whenever its signal was written.
///
/// A host sets `startedAt` to the signal's creation time, which can be hours
/// before the saver starts. The pose clock instead starts at the later of that
/// and the moment this renderer first saw the sprite, so a finished agent still
/// runs in and then stays on screen until its signal expires or is
/// acknowledged. Identity is (kind, state, startedAt); a sprite that goes away
/// and returns is a new sighting.
struct AgentSpriteClock {
  private struct Key: Hashable {
    var kind: IdleScreenAgentSpriteKind
    var state: IdleScreenAgentSpriteState
    var startedAt: Date
  }

  private var firstSeen: [Key: Date] = [:]

  mutating func resolve(
    _ sprites: [IdleScreenAgentSprite],
    now: Date
  ) -> [IdleScreenAgentSprite] {
    var seen: [Key: Date] = [:]
    let resolved = sprites.map { sprite -> IdleScreenAgentSprite in
      let key = Key(kind: sprite.kind, state: sprite.state, startedAt: sprite.startedAt)
      let first = firstSeen[key] ?? now
      seen[key] = first
      var copy = sprite
      copy.startedAt = max(sprite.startedAt, first)
      return copy
    }
    firstSeen = seen
    return resolved
  }
}

extension IdleScreenAgentSprite {
  /// Whether the sprite is visibly moving at `now`, which is what frame pacing
  /// follows. A reduced-motion or parked sprite holds still. A finished or
  /// failed one moves only through its run-in and fall.
  func isAnimating(at now: Date) -> Bool {
    if reduceMotion { return false }
    switch state {
    case .working, .needsAttention: return true
    case .done, .error: return now.timeIntervalSince(startedAt) < 3
    }
  }

  /// Present rate a moving sprite needs, so run and hop steps stay smooth on
  /// slow patterns.
  static let animatingFramesPerSecond = 30
}

/// Pixel grids, poses and the pixel lattice for the agent sprites.
///
/// Geometry is defined in sprite units, where one lattice pixel is 4 units.
/// Each square samples one authored texel, even during a fall or a hop.
enum AgentSpriteLayout {
  static let terracotta = SIMD3<Float>(217, 119, 87) / 255
  static let codexWhite = SIMD3<Float>(236, 242, 250) / 255
  static let yellow = SIMD3<Float>(255, 214, 64) / 255
  static let mint = SIMD3<Float>(110, 255, 150) / 255
  static let red = SIMD3<Float>(255, 90, 79) / 255
  static let sparkleColor = SIMD3<Float>(255, 250, 220) / 255

  static let designColumns = 100.0
  /// Sprite units per lattice pixel.
  static let unitsPerPixel = 4.0
  /// The most halo cells and quads a frame draws between them.
  static let hardCap = 1_024

  static let workingSpeed = 6.0  // columns per second
  static let runInSpeed = 12.0
  static let spanColumns = 22.0
  static let hopDuration = 0.9
  static let slotSpacing = 30.0

  static let centerParkFraction = 0.5
  /// Camera mode parks off-centre so the sprite does not cover the face.
  static let cameraParkFraction = 0.76

  // MARK: Metrics

  struct Metrics {
    let columns: Int
    /// Grid scale: 1 on grids at least 100 columns wide.
    let scale: Double

    /// `columns` is the width the sprites are laid out in. On one display of a
    /// multi-display scene that is the whole scene's width, so every display
    /// draws the same size.
    init(columns: Int) {
      self.columns = columns
      scale = AgentSpriteLayout.scale(sceneColumns: columns)
    }

    var span: Double { AgentSpriteLayout.spanColumns * scale }
    var spacing: Double { AgentSpriteLayout.slotSpacing * scale }
  }

  static func scale(sceneColumns: Int) -> Double {
    min(1, max(0.4, Double(sceneColumns) / designColumns))
  }

  // MARK: Shapes

  // Each row is one lattice pixel. Dots are transparent, 2 punches through to the scene background.
  private static let spark = [
    "........44..........",
    "...44...41....44....",
    "...411..41...411....",
    "....41444444411.....",
    ".44..444111111...44.",
    ".411441111111114411.",
    "..3111122112211113..",
    "....411221122113....",
    "44441112211221111111",
    "31111551111115511133",
    "....111122221113....",
    "...41111111111113...",
    "..4113311111133113..",
    "..33..33333333..33..",
    "......11....11......",
    "......11....11......",
    ".....4411..4411.....",
    ".....3333..3333.....",
  ].map { Array($0.utf8) }

  private static let terminal = [
    "..........5555..........",
    "..........3553..........",
    "...........33...........",
    "....4444444444444444....",
    "...411111111111111113...",
    "..41133333333333333113..",
    "..41322222222222222313..",
    "334136655666666666631333",
    "514136665566666666631315",
    "514136666556666666631315",
    "314136665566666666631313",
    "334136655666555556631333",
    "..41366666666666666313..",
    "..31133333333333333113..",
    "...331111111111111133...",
    ".....33333333333333.....",
    "......33........33......",
    ".....1111......1111.....",
  ].map { Array($0.utf8) }

  private static let sparkPalette: [SIMD3<Float>] = [
    .zero, terracotta, .zero, SIMD3(162, 62, 49) / 255, SIMD3(255, 175, 115) / 255,
    SIMD3(255, 205, 143) / 255,
  ]
  private static let terminalPalette: [SIMD3<Float>] = [
    .zero, codexWhite, .zero, SIMD3(120, 153, 190) / 255, SIMD3(255, 255, 255) / 255,
    SIMD3(91, 240, 227) / 255, SIMD3(22, 42, 66) / 255,
  ]

  static func badge(_ kind: IdleScreenAgentSpriteKind) -> [[SIMD3<Float>?]] {
    let palette = kind == .claude ? sparkPalette : terminalPalette
    return (kind == .claude ? spark : terminal).map { row in
      row.map { code in
        guard code != UInt8(ascii: "."), code != UInt8(ascii: "2") else { return nil }
        return palette[Int(code - UInt8(ascii: "0"))]
      }
    }
  }

  private static func halfWidth(_ kind: IdleScreenAgentSpriteKind) -> Double {
    kind == .claude ? 40 : 48
  }

  /// Codex deflates when it falls over; Claude tips onto its side.
  private static func fallsBySquash(_ kind: IdleScreenAgentSpriteKind) -> Bool {
    kind == .codex
  }

  private static let pivotY = -36.0

  // MARK: Markers

  private static func markPattern(_ name: String) -> [String] {
    switch name {
    case "!": ["XX", "XX", "XX", "..", "XX"]
    case "check": ["....X", "...XX", "X.XX.", "XXX..", ".X..."]
    default: ["X...X", ".X.X.", "..X..", ".X.X.", "X...X"]  // "x"
    }
  }

  static func markSize(_ name: String) -> (width: Int, height: Int) {
    let pattern = markPattern(name)
    return (pattern[0].count, pattern.count)
  }

  private static let sparkleBig = ["..X..", ".XXX.", "..X.."]
  private static let sparkleSmall = ["X"]

  // MARK: Poses

  private static func legFrame(_ t: Double) -> Int { Int(t * 4) % 2 }

  /// The pose of one sprite. `parkX` is where a parked sprite stands and where a
  /// reduced-motion sprite holds still; `phase` offsets a working run.
  static func pose(
    kind: IdleScreenAgentSpriteKind,
    state: IdleScreenAgentSpriteState,
    elapsed rawElapsed: Double,
    parkX: Double,
    phase: Double = 0,
    reduceMotion: Bool,
    metrics: Metrics,
    seed: UInt64 = 0
  ) -> AgentSpritePose {
    let t = rawElapsed.isFinite ? max(0, rawElapsed) : 0
    let columns = Double(metrics.columns)
    let span = metrics.span
    var pose = AgentSpritePose(kind: kind, x: parkX, state: state)

    if state == .working {
      if reduceMotion { return pose }
      let travel = columns + span
      let raw = t * workingSpeed + phase * travel
      pose.x = raw.truncatingRemainder(dividingBy: travel) - span / 2
      pose.frame = legFrame(t)
      return pose
    }

    let startX = state == .error ? parkX : parkX - 26 * metrics.scale
    let runIn = abs(parkX - startX) / runInSpeed

    if !reduceMotion {
      if t < runIn {
        pose.x = startX + (parkX > startX ? 1 : -1) * runInSpeed * t
        pose.frame = legFrame(t)
        return pose
      }
    }
    let settled = reduceMotion ? 0 : t - runIn

    switch state {
    case .needsAttention:
      if !reduceMotion {
        pose.up = abs(sin(.pi * settled / hopDuration)) * 14
      }
      let on = reduceMotion || settled.truncatingRemainder(dividingBy: 1.2) < 0.85
      if on {
        let size = markSize("!")
        pose.marks.append(
          .init(name: "!", dx: -size.width / 2, bottom: 22, color: yellow))
      }
    case .done:
      pose.marks.append(.init(name: "check", dx: 6, bottom: 20, color: mint))
      if !reduceMotion {
        let spots = [(-12, -5), (14, -2), (-9, 1), (16, -7)]
        let index = (Int(settled * 2.5) + Int(seed % 4)) % 4
        let spot = spots[index]
        let big = Int(settled * 5) % 2 == 1
        pose.sparkle = .init(
          pattern: big ? sparkleBig : sparkleSmall,
          dx: spot.0,
          bottom: 12 - Int((Double(spot.1) * 1.5).rounded())
        )
      }
    case .error:
      let size = markSize("x")
      var k = 1.0
      if !reduceMotion {
        k = min(1, settled / 0.45)
        k = k * k * (3 - 2 * k)
        if settled > 0.6 {
          pose.brightness = Int((settled - 0.6) * 3) % 2 == 0 ? 1 : 0.7
        }
      }
      let top: Double
      if fallsBySquash(kind) {
        pose.squash = 1 - 0.45 * k
        top = 80 - 30 * k
      } else {
        let wobble = reduceMotion ? 0 : 6 * sin(settled * 40) * (1 - k)
        pose.angle = 90 * k + wobble
        top = k < 0.5 ? 74 : 60
      }
      pose.marks.append(
        .init(
          name: "x", dx: -size.width / 2,
          bottom: Int(((top + 6) / unitsPerPixel).rounded(.up)), color: red))
    case .working:
      break
    }
    return pose
  }

  struct Entry: Equatable {
    var kind: IdleScreenAgentSpriteKind
    var state: IdleScreenAgentSpriteState
    var elapsed: Double
    var reduceMotion: Bool
  }

  /// Poses for up to two agents, in draw order.
  ///
  /// Parked agents take slots spaced `spacing` apart around `parkX`; working
  /// agents run in the same lane out of phase. Working agents draw first, so a
  /// runner always passes behind a parked sprite and never over it.
  static func poses(
    entries rawEntries: [Entry],
    columns: Int,
    parkFraction: Double,
    seed: UInt64 = 0
  ) -> [AgentSpritePose] {
    let entries = Array(rawEntries.prefix(IdleScreenAgentSprite.maximumCount))
    guard columns > 0, !entries.isEmpty else { return [] }
    let metrics = Metrics(columns: columns)
    let centre = parkFraction * Double(columns)
    let parked = entries.indices.filter { entries[$0].state != .working }
    let lower = metrics.span / 2
    let upper = Double(columns) - metrics.span / 2

    var results: [(order: Int, pose: AgentSpritePose)] = []
    for (index, entry) in entries.enumerated() {
      var parkX = centre
      var phase = 0.0
      if entry.state == .working {
        phase = entries.count == 1 ? 0 : Double(index) / Double(entries.count)
        if entry.reduceMotion && entries.count > 1 {
          parkX += (Double(index) - Double(entries.count - 1) / 2) * metrics.spacing
        }
      } else if let slot = parked.firstIndex(of: index) {
        parkX += (Double(slot) - Double(parked.count - 1) / 2) * metrics.spacing
      }
      if upper > lower { parkX = min(upper, max(lower, parkX)) }
      let pose = pose(
        kind: entry.kind,
        state: entry.state,
        elapsed: entry.elapsed,
        parkX: parkX,
        phase: phase,
        reduceMotion: entry.reduceMotion,
        metrics: metrics,
        seed: seed
      )
      let order = entry.state == .working && !entry.reduceMotion ? 0 : 1
      results.append((order * 10 + index, pose))
    }
    return results.sorted { $0.order < $1.order }.map(\.pose)
  }

  // MARK: Lattice

  /// One lattice pixel: `column` counts pixels across the whole scene from its
  /// left edge, `level` counts pixels up from the ground.
  struct Pixel: Hashable {
    var column: Int
    var level: Int
  }

  /// The lattice column of a pose's centre line.
  static func centreColumn(_ pose: AgentSpritePose, scale: Double) -> Int {
    Int((pose.x / scale).rounded())
  }

  static func shapePixels(
    _ pose: AgentSpritePose, scale: Double
  ) -> (fill: Set<Pixel>, cut: Set<Pixel>, shades: [Int: Set<Pixel>]) {
    let art = pose.kind == .claude ? spark : terminal
    let half = art[0].count / 2
    let centre = centreColumn(pose, scale: scale)
    let radians = pose.angle * .pi / 180
    let ca = cos(radians)
    let sa = sin(radians)
    let pivot = -pivotY / unitsPerPixel
    let rise = (pose.up / unitsPerPixel).rounded()
    let base = pivot * abs(ca) + Double(half) * abs(sa)
    let reach = Int(ceil(Double(half) * abs(ca) + pivot * abs(sa)))
    var fill = Set<Pixel>()
    var cut = Set<Pixel>()
    var shades: [Int: Set<Pixel>] = [:]
    for level in 0..<Int(ceil(2 * base + rise)) {
      for column in -reach..<reach {
        let x = Double(column) + 0.5
        let y = base - (Double(level) + 0.5 - rise) / pose.squash
        var u = Int(floor(ca * x + sa * y)) + half
        var v = Int(floor(-sa * x + ca * y + pivot))
        guard u >= 0, u < half * 2, v >= 0, v < art.count else { continue }
        if v >= art.count - 3 && pose.frame < 2 {
          let lifted = pose.frame == (u < half ? 1 : 0)
          if lifted { v += 1 }
          if v >= art.count - 2 { u += lifted ? 1 : -1 }
          guard v < art.count, art[v].indices.contains(u) else { continue }
        }
        let code = art[v][u]
        guard code != UInt8(ascii: ".") else { continue }
        let pixel = Pixel(column: centre + column, level: level)
        var shade = Int(code - UInt8(ascii: "0"))
        if pose.kind == .claude {
          if pose.state == .done && v == 9 && (u == 7 || u == 12) { shade = 2 }
          if pose.state == .needsAttention && (v == 10 || v == 11) {
            if (8...11).contains(u) { shade = (9...10).contains(u) ? 2 : 1 }
          }
        }
        if shade == 2 {
          cut.insert(pixel)
        } else {
          fill.insert(pixel)
          shades[shade, default: []].insert(pixel)
        }
      }
    }
    return (fill, cut, shades)
  }

  private static func patternPixels(
    _ rows: [String], centre: Int, dx: Int, bottom: Int
  ) -> Set<Pixel> {
    var pixels = Set<Pixel>()
    for (r, line) in rows.enumerated() {
      for (c, ch) in line.enumerated() where ch == "X" {
        pixels.insert(
          Pixel(column: centre + dx + c, level: bottom + rows.count - 1 - r))
      }
    }
    return pixels
  }

  // MARK: Layer

  /// A grid whose cells are not `width / columns`: the Scroller cuts cells to
  /// whole device pixels, so its last column and row run past the view's edge
  /// and its first cell starts `offsetX` and `offsetY` points before it.
  struct CellGrid: Equatable {
    var cellWidth: Double
    var cellHeight: Double
    var offsetX: Double
    var offsetY: Double
    var sceneColumns: Int
    var originColumn: Int
  }

  /// Where one drawn view sits in the scene, in view points.
  struct Geometry: Equatable {
    var columns: Int
    var rows: Int
    /// The width the sprites are laid out in, and where this view's slice of it
    /// starts, in cells.
    var sceneColumns: Int
    var originColumn: Int
    var width: Double
    var height: Double
    /// Distance from the top of the view to the sprites' feet.
    var groundY: Double
    /// Set when the cells are not the view divided evenly.
    var cellGrid: CellGrid?
    var viewport: IdleScreenRendererViewport = .full

    var cellWidth: Double { cellGrid?.cellWidth ?? width / Double(max(1, columns)) }
    var cellHeight: Double { cellGrid?.cellHeight ?? height / Double(max(1, rows)) }
    /// Points the first cell starts before the view's left and top edges.
    var offsetX: Double { cellGrid?.offsetX ?? 0 }
    var offsetY: Double { cellGrid?.offsetY ?? 0 }
    var scale: Double {
      // Leave headroom for the full hop and marker even in a shallow preview.
      let sceneHeight = height / viewport.height
      // Sized from the scene's horizon, never this view's floor, which differs
      // between displays and moves with the rounded horizon row. That row can
      // round down to half the height (2 or 4 rows) and the tallest marker
      // reaches 27 pixels, so 33 is the smallest divisor that keeps it in view.
      let available = sceneHeight * IdleScreenSceneFramingMask.horizonFraction / 33
      return min(AgentSpriteLayout.scale(sceneColumns: sceneColumns), available / cellWidth)
    }
    /// Side of one lattice pixel, in points.
    var pixel: Double { scale * cellWidth }

    func x(edge column: Int) -> Float {
      Float((Double(column) * scale - Double(originColumn)) * cellWidth - offsetX)
    }

    func y(edge level: Int) -> Float {
      Float(groundY - Double(level) * pixel)
    }
  }

  private struct Item {
    var priority: Int
    var halo: Int?
    var quad: AgentSpriteQuad?
  }

  /// Resolves poses into the sprite layer for one view.
  ///
  /// `sceneBrightness` scales every solid pixel toward the background, so a
  /// dimmed display dims its sprites with it; at 0 nothing is drawn. Past `cap`
  /// halo cells plus quads, the halo goes first, then the sparkle, then the
  /// cut-outs, so the body and its markers survive.
  static func layer(
    poses: [AgentSpritePose],
    geometry: Geometry,
    sceneBrightness: Float = 1,
    background: SIMD3<Float> = .zero,
    cap: Int = hardCap
  ) -> AgentSpriteLayer {
    guard geometry.columns > 0, geometry.rows > 0, geometry.width > 0, geometry.height > 0,
      sceneBrightness > 0
    else { return AgentSpriteLayer() }

    let scale = geometry.scale
    guard scale > 0 else { return AgentSpriteLayer() }
    var items: [Item] = []
    var touched = Set<Int>()
    let stride = 1_000_000

    func solid(_ color: SIMD3<Float>, _ level: Float) -> SIMD4<Float> {
      let k = min(1, max(0, level * sceneBrightness))
      return SIMD4(background + (color - background) * k, 1)
    }
    func edges(_ pixel: Pixel) -> SIMD4<Float> {
      SIMD4(
        geometry.x(edge: pixel.column), geometry.y(edge: pixel.level + 1),
        geometry.x(edge: pixel.column + 1), geometry.y(edge: pixel.level))
    }
    func visible(_ rect: SIMD4<Float>) -> Bool {
      rect.z > 0 && rect.x < Float(geometry.width) && rect.w > 0
        && rect.y < Float(geometry.height)
    }
    // One column of margin, so a neighbouring display's sprite still thins
    // this display's edge cells.
    func nearby(_ rect: SIMD4<Float>) -> Bool {
      let margin = Float(geometry.cellWidth)
      return rect.z > -margin && rect.x < Float(geometry.width) + margin && rect.w > 0
        && rect.y < Float(geometry.height)
    }
    func put(_ pixels: Set<Pixel>, color: SIMD4<Float>, priority: Int) {
      for pixel in pixels.sorted(by: { ($0.level, $0.column) < ($1.level, $1.column) }) {
        let rect = edges(pixel)
        guard visible(rect) else { continue }
        items.append(Item(priority: priority, quad: AgentSpriteQuad(edges: rect, color: color)))
      }
    }
    func touch(_ pixels: Set<Pixel>) {
      let epsilon: Float = 1e-3
      for pixel in pixels {
        let rect = edges(pixel)
        guard nearby(rect) else { continue }
        let offsetX = Float(geometry.offsetX)
        let offsetY = Float(geometry.offsetY)
        let c0 = Int(((rect.x + offsetX) / Float(geometry.cellWidth)).rounded(.down))
        let c1 = Int(((rect.z + offsetX - epsilon) / Float(geometry.cellWidth)).rounded(.down))
        let r0 = Int(((rect.y + offsetY) / Float(geometry.cellHeight)).rounded(.down))
        let r1 = Int(((rect.w + offsetY - epsilon) / Float(geometry.cellHeight)).rounded(.down))
        guard c0 <= c1, r0 <= r1 else { continue }
        for row in r0...r1 {
          for column in c0...c1 {
            touched.insert((row + 1) * stride + (column + 1))
          }
        }
      }
    }

    for pose in poses where pose.visible {
      let centre = centreColumn(pose, scale: scale)
      let (fill, cut, shades) = shapePixels(pose, scale: scale)
      var marks: [(Set<Pixel>, SIMD3<Float>)] = []
      for mark in pose.marks {
        let pixels = patternPixels(
          markPattern(mark.name), centre: centre, dx: mark.dx, bottom: mark.bottom)
        marks.append((pixels, mark.color))
      }
      var sparkle = Set<Pixel>()
      if let spark = pose.sparkle {
        sparkle = patternPixels(spark.pattern, centre: centre, dx: spark.dx, bottom: spark.bottom)
      }
      touch(fill.union(cut))
      for (pixels, _) in marks { touch(pixels) }
      touch(sparkle)

      let palette = pose.kind == .claude ? sparkPalette : terminalPalette
      for shade in shades.keys.sorted() {
        if let pixels = shades[shade] {
          var color = palette[shade]
          if pose.kind == .codex && shade == 5 {
            switch pose.state {
            case .working: break
            case .needsAttention: color = yellow
            case .done: color = mint
            case .error: color = red
            }
          }
          put(pixels, color: solid(color, Float(pose.brightness)), priority: 3)
        }
      }
      put(cut, color: SIMD4(background, 1), priority: 2)
      for (pixels, color) in marks { put(pixels, color: solid(color, 1), priority: 3) }
      put(sparkle, color: solid(sparkleColor, 1), priority: 1)
    }

    // Dilate the touched cells by one so the glyphs beside a sprite thin out.
    var ring = Set<Int>()
    for key in touched {
      let row = key / stride - 1
      let column = key % stride - 1
      for dr in -1...1 {
        for dc in -1...1 {
          let r = row + dr
          let c = column + dc
          if r >= 0, r < geometry.rows, c >= 0, c < geometry.columns {
            ring.insert(r * geometry.columns + c)
          }
        }
      }
    }
    for cell in ring.sorted() { items.append(Item(priority: 0, halo: cell)) }

    if items.count > cap {
      let ranked = items.indices.sorted {
        let (a, b) = (items[$0].priority, items[$1].priority)
        return a != b ? a > b : $0 < $1
      }
      let keep = Set(ranked.prefix(max(0, cap)))
      items = items.indices.filter { keep.contains($0) }.map { items[$0] }
    }

    var result = AgentSpriteLayer()
    for item in items {
      if let quad = item.quad { result.quads.append(quad) }
      if let cell = item.halo {
        result.halo.append(
          AgentSpriteCellOverride(
            cell: UInt32(cell), mode: 0, brightness: haloFactor, glyph: 0, color: .zero))
      }
    }
    return result
  }

  static let haloFactor: Float = 0.10

  /// Entry point used by the renderer. `groundRow` is the row boundary the
  /// feet stand on: the horizon when the scene has one, `rows` for the bottom.
  static func layer(
    sprites: [IdleScreenAgentSprite],
    now: Date,
    columns: Int,
    rows: Int,
    viewSize: (width: Double, height: Double),
    groundRow: Double,
    parkFraction: Double,
    seed: UInt64,
    viewport: IdleScreenRendererViewport = .full,
    sceneBrightness: Double = 1,
    background: SIMD3<Float> = .zero,
    cells: CellGrid? = nil
  ) -> AgentSpriteLayer {
    guard !sprites.isEmpty, sceneBrightness > 0 else { return AgentSpriteLayer() }
    let (sceneColumns, origin) =
      cells.map { ($0.sceneColumns, $0.originColumn) }
      ?? sceneSpan(columns: columns, viewport: viewport)
    let entries = sprites.prefix(IdleScreenAgentSprite.maximumCount).map {
      Entry(
        kind: $0.kind, state: $0.state,
        elapsed: max(0, now.timeIntervalSince($0.startedAt)),
        reduceMotion: $0.reduceMotion)
    }
    let poses = poses(
      entries: entries, columns: sceneColumns, parkFraction: parkFraction, seed: seed)
    let geometry = Geometry(
      columns: columns, rows: rows, sceneColumns: sceneColumns, originColumn: origin,
      width: viewSize.width, height: viewSize.height,
      groundY: groundRow * viewSize.height / Double(max(1, rows)), cellGrid: cells,
      viewport: viewport.normalized)
    return layer(
      poses: poses, geometry: geometry, sceneBrightness: Float(sceneBrightness),
      background: background)
  }

  /// The scene-wide column count and where this display's slice starts in it,
  /// matching how the procedural field maps a viewport onto the scene. A full
  /// viewport is the identity, so a single display is unchanged.
  static func sceneSpan(
    columns: Int,
    viewport: IdleScreenRendererViewport
  ) -> (sceneColumns: Int, origin: Int) {
    guard columns > 0 else { return (columns, 0) }
    let viewport = viewport.normalized
    let sceneColumns = max(columns, Int((Double(columns) / viewport.width).rounded()))
    let origin = Int((viewport.x * Double(sceneColumns)).rounded())
    return (sceneColumns, origin)
  }
}
