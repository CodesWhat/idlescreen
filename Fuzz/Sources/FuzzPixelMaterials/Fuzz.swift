import Foundation
import FuzzSupport
import IdleScreenCore

// Entry point: IdleScreenPixelMaterialsConfiguration.init(from:) and
// IdleScreenPixelMaterialsPhaseDurations.init(from:), the Pixel Materials
// scene controls.
@_cdecl("LLVMFuzzerTestOneInput")
public func fuzzOneInput(_ bytes: UnsafePointer<UInt8>?, _ count: Int) -> CInt {
  let data = fuzzData(bytes, count)

  if let phases = decodeCheckingRoundTrip(
    IdleScreenPixelMaterialsPhaseDurations.self,
    from: data
  ) {
    for value in [phases.quiet, phases.filling, phases.settled, phases.draining] {
      require((0.25...300).contains(value), "phase duration escaped its clamp: \(value)")
    }
  }

  guard
    let c = decodeCheckingRoundTrip(IdleScreenPixelMaterialsConfiguration.self, from: data)
  else {
    return 0
  }

  require(c.schemaVersion == IdleScreenPixelMaterialsConfiguration.currentSchemaVersion, "schema")
  require(c.seed != 0, "seed decoded as zero")
  require((2...8).contains(c.basinCount), "basinCount \(c.basinCount)")
  require((3...24).contains(c.basinDepth), "basinDepth \(c.basinDepth)")
  require((8...4096).contains(c.minimumBasinCapacity), "minimumBasinCapacity")
  require((1...6).contains(c.channelWidth), "channelWidth \(c.channelWidth)")
  require((1...4).contains(c.emitterCount), "emitterCount \(c.emitterCount)")
  require((1...8).contains(c.emitterWidth), "emitterWidth \(c.emitterWidth)")
  require((1...8).contains(c.emitterRate), "emitterRate \(c.emitterRate)")
  require((0.25...4).contains(c.cellScale), "cellScale \(c.cellScale)")
  for (name, value) in [
    ("channelConnectivity", c.channelConnectivity), ("rockRatio", c.rockRatio),
    ("soilRatio", c.soilRatio), ("emitterPosition", c.emitterPosition),
    ("gravity", c.gravity), ("waterLateralFlow", c.waterLateralFlow),
    ("waterEqualization", c.waterEqualization), ("waterPressure", c.waterPressure),
    ("spillRate", c.spillRate), ("drainRate", c.drainRate),
    ("evaporationRate", c.evaporationRate), ("obstacleDensity", c.obstacleDensity),
    ("persistence", c.persistence),
  ] {
    require((0...1).contains(value), "\(name) escaped 0...1: \(value)")
  }
  let total = c.phaseDurations.total
  require(
    c.regenerationCadence >= total && c.regenerationCadence <= max(total, 600),
    "regeneration cadence \(c.regenerationCadence) escaped \(total)...\(max(total, 600))"
  )
  require(c == c.normalized, "decoded configuration is not normalized")
  return 0
}
