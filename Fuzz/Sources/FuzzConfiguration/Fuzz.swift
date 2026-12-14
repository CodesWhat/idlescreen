import Foundation
import FuzzSupport
import IdleScreenCore

// Entry point: IdleScreenConfigurationStore.read(), the shared config.json
// reader the app, saver and companion all call.
@_cdecl("LLVMFuzzerTestOneInput")
public func fuzzOneInput(_ bytes: UnsafePointer<UInt8>?, _ count: Int) -> CInt {
  let data = fuzzData(bytes, count)
  let url = Scratch.write(data, named: "config.json")

  let configuration: IdleScreenConfiguration
  do {
    guard let read = try IdleScreenConfigurationStore(fileURL: url).read() else {
      invariantFailed("store reported an existing file as absent")
    }
    configuration = read
  } catch {
    return 0
  }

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

  // write() normalizes and stamps the current schema, and persists dates at
  // whole-second precision while read() accepts fractions. So the read-back
  // must match the first read at the persisted precision (equal encodings),
  // and a second write and read must change nothing at all.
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
  let persistedWritten = try? makeEncoder().encode(written)
  let persistedExpected = try? makeEncoder().encode(expected)
  require(
    persistedWritten != nil && persistedWritten == persistedExpected,
    "configuration changed across write and read beyond date precision"
  )

  do {
    try writer.write(written)
  } catch {
    invariantFailed("write() rejected a configuration it had just written: \(error)")
  }
  guard let rewritten = try? writer.read() else {
    invariantFailed("a rewritten configuration could not be read back")
  }
  require(rewritten == written, "configuration is not stable across a second write and read")
  return 0
}
