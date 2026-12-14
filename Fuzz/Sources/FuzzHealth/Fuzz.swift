import Foundation
import FuzzSupport
import IdleScreenCore

// Entry point: IdleScreenHealthStore.readAll(), which the status UI uses to
// read the health reports every saver and helper process writes.
private let healthDirectory = Scratch.url(named: "health")

@_cdecl("LLVMFuzzerTestOneInput")
public func fuzzOneInput(_ bytes: UnsafePointer<UInt8>?, _ count: Int) -> CInt {
  let data = fuzzData(bytes, count)
  try? FileManager.default.createDirectory(
    at: healthDirectory,
    withIntermediateDirectories: true
  )
  let file = healthDirectory.appendingPathComponent("report.json")
  guard (try? data.write(to: file)) != nil else { return 0 }

  let reports: [IdleScreenProcessHealth]
  do {
    reports = try IdleScreenHealthStore(directoryURL: healthDirectory).readAll()
  } catch {
    return 0
  }

  let decoded = decodeCheckingRoundTrip(IdleScreenProcessHealth.self, from: data)
  let expectedCount =
    decoded.map { $0.schemaVersion <= IdleScreenProcessHealth.currentSchemaVersion ? 1 : 0 } ?? 0
  require(reports.count == expectedCount, "readAll() disagrees with a direct decode")

  for report in reports {
    _ = report.reportIdentifier
    _ = report.isLive(activeProcessIdentifiers: [1, report.processIdentifier ?? 0])
    _ = report.couldBelongToProcess(startedAt: report.updatedAt)
    let selected = IdleScreenHealthSelection.preferredReport(
      for: report.process,
      in: reports,
      liveReportIdentifiers: [report.reportIdentifier]
    )
    require(selected == report, "the only report was not selected")
  }
  return 0
}
