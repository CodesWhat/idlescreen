import Foundation
import FuzzSupport
import IdleScreenCore

// Entry point: IdleScreenLegacyConfigurationMigration.read(from:), the import
// of the prior implementation's config.json.
@_cdecl("LLVMFuzzerTestOneInput")
public func fuzzOneInput(_ bytes: UnsafePointer<UInt8>?, _ count: Int) -> CInt {
  let data = fuzzData(bytes, count)
  guard let url = Scratch.write(data, named: "legacy-config.json") else { return 0 }

  let migrated: IdleScreenConfiguration?
  do {
    migrated = try IdleScreenLegacyConfigurationMigration.read(from: [url])
  } catch {
    return 0
  }
  guard let configuration = migrated else {
    invariantFailed("an existing legacy file was reported as absent")
  }

  require(
    configuration.schemaVersion == IdleScreenConfiguration.currentSchemaVersion,
    "migrated configuration is not at the current schema"
  )
  require(
    (0...1).contains(configuration.appearance.glyphScale),
    "migrated glyph scale left 0...1: \(configuration.appearance.glyphScale)"
  )
  require(
    (0...1).contains(configuration.appearance.contrast),
    "migrated contrast left 0...1: \(configuration.appearance.contrast)"
  )
  require(
    configuration.creative.settings == configuration.creative.settings.normalized,
    "migrated creative settings are not normalized"
  )
  require(
    configuration.materials == configuration.materials.normalized
      && configuration.agentIntegration == configuration.agentIntegration.normalized,
    "migrated nested configuration is not normalized"
  )
  checkRoundTrip(configuration)
  return 0
}
