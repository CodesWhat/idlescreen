import Foundation
import FuzzSupport
import IdleScreenCore

// Entry point: IdleScreenAgentSignalStore.read(at:), the inbox the saver and
// companion poll while agents write hook signals into it.
private let referenceDate = Date(timeIntervalSince1970: 1_790_000_030)

@_cdecl("LLVMFuzzerTestOneInput")
public func fuzzOneInput(_ bytes: UnsafePointer<UInt8>?, _ count: Int) -> CInt {
  let data = fuzzData(bytes, count)
  guard let url = Scratch.write(data, named: "agent-signals.json") else { return 0 }
  let store = IdleScreenAgentSignalStore(fileURL: url)

  if let raw = try? makeDecoder().decode(IdleScreenAgentSignalInbox.self, from: data) {
    checkRoundTrip(raw)
  }

  for offset: TimeInterval in [-3_600, 0, 90, 86_400 * 400] {
    let date = referenceDate.addingTimeInterval(offset)
    guard let inbox = try? store.read(at: date) else { continue }

    require(
      inbox.schemaVersion == IdleScreenAgentSignalInbox.currentSchemaVersion,
      "read() returned an unsupported inbox schema"
    )
    for signal in inbox.signals {
      require(signal.expiresAt > date, "read() kept an expired signal")
      require(signal.state != .idle, "read() kept an idle signal")
      require(
        signal.createdAt <= date.addingTimeInterval(5 * 60),
        "read() kept a signal created in the future"
      )
    }

    let active = IdleScreenAgentSignalArbitrator.activeSignal(in: inbox.signals, at: date)
    if let active {
      require(inbox.signals.contains(active), "arbitrator invented a signal")
    }
    let perProvider = IdleScreenAgentSignalArbitrator.activeSignalsPerProvider(
      in: inbox.signals,
      at: date
    )
    require(
      Set(perProvider.map(\.provider)).count == perProvider.count,
      "per-provider arbitration returned a provider twice"
    )

    var configuration = IdleScreenAgentIntegrationConfiguration.default
    configuration.codexEnabled = true
    configuration.claudeEnabled = true
    for signal in inbox.signals {
      for minute in [-5, 0, 720, 1_439, 5_000] {
        _ = IdleScreenAgentPresentationPolicy.presentation(
          for: signal,
          configuration: configuration,
          at: date,
          minuteOfDay: minute
        )
      }
    }
  }
  return 0
}
