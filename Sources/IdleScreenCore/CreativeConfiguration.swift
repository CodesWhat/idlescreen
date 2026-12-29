import Foundation

/// A camera-independent animation available to both the Studio preview and
/// the screen saver renderer.
///
/// Raw values intentionally match the previous IdleScreen configuration so a
/// future schema migration can preserve a user's selected pattern verbatim.
public enum IdleScreenCreativePattern: String, Codable, CaseIterable,
  Equatable, Identifiable, Sendable
{
  case autoCycle
  case topograph
  case perlin
  case plasma
  case sweep
  case matrixRain
  case rainbowCycle
  case fireEffect
  case ripple
  case voronoi
  case warp
  case staticNoise
  case pulse
  case dvdBounce
  case metaballs
  case starfield
  case spiral
  case terrain
  case rainOnGlass
  case aurora
  case pixelMaterials
  case aquarium
  case demoScroller

  public var id: String { rawValue }

  public var displayName: String {
    switch self {
    case .autoCycle: return "Auto Cycle"
    case .topograph: return "Topograph"
    case .perlin: return "Perlin Noise"
    case .plasma: return "Plasma"
    case .sweep: return "Sweep"
    case .matrixRain: return "Rain"
    case .rainbowCycle: return "Rainbow Cycle"
    case .fireEffect: return "Fire Effect"
    case .ripple: return "Ripple"
    case .voronoi: return "Voronoi"
    case .warp: return "Warp"
    case .staticNoise: return "Static"
    case .pulse: return "Pulse"
    case .dvdBounce: return "DVD Bounce"
    case .metaballs: return "Metaballs"
    case .starfield: return "Starfield"
    case .spiral: return "Spiral Galaxy"
    case .terrain: return "Terrain"
    case .rainOnGlass: return "Rain on Glass"
    case .aurora: return "Aurora"
    case .aquarium: return "Aquarium"
    case .pixelMaterials: return "Pixel Materials"
    case .demoScroller: return "Scroller"
    }
  }

  public var symbolName: String {
    switch self {
    case .autoCycle: return "arrow.trianglehead.2.clockwise"
    case .topograph: return "mountain.2.fill"
    case .perlin: return "cloud.fog"
    case .plasma: return "waveform.circle"
    case .sweep: return "wind"
    case .matrixRain: return "chevron.left.forwardslash.chevron.right"
    case .rainbowCycle: return "rainbow"
    case .fireEffect: return "flame"
    case .ripple: return "drop.circle"
    case .voronoi: return "circle.hexagongrid"
    case .warp: return "scope"
    case .staticNoise: return "tv"
    case .pulse: return "dot.radiowaves.right"
    case .dvdBounce: return "square.on.square.dashed"
    case .metaballs: return "circle.grid.cross"
    case .starfield: return "sparkles"
    case .spiral: return "hurricane"
    case .terrain: return "mountain.2"
    case .rainOnGlass: return "cloud.heavyrain"
    case .aurora: return "light.ribbon"
    case .aquarium: return "fish"
    case .pixelMaterials: return "drop.triangle"
    case .demoScroller: return "textformat"
    }
  }

  /// The character patterns Auto Cycle can step through, in the renderer's order.
  /// Pixel Materials and the Aquarium are scenes and the Scroller is drawn as a
  /// pixel raster, so none of them are part of it. Topograph is left out too.
  public static let patterns: [Self] = [
    .perlin,
    .plasma,
    .sweep,
    .matrixRain,
    .rainbowCycle,
    .fireEffect,
    .ripple,
    .voronoi,
    .warp,
    .staticNoise,
    .pulse,
    .dvdBounce,
    .metaballs,
    .starfield,
    .spiral,
    .terrain,
    .rainOnGlass,
    .aurora,
  ]

  /// Resolves Auto Cycle without introducing randomness or persisted state.
  /// Non-finite or negative elapsed times safely resolve from the first slot.
  public func resolved(
    at elapsedTime: TimeInterval,
    autoCycleInterval: TimeInterval,
    autoCyclePatterns: [Self] = IdleScreenCreativePattern.patterns
  ) -> Self {
    guard self == .autoCycle else { return self }

    let interval = IdleScreenCreativeSettings.normalizedAutoCycleInterval(
      autoCycleInterval
    )
    let elapsed = elapsedTime.isFinite ? max(0, elapsedTime) : 0
    let cycle = autoCyclePatterns.isEmpty ? Self.patterns : autoCyclePatterns
    let cyclePosition = (elapsed / interval).truncatingRemainder(
      dividingBy: Double(cycle.count)
    )
    let slot = Int(cyclePosition.rounded(.down))
    return cycle[slot]
  }
}

/// Tunable inputs for procedural rendering.
///
/// The defaults and bounds are compatible with the previous IdleScreen
/// configuration. The three pattern-specific controls remain explicit so an
/// imported legacy configuration does not lose its visual behavior.
public struct IdleScreenCreativeSettings: Codable, Equatable, Sendable {
  public static let defaultSpeed = 1.0
  public static let defaultScale = 1.0
  public static let defaultIntensity = 0.5
  public static let defaultTrailing = 0.5
  public static let defaultAutoCycleInterval: TimeInterval = 30
  public static let defaultMatrixTrailLength = 0.5
  public static let defaultRainbowAmplitude = 0.5
  public static let defaultFireDecay = 0.5
  /// Legacy Auto and Balanced rendering both use a 0.7 quality multiplier.
  public static let defaultQualityLevel = 0.7

  public static let minimumSpeed = 0.1
  public static let maximumSpeed = 3.0
  public static let minimumScale = 0.25
  public static let maximumScale = 4.0
  public static let minimumAutoCycleInterval: TimeInterval = 1

  public var speed: Double
  public var scale: Double
  public var intensity: Double
  public var trailing: Double
  public var autoCycleInterval: TimeInterval
  public var matrixTrailLength: Double
  public var rainbowAmplitude: Double
  public var fireDecay: Double
  public var qualityLevel: Double
  /// Text the Scroller shows; nil shows the time. Always held in sanitised form.
  public var scrollerPhrase: String?
  /// Raw names of the patterns Auto Cycle skips. What's off is stored, so a
  /// pattern added later joins the cycle. Names this build doesn't know are kept.
  public var autoCycleExcludedPatterns: [String] {
    get { storedExcludedPatterns ?? [] }
    set { storedExcludedPatterns = Self.normalizedExcludedPatterns(newValue) }
  }
  /// Nil when nothing is off, so the key is left out of the JSON.
  private var storedExcludedPatterns: [String]?

  public init(
    speed: Double = defaultSpeed,
    scale: Double = defaultScale,
    intensity: Double = defaultIntensity,
    trailing: Double = defaultTrailing,
    autoCycleInterval: TimeInterval = defaultAutoCycleInterval,
    matrixTrailLength: Double = defaultMatrixTrailLength,
    rainbowAmplitude: Double = defaultRainbowAmplitude,
    fireDecay: Double = defaultFireDecay,
    qualityLevel: Double = defaultQualityLevel,
    scrollerPhrase: String? = nil,
    autoCycleExcludedPatterns: [String] = []
  ) {
    self.speed = Self.normalized(
      speed,
      default: Self.defaultSpeed,
      range: Self.minimumSpeed...Self.maximumSpeed
    )
    self.scale = Self.normalized(
      scale,
      default: Self.defaultScale,
      range: Self.minimumScale...Self.maximumScale
    )
    self.intensity = Self.normalizedUnit(
      intensity,
      default: Self.defaultIntensity
    )
    self.trailing = Self.normalizedUnit(
      trailing,
      default: Self.defaultTrailing
    )
    self.autoCycleInterval = Self.normalizedAutoCycleInterval(
      autoCycleInterval
    )
    self.matrixTrailLength = Self.normalizedUnit(
      matrixTrailLength,
      default: Self.defaultMatrixTrailLength
    )
    self.rainbowAmplitude = Self.normalizedUnit(
      rainbowAmplitude,
      default: Self.defaultRainbowAmplitude
    )
    self.fireDecay = Self.normalizedUnit(
      fireDecay,
      default: Self.defaultFireDecay
    )
    self.qualityLevel = Self.normalizedUnit(
      qualityLevel,
      default: Self.defaultQualityLevel
    )
    self.scrollerPhrase = Self.sanitizedScrollerPhrase(scrollerPhrase)
    storedExcludedPatterns = Self.normalizedExcludedPatterns(autoCycleExcludedPatterns)
  }

  /// The patterns Auto Cycle steps through, in cycle order. All of them when
  /// the stored set would leave none.
  public var autoCyclePatterns: [IdleScreenCreativePattern] {
    let excluded = Set(autoCycleExcludedPatterns)
    let chosen = IdleScreenCreativePattern.patterns.filter { !excluded.contains($0.rawValue) }
    return chosen.isEmpty ? IdleScreenCreativePattern.patterns : chosen
  }

  /// Turns one pattern on or off. Turning off the last one does nothing.
  public mutating func setAutoCyclePattern(
    _ pattern: IdleScreenCreativePattern, included: Bool
  ) {
    var chosen = Set(autoCyclePatterns)
    if included { chosen.insert(pattern) } else { chosen.remove(pattern) }
    guard !chosen.isEmpty else { return }
    autoCycleExcludedPatterns =
      IdleScreenCreativePattern.patterns.filter { !chosen.contains($0) }.map(\.rawValue)
      + unknownExcludedPatterns
  }

  public mutating func includeAllAutoCyclePatterns() {
    autoCycleExcludedPatterns = unknownExcludedPatterns
  }

  private var unknownExcludedPatterns: [String] {
    let known = Set(IdleScreenCreativePattern.patterns.map(\.rawValue))
    return autoCycleExcludedPatterns.filter { !known.contains($0) }
  }

  /// Known names in cycle order, then unknown ones as found, without repeats.
  private static func normalizedExcludedPatterns(_ names: [String]) -> [String]? {
    guard !names.isEmpty else { return nil }
    let known = IdleScreenCreativePattern.patterns.map(\.rawValue)
    var seen = Set<String>()
    let ordered = known.filter(Set(names).contains) + names.filter { !known.contains($0) }
    return ordered.filter { seen.insert($0).inserted }
  }

  public static let maximumScrollerPhraseLength = 32

  private static let scrollerGlyphs = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 :.!-")

  /// Keeps only glyphs the Scroller's bitmap font draws (A-Z, 0-9, space and
  /// `: . ! -`), uppercased, capped at 32 characters.
  public static func filteredScrollerText(_ value: String) -> String {
    String(
      value.uppercased().filter { scrollerGlyphs.contains($0) }
        .prefix(maximumScrollerPhraseLength))
  }

  /// The stored form: filtered, and nil when nothing visible is left so the
  /// Scroller falls back to the time.
  public static func sanitizedScrollerPhrase(_ value: String?) -> String? {
    guard let value else { return nil }
    let result = filteredScrollerText(value)
    return result.allSatisfy { $0 == " " } ? nil : result
  }

  public static let `default` = Self()

  /// Re-establishes invariants after callers mutate individual properties.
  public var normalized: Self {
    Self(
      speed: speed,
      scale: scale,
      intensity: intensity,
      trailing: trailing,
      autoCycleInterval: autoCycleInterval,
      matrixTrailLength: matrixTrailLength,
      rainbowAmplitude: rainbowAmplitude,
      fireDecay: fireDecay,
      qualityLevel: qualityLevel,
      scrollerPhrase: scrollerPhrase,
      autoCycleExcludedPatterns: autoCycleExcludedPatterns
    )
  }

  public static func normalizedAutoCycleInterval(
    _ value: TimeInterval
  ) -> TimeInterval {
    guard value.isFinite else { return defaultAutoCycleInterval }
    return max(minimumAutoCycleInterval, value)
  }

  private enum CodingKeys: String, CodingKey {
    case speed
    case scale
    case intensity
    case trailing
    case autoCycleInterval
    case matrixTrailLength
    case rainbowAmplitude
    case fireDecay
    case qualityLevel
    case scrollerPhrase
    case storedExcludedPatterns = "autoCycleExcludedPatterns"
  }

  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      speed: try values.decodeIfPresent(Double.self, forKey: .speed)
        ?? Self.defaultSpeed,
      scale: try values.decodeIfPresent(Double.self, forKey: .scale)
        ?? Self.defaultScale,
      intensity: try values.decodeIfPresent(Double.self, forKey: .intensity)
        ?? Self.defaultIntensity,
      trailing: try values.decodeIfPresent(Double.self, forKey: .trailing)
        ?? Self.defaultTrailing,
      autoCycleInterval: try values.decodeIfPresent(
        TimeInterval.self,
        forKey: .autoCycleInterval
      ) ?? Self.defaultAutoCycleInterval,
      matrixTrailLength: try values.decodeIfPresent(
        Double.self,
        forKey: .matrixTrailLength
      ) ?? Self.defaultMatrixTrailLength,
      rainbowAmplitude: try values.decodeIfPresent(
        Double.self,
        forKey: .rainbowAmplitude
      ) ?? Self.defaultRainbowAmplitude,
      fireDecay: try values.decodeIfPresent(Double.self, forKey: .fireDecay)
        ?? Self.defaultFireDecay,
      qualityLevel: try values.decodeIfPresent(
        Double.self,
        forKey: .qualityLevel
      ) ?? Self.defaultQualityLevel,
      scrollerPhrase: try values.decodeIfPresent(
        String.self,
        forKey: .scrollerPhrase
      ),
      autoCycleExcludedPatterns: try values.decodeIfPresent(
        [String].self,
        forKey: .storedExcludedPatterns
      ) ?? []
    )
  }

  private static func normalizedUnit(
    _ value: Double,
    default defaultValue: Double
  ) -> Double {
    normalized(value, default: defaultValue, range: 0...1)
  }

  private static func normalized(
    _ value: Double,
    default defaultValue: Double,
    range: ClosedRange<Double>
  ) -> Double {
    guard value.isFinite else { return defaultValue }
    return min(range.upperBound, max(range.lowerBound, value))
  }
}

/// A composition layer over a procedural pattern. `horizon` gives the scene a
/// quiet sky, the pattern as ground and a thin accent line between them.
public enum IdleScreenSceneFraming: String, Codable, CaseIterable,
  Equatable, Identifiable, Sendable
{
  case none
  case horizon

  public var id: String { rawValue }

  public var displayName: String {
    switch self {
    case .none: return "Full Bleed"
    case .horizon: return "Horizon"
    }
  }
}

/// Visual settings belong to a look. Device selection and permission never do.
public enum IdleScreenCameraStyle: String, Codable, CaseIterable, Sendable {
  case classic, contour, relief, negative
}

public enum IdleScreenTankView: String, Codable, CaseIterable, Sendable {
  case tank, follow, macro, glyphs, cinematic
}

public enum IdleScreenTankLighting: String, Codable, CaseIterable, Sendable {
  case original, daylight, warm, moonlight
}

public struct IdleScreenHabitat: Codable, Equatable, Hashable, Sendable {
  public enum Room: String, Codable, CaseIterable, Sendable {
    case automatic, studio, afterDark, concrete
  }
  public enum Shape: String, Codable, CaseIterable, Sendable {
    case rectangle, square, shallow
  }
  public enum Size: String, Codable, CaseIterable, Sendable {
    case room, fit, close
  }
  public enum Scene: String, Codable, CaseIterable, Sendable {
    case saved, cove, brutalist, dutch, moss, stone, driftwood
  }
  public var room: Room = .automatic
  public var shape: Shape = .rectangle
  public var size: Size = .room
  public var scene: Scene = .saved

  public init() {}
}

public struct IdleScreenTankPresentation: Codable, Equatable, Sendable {
  public var view: IdleScreenTankView = .tank
  public var secondary: IdleScreenTankView?
  public var habitat: IdleScreenHabitat?
  public var secondaryHabitat: IdleScreenHabitat?

  public func resolvedHabitat(isPrimary: Bool) -> IdleScreenHabitat {
    (isPrimary ? nil : secondaryHabitat) ?? habitat ?? .init()
  }
  public var lighting: IdleScreenTankLighting = .original
  public var shrimpID: String?

  public init() {}

  public func resolvedView(isPrimary: Bool) -> IdleScreenTankView {
    isPrimary ? view : secondary ?? view
  }
}

/// The creative portion of the shared configuration.
public struct IdleScreenCreativeConfiguration: Codable, Equatable, Sendable {
  public var pattern: IdleScreenCreativePattern
  public var settings: IdleScreenCreativeSettings
  public var framing: IdleScreenSceneFraming
  public var cameraStyle: IdleScreenCameraStyle = .classic
  public var aquarium = IdleScreenTankPresentation()

  /// A fresh configuration opens on Topograph without a sky mask. Persisted
  /// configurations decode what they saved; a missing pattern is Auto Cycle
  /// and a missing framing is full bleed, so a saved look never changes.
  public init(
    pattern: IdleScreenCreativePattern = .topograph,
    settings: IdleScreenCreativeSettings = .default,
    framing: IdleScreenSceneFraming = .none
  ) {
    self.pattern = pattern
    self.settings = settings.normalized
    self.framing = framing
  }

  public static let `default` = Self()

  public var resolvedPattern: IdleScreenCreativePattern {
    resolvedPattern(at: 0)
  }

  public func resolvedPattern(
    at elapsedTime: TimeInterval
  ) -> IdleScreenCreativePattern {
    pattern.resolved(
      at: elapsedTime,
      autoCycleInterval: settings.autoCycleInterval,
      autoCyclePatterns: settings.autoCyclePatterns
    )
  }

  private enum CodingKeys: String, CodingKey {
    case pattern
    case settings
    case framing
    case cameraStyle
    case aquarium
  }

  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    cameraStyle = (try? values.decode(IdleScreenCameraStyle.self, forKey: .cameraStyle)) ?? .classic
    aquarium = (try? values.decode(IdleScreenTankPresentation.self, forKey: .aquarium)) ?? .init()
    let rawPattern = try values.decodeIfPresent(String.self, forKey: .pattern)
    pattern =
      rawPattern.flatMap(IdleScreenCreativePattern.init(rawValue:))
      ?? .autoCycle
    settings =
      try values.decodeIfPresent(
        IdleScreenCreativeSettings.self,
        forKey: .settings
      ) ?? .default
    framing =
      try values.decodeIfPresent(
        IdleScreenSceneFraming.self,
        forKey: .framing
      ) ?? IdleScreenSceneFraming.none
  }
}
