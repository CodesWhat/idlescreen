import Foundation
import Testing

@testable import IdleScreenCore

@Suite("Creative pattern presentation and resolution")
struct CreativePatternTests {
  @Test("every pattern has a unique display name and symbol")
  func presentation() {
    let patterns = IdleScreenCreativePattern.allCases
    #expect(Set(patterns.map(\.displayName)).count == patterns.count)
    #expect(Set(patterns.map(\.symbolName)).count == patterns.count)
    #expect(patterns.allSatisfy { !$0.displayName.isEmpty && !$0.symbolName.isEmpty })
    #expect(IdleScreenCreativePattern.aquarium.displayName == "Aquarium")
    #expect(IdleScreenCreativePattern.plasma.id == "plasma")
  }

  @Test("concrete patterns resolve to themselves at any time")
  func concreteResolution() {
    #expect(IdleScreenCreativePattern.plasma.resolved(at: 9_999, autoCycleInterval: 5) == .plasma)
  }

  @Test("auto cycle steps through the stable pattern order and wraps")
  func autoCycleSteps() {
    let patterns = IdleScreenCreativePattern.patterns
    #expect(
      IdleScreenCreativePattern.autoCycle.resolved(at: 0, autoCycleInterval: 10) == patterns[0])
    #expect(
      IdleScreenCreativePattern.autoCycle.resolved(at: 9.9, autoCycleInterval: 10) == patterns[0])
    #expect(
      IdleScreenCreativePattern.autoCycle.resolved(at: 10, autoCycleInterval: 10) == patterns[1])
    #expect(
      IdleScreenCreativePattern.autoCycle.resolved(at: 25, autoCycleInterval: 10) == patterns[2])
    let wrap = Double(patterns.count) * 10
    #expect(
      IdleScreenCreativePattern.autoCycle.resolved(at: wrap, autoCycleInterval: 10) == patterns[0])
    #expect(
      IdleScreenCreativePattern.autoCycle.resolved(at: wrap + 10, autoCycleInterval: 10)
        == patterns[1])
  }

  @Test("negative and non-finite elapsed times resolve from the first slot")
  func autoCycleSafety() {
    let first = IdleScreenCreativePattern.patterns[0]
    #expect(IdleScreenCreativePattern.autoCycle.resolved(at: -50, autoCycleInterval: 10) == first)
    #expect(IdleScreenCreativePattern.autoCycle.resolved(at: .nan, autoCycleInterval: 10) == first)
    #expect(
      IdleScreenCreativePattern.autoCycle.resolved(at: .infinity, autoCycleInterval: 10) == first)
  }

  @Test("configuration resolves its pattern with its own cycle interval")
  func configurationResolution() {
    var settings = IdleScreenCreativeSettings.default
    settings.autoCycleInterval = 20
    let configuration = IdleScreenCreativeConfiguration(pattern: .autoCycle, settings: settings)
    let patterns = IdleScreenCreativePattern.patterns

    #expect(configuration.resolvedPattern == patterns[0])
    #expect(configuration.resolvedPattern(at: 45) == patterns[2])
    #expect(
      IdleScreenCreativeConfiguration(pattern: .ripple).resolvedPattern(at: 500) == .ripple
    )
  }
}

@Suite("Auto Cycle pattern choice")
struct AutoCyclePatternChoiceTests {
  private let all = IdleScreenCreativePattern.patterns

  private func settings(excluding names: [String]) -> IdleScreenCreativeSettings {
    IdleScreenCreativeSettings(autoCycleInterval: 10, autoCycleExcludedPatterns: names)
  }

  private func encoded(_ settings: IdleScreenCreativeSettings) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    return try #require(String(data: encoder.encode(settings), encoding: .utf8))
  }

  private func decoded(_ json: String) throws -> IdleScreenCreativeSettings {
    try JSONDecoder().decode(IdleScreenCreativeSettings.self, from: Data(json.utf8))
  }

  @Test("a pattern that's off never shows, and the rest keep their order")
  func excludedNeverShows() {
    let off: [IdleScreenCreativePattern] = [.perlin, .fireEffect, .aurora]
    let configuration = IdleScreenCreativeConfiguration(
      pattern: .autoCycle, settings: settings(excluding: off.map(\.rawValue)))
    let expected = all.filter { !off.contains($0) }
    #expect(configuration.settings.autoCyclePatterns == expected)
    let shown = (0...expected.count).map {
      configuration.resolvedPattern(at: Double($0) * 10 + 5)
    }
    #expect(shown == expected + [expected[0]])
    #expect(configuration.resolvedPattern == expected[0])
  }

  @Test("one pattern left holds for every slot")
  func onePatternLeft() {
    let configuration = IdleScreenCreativeConfiguration(
      pattern: .autoCycle,
      settings: settings(excluding: all.filter { $0 != .warp }.map(\.rawValue)))
    for time: TimeInterval in [0, 9.9, 10, 25, 1_000] {
      #expect(configuration.resolvedPattern(at: time) == .warp)
    }
  }

  @Test("excluding every pattern counts as all on")
  func allExcluded() {
    let configuration = IdleScreenCreativeConfiguration(
      pattern: .autoCycle, settings: settings(excluding: all.map(\.rawValue)))
    #expect(configuration.settings.autoCyclePatterns == all)
    #expect(configuration.resolvedPattern(at: 15) == all[1])
    var changed = configuration.settings
    changed.setAutoCyclePattern(all[0], included: false)
    #expect(changed.autoCycleExcludedPatterns == [all[0].rawValue])
  }

  @Test("stored names are in cycle order without repeats, unknown ones kept")
  func unknownNamesSurvive() throws {
    let read = try decoded(
      #"{"autoCycleExcludedPatterns":["comet","aurora","perlin","aurora","comet","kelp"]}"#)
    #expect(read.autoCycleExcludedPatterns == ["perlin", "aurora", "comet", "kelp"])
    #expect(try decoded(encoded(read)) == read)
    #expect(try decoded(encoded(read.normalized)) == read)

    var changed = read
    changed.setAutoCyclePattern(.plasma, included: false)
    #expect(changed.autoCycleExcludedPatterns == ["perlin", "plasma", "aurora", "comet", "kelp"])
    changed.includeAllAutoCyclePatterns()
    #expect(changed.autoCycleExcludedPatterns == ["comet", "kelp"])
    #expect(changed.autoCyclePatterns == all)
  }

  @Test("the last pattern can't be turned off")
  func lastStaysOn() {
    var chosen = settings(excluding: all.dropLast().map(\.rawValue))
    let before = chosen
    chosen.setAutoCyclePattern(.aurora, included: false)
    #expect(chosen == before)
    chosen.setAutoCyclePattern(.perlin, included: true)
    #expect(chosen.autoCyclePatterns == [.perlin, .aurora])
  }

  @Test("old files load with everything on and default files don't change")
  func defaultFilesUnchanged() throws {
    let old = try decoded(#"{"speed":1.5}"#)
    #expect(old.autoCycleExcludedPatterns.isEmpty)
    #expect(old.autoCyclePatterns == all)
    let expected =
      #"{"autoCycleInterval":30,"fireDecay":0.5,"intensity":0.5,"matrixTrailLength":0.5,"#
      + #""qualityLevel":0.7,"rainbowAmplitude":0.5,"scale":1,"speed":1,"trailing":0.5}"#
    #expect(try encoded(.default) == expected)
    var toggled = IdleScreenCreativeSettings.default
    toggled.setAutoCyclePattern(.ripple, included: false)
    toggled.setAutoCyclePattern(.ripple, included: true)
    #expect(toggled == .default)
    #expect(try encoded(toggled) == expected)
  }

  @Test("a Saved Look carries the choice")
  func savedLookCarriesChoice() throws {
    var configuration = IdleScreenConfiguration.default
    configuration.creative.pattern = .autoCycle
    configuration.creative.settings.setAutoCyclePattern(.plasma, included: false)
    let id = UUID()
    var saved = try configuration.savingCurrentLook(id: id, named: "Few")
    saved.creative.settings.includeAllAutoCyclePatterns()
    let restored = try JSONDecoder().decode(
      IdleScreenConfiguration.self, from: JSONEncoder().encode(saved))
    #expect(
      try restored.applyingSavedLook(id: id).creative.settings.autoCycleExcludedPatterns
        == ["plasma"])
  }
}
