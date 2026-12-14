import Foundation
import FuzzSupport
import IdleScreenCore

// Entry point: IdleScreenAgentIntegrationConfiguration.init(from:) and its
// quiet-hours member, the persisted agent overlay settings.
@_cdecl("LLVMFuzzerTestOneInput")
public func fuzzOneInput(_ bytes: UnsafePointer<UInt8>?, _ count: Int) -> CInt {
  let data = fuzzData(bytes, count)

  if let hours = decodeCheckingRoundTrip(IdleScreenAgentQuietHours.self, from: data) {
    require((0...1_439).contains(hours.startMinute), "quiet-hours start out of range")
    require((0...1_439).contains(hours.endMinute), "quiet-hours end out of range")
    for minute in [Int.min, -1, 0, 719, 1_439, 1_440, Int.max] {
      _ = hours.contains(minuteOfDay: minute)
    }
  }

  guard
    let configuration = decodeCheckingRoundTrip(
      IdleScreenAgentIntegrationConfiguration.self,
      from: data
    )
  else {
    return 0
  }

  let timeouts =
    IdleScreenAgentIntegrationConfiguration
    .minimumMessageTimeout...IdleScreenAgentIntegrationConfiguration.maximumMessageTimeout
  require(
    timeouts.contains(configuration.messageTimeout),
    "message timeout escaped its clamp: \(configuration.messageTimeout)"
  )
  require(configuration == configuration.normalized, "decoded configuration is not normalized")
  for provider in IdleScreenAgentProvider.allCases {
    _ = configuration.isEnabled(for: provider)
  }
  return 0
}
