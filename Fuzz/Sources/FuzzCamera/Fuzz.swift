import Foundation
import FuzzSupport
import IdleScreenCore

// Entry point: IdleScreenCameraConfiguration.init(from:) and
// IdleScreenCameraSelection.init(from:), the camera choice the camera agent
// reads from the shared configuration.
private func isValidDeviceIdentifier(_ value: String) -> Bool {
  !value.isEmpty
    && value.utf8.count <= IdleScreenCameraSelection.maximumDeviceIdentifierUTF8ByteCount
    && !value.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
}

@_cdecl("LLVMFuzzerTestOneInput")
public func fuzzOneInput(_ bytes: UnsafePointer<UInt8>?, _ count: Int) -> CInt {
  let data = fuzzData(bytes, count)

  if let selection = decodeCheckingRoundTrip(IdleScreenCameraSelection.self, from: data),
    let identifier = selection.deviceIdentifier
  {
    require(isValidDeviceIdentifier(identifier), "decoded selection holds an invalid device ID")
  }

  guard
    let configuration = decodeCheckingRoundTrip(IdleScreenCameraConfiguration.self, from: data)
  else {
    return 0
  }
  if let identifier = configuration.selection.deviceIdentifier {
    require(isValidDeviceIdentifier(identifier), "decoded selection holds an invalid device ID")
  }
  if let preferred = configuration.preferredDeviceIdentifier {
    require(isValidDeviceIdentifier(preferred), "decoded preferred device ID is invalid")
  }
  return 0
}
