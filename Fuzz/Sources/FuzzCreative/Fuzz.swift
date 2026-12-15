import Foundation
import FuzzSupport
import IdleScreenCore

// Entry point: IdleScreenCreativeConfiguration.init(from:) and
// IdleScreenCreativeSettings.init(from:), the procedural pattern settings.
private func requireSettingsInRange(_ settings: IdleScreenCreativeSettings) {
  typealias S = IdleScreenCreativeSettings
  require(
    (S.minimumSpeed...S.maximumSpeed).contains(settings.speed),
    "speed escaped its clamp: \(settings.speed)"
  )
  require(
    (S.minimumScale...S.maximumScale).contains(settings.scale),
    "scale escaped its clamp: \(settings.scale)"
  )
  for (name, value) in [
    ("intensity", settings.intensity), ("trailing", settings.trailing),
    ("matrixTrailLength", settings.matrixTrailLength),
    ("rainbowAmplitude", settings.rainbowAmplitude), ("fireDecay", settings.fireDecay),
    ("qualityLevel", settings.qualityLevel),
  ] {
    require((0...1).contains(value), "\(name) escaped 0...1: \(value)")
  }
  require(
    settings.autoCycleInterval.isFinite
      && settings.autoCycleInterval >= S.minimumAutoCycleInterval,
    "auto-cycle interval escaped its clamp: \(settings.autoCycleInterval)"
  )
  require(settings == settings.normalized, "decoded settings are not normalized")
  if let phrase = settings.scrollerPhrase {
    require(
      phrase == S.filteredScrollerText(phrase)
        && phrase.count <= S.maximumScrollerPhraseLength
        && !phrase.allSatisfy { $0 == " " },
      "scroller phrase is not in sanitised form"
    )
  }
}

@_cdecl("LLVMFuzzerTestOneInput")
public func fuzzOneInput(_ bytes: UnsafePointer<UInt8>?, _ count: Int) -> CInt {
  let data = fuzzData(bytes, count)

  if let settings = decodeCheckingRoundTrip(IdleScreenCreativeSettings.self, from: data) {
    requireSettingsInRange(settings)
  }

  guard
    let creative = decodeCheckingRoundTrip(IdleScreenCreativeConfiguration.self, from: data)
  else {
    return 0
  }
  requireSettingsInRange(creative.settings)
  for elapsed: TimeInterval in [
    -1, 0, 1, 29.999, 1e6, 1e12, 1e300, .greatestFiniteMagnitude, .infinity, .nan,
  ] {
    let resolved = creative.resolvedPattern(at: elapsed)
    require(
      creative.pattern == .autoCycle || resolved == creative.pattern,
      "a fixed pattern resolved to a different pattern"
    )
    require(resolved != .autoCycle, "auto cycle resolved to itself")
  }
  return 0
}
