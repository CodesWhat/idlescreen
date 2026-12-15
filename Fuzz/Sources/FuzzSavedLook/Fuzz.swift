import Foundation
import FuzzSupport
import IdleScreenCore

// Entry point: IdleScreenSavedLook.init(from:) and
// IdleScreenLookSnapshot.init(from:), the Saved Looks library entries.
@_cdecl("LLVMFuzzerTestOneInput")
public func fuzzOneInput(_ bytes: UnsafePointer<UInt8>?, _ count: Int) -> CInt {
  let data = fuzzData(bytes, count)

  if let snapshot = decodeCheckingRoundTrip(IdleScreenLookSnapshot.self, from: data) {
    require(
      snapshot.materials == snapshot.materials.normalized, "snapshot materials not normalized")
    require(
      snapshot.creative.settings == snapshot.creative.settings.normalized,
      "snapshot creative settings not normalized"
    )
  }

  guard let look = decodeCheckingRoundTrip(IdleScreenSavedLook.self, from: data) else {
    return 0
  }
  require(!look.name.isEmpty, "decoded look has an empty name")
  require(
    look.name.count <= IdleScreenSavedLook.maximumNameLength
      && look.name.utf8.count <= IdleScreenSavedLook.maximumNameUTF8ByteCount,
    "decoded look name exceeds its caps"
  )
  require(
    !look.name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
    "decoded look name holds a control character"
  )
  require(
    !look.name.hasPrefix(" ") && !look.name.hasSuffix(" ") && !look.name.contains("  "),
    "decoded look name has untrimmed whitespace"
  )

  // Rebuilding a look from its own fields is how the collection normalizer
  // repairs it, so it must be a fixed point.
  let rebuilt = IdleScreenSavedLook(id: look.id, name: look.name, snapshot: look.snapshot)
  require(rebuilt == look, "saved look is not a fixed point of its initializer")
  return 0
}
