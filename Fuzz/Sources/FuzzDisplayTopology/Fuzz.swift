import Foundation
import FuzzSupport
import IdleScreenCore

// Entry point: DisplayTopology.init(from:), the validating decoder for a
// persisted desktop snapshot, plus the geometry derived from it.
@_cdecl("LLVMFuzzerTestOneInput")
public func fuzzOneInput(_ bytes: UnsafePointer<UInt8>?, _ count: Int) -> CInt {
  let data = fuzzData(bytes, count)
  guard let topology = decodeCheckingRoundTrip(DisplayTopology.self, from: data) else {
    return 0
  }

  let displays = topology.displays
  require(!displays.isEmpty, "a decoded topology has no displays")
  require(
    displays.map(\.persistentIdentifier.rawValue)
      == displays.map(\.persistentIdentifier.rawValue).sorted(),
    "displays are not in canonical order"
  )
  require(
    Set(displays.map(\.persistentIdentifier)).count == displays.count,
    "display identifiers are not unique"
  )
  require(displays.filter(\.isPrimary).count == 1, "a topology needs exactly one primary display")

  let bounds = topology.desktopBounds
  for display in displays {
    let frame = display.logicalFrame
    require(
      bounds.minX <= frame.minX && bounds.minY <= frame.minY
        && bounds.maxX >= frame.maxX && bounds.maxY >= frame.maxY,
      "desktop bounds do not contain a display frame"
    )
  }

  let identifiers = Set(displays.map(\.persistentIdentifier))
  for adjacency in topology.adjacencies {
    require(
      identifiers.contains(adjacency.firstDisplayIdentifier)
        && identifiers.contains(adjacency.secondDisplayIdentifier),
      "an adjacency names an unknown display"
    )
  }

  // A decoded topology is already validated, so revalidating its own
  // displays must succeed and reproduce it.
  guard let rebuilt = try? DisplayTopology(displays: displays) else {
    invariantFailed("a decoded topology failed revalidation")
  }
  require(rebuilt == topology, "revalidating a topology changed it")
  return 0
}
