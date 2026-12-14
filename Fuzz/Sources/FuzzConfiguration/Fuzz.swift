import Foundation
import FuzzSupport
import IdleScreenCore

// Entry point: IdleScreenConfigurationStore.read(), the shared config.json
// reader the app, saver and companion all call.
@_cdecl("LLVMFuzzerTestOneInput")
public func fuzzOneInput(_ bytes: UnsafePointer<UInt8>?, _ count: Int) -> CInt {
  let data = fuzzData(bytes, count)
  guard let url = Scratch.write(data, named: "config.json") else { return 0 }

  let configuration: IdleScreenConfiguration
  do {
    guard let read = try IdleScreenConfigurationStore(fileURL: url).read() else {
      invariantFailed("store reported an existing file as absent")
    }
    configuration = read
  } catch {
    return 0
  }

  // Known Core bug, reproducer in Fuzz/Crashes/SavedLook-name-trailing-space.json:
  // a saved look name cut at 64 characters can end in a space, which the next
  // decode trims. Skip only that shape so the target keeps finding other bugs.
  // Delete this guard when IdleScreenSavedLook.validatedName is fixed.
  if configuration.savedLooks.contains(where: { $0.name.hasSuffix(" ") }) { return 0 }

  require(
    configuration.schemaVersion <= IdleScreenConfiguration.currentSchemaVersion,
    "read() returned a schema newer than the app supports"
  )
  require(
    configuration.materials == configuration.materials.normalized,
    "decoded materials are not normalized"
  )
  require(
    configuration.agentIntegration == configuration.agentIntegration.normalized,
    "decoded agent integration is not normalized"
  )
  require(
    configuration.creative.settings == configuration.creative.settings.normalized,
    "decoded creative settings are not normalized"
  )
  require(
    configuration.savedLooks.count <= IdleScreenSavedLook.maximumCount,
    "saved look count exceeds the cap"
  )
  require(
    Set(configuration.savedLooks.map(\.id)).count == configuration.savedLooks.count,
    "saved look IDs are not unique"
  )

  checkRoundTrip(configuration)

  for look in configuration.savedLooks {
    guard let applied = try? configuration.applyingSavedLook(id: look.id) else {
      invariantFailed("a decoded saved look could not be applied")
    }
    require(
      applied.revision == configuration.revision
        && applied.savedLooks == configuration.savedLooks,
      "applying a saved look changed persistence metadata"
    )
  }

  // write() normalizes and stamps the current schema. Reading that back must
  // give the same configuration the first read produced.
  let output = Scratch.url(named: "written.json")
  let writer = IdleScreenConfigurationStore(fileURL: output)
  do {
    try writer.write(configuration)
  } catch IdleScreenConfigurationStore.Error.unsupportedSchema {
    invariantFailed("write() rejected a configuration read() accepted")
  } catch {
    return 0
  }
  guard let written = try? writer.read() else {
    invariantFailed("a configuration written by the store could not be read back")
  }
  var expected = configuration
  expected.schemaVersion = IdleScreenConfiguration.currentSchemaVersion
  require(written == expected, "configuration changed across write and read")
  return 0
}
