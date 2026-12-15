import Foundation
import FuzzSupport
import IdleScreenCore

// Entry point: IdleScreenAgentSignal.init(from:), the validating decoder for a
// single hook-written signal (also the element type of the inbox).
@_cdecl("LLVMFuzzerTestOneInput")
public func fuzzOneInput(_ bytes: UnsafePointer<UInt8>?, _ count: Int) -> CInt {
  let data = fuzzData(bytes, count)
  guard let signal = decodeCheckingRoundTrip(IdleScreenAgentSignal.self, from: data) else {
    return 0
  }

  require(
    signal.schemaVersion == IdleScreenAgentSignal.currentSchemaVersion,
    "decoded signal has an unsupported schema"
  )
  require(
    (IdleScreenAgentSignal.minimumPriority...IdleScreenAgentSignal.maximumPriority)
      .contains(signal.priority),
    "decoded priority is out of range: \(signal.priority)"
  )
  require(signal.expiresAt > signal.createdAt, "decoded signal expires before it is created")
  require(
    signal.expiresAt.timeIntervalSince(signal.createdAt) <= IdleScreenAgentSignal.maximumTimeToLive,
    "decoded signal outlives the maximum time to live"
  )
  if let acknowledgedAt = signal.acknowledgedAt {
    require(acknowledgedAt >= signal.createdAt, "acknowledged before it was created")
  }
  require((signal.title?.utf8.count ?? 0) <= 80, "title exceeds 80 bytes")
  require((signal.message?.utf8.count ?? 0) <= 280, "message exceeds 280 bytes")
  require(!(signal.title?.contains("\n") ?? false), "title spans multiple lines")
  require(
    (signal.message?.split(separator: "\n", omittingEmptySubsequences: false).count ?? 0) <= 3,
    "message exceeds three lines"
  )

  _ = try? signal.acknowledging(at: signal.createdAt.addingTimeInterval(1))
  _ = IdleScreenAgentSignalArbitrator.activeSignal(in: [signal], at: signal.createdAt)
  return 0
}
