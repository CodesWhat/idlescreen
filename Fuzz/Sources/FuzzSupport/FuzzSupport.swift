import Foundation

/// Copies libFuzzer's input buffer. The buffer is only valid for the call.
public func fuzzData(_ bytes: UnsafePointer<UInt8>?, _ count: Int) -> Data {
  guard let bytes, count > 0 else { return Data() }
  return Data(bytes: bytes, count: count)
}

/// Reports a broken invariant and aborts so libFuzzer saves the input as a
/// crash artifact. Bad input must never reach this; only a real bug in Core.
public func invariantFailed(
  _ message: @autoclosure () -> String,
  file: StaticString = #fileID,
  line: UInt = #line
) -> Never {
  FileHandle.standardError.write(
    Data("INVARIANT FAILED at \(file):\(line): \(message())\n".utf8)
  )
  abort()
}

public func require(
  _ condition: @autoclosure () -> Bool,
  _ message: @autoclosure () -> String,
  file: StaticString = #fileID,
  line: UInt = #line
) {
  if !condition() { invariantFailed(message(), file: file, line: line) }
}

/// The decoder the app uses for every persisted file that carries dates.
public func makeDecoder() -> JSONDecoder {
  let decoder = JSONDecoder()
  decoder.dateDecodingStrategy = .iso8601
  return decoder
}

public func makeEncoder() -> JSONEncoder {
  let encoder = JSONEncoder()
  encoder.dateEncodingStrategy = .iso8601
  encoder.outputFormatting = [.sortedKeys]
  return encoder
}

/// Asserts that a value the app decoded survives encode and decode. The
/// comparison is on values, never bytes: the iso8601 strategy keeps whole
/// seconds while Foundation's parser accepts fractional seconds, and a
/// dictionary keyed by a plain enum encodes as an array in iteration order, so
/// equal values can encode differently. One round trip may lose date
/// precision; a second must be stable.
public func checkRoundTrip<T: Codable & Equatable>(_ value: T) {
  let encoded: Data
  do {
    encoded = try makeEncoder().encode(value)
  } catch {
    invariantFailed("decoded \(T.self) failed to encode: \(error)")
  }
  let again: T
  do {
    again = try makeDecoder().decode(T.self, from: encoded)
  } catch {
    invariantFailed("re-encoded \(T.self) failed to decode: \(error)")
  }
  let reencoded: Data
  do {
    reencoded = try makeEncoder().encode(again)
  } catch {
    invariantFailed("re-decoded \(T.self) failed to encode: \(error)")
  }
  let thrice: T
  do {
    thrice = try makeDecoder().decode(T.self, from: reencoded)
  } catch {
    invariantFailed("twice-encoded \(T.self) failed to decode: \(error)")
  }
  require(
    thrice == again,
    "\(T.self) changed across a second encode and decode:\n\(String(bytes: encoded, encoding: .utf8) ?? "<invalid UTF-8>")\n\(String(bytes: reencoded, encoding: .utf8) ?? "<invalid UTF-8>")"
  )
}

/// Decodes `data` as `T` the way the app does. Returns nil on any decode
/// failure, which is the expected outcome for most fuzz input.
public func decodeCheckingRoundTrip<T: Codable & Equatable>(
  _ type: T.Type,
  from data: Data
) -> T? {
  guard let value = try? makeDecoder().decode(T.self, from: data) else {
    return nil
  }
  checkRoundTrip(value)
  return value
}

/// Per-process scratch directory for harnesses that must read from a file
/// because the app's entry point takes a URL.
public enum Scratch {
  public static let directory: URL = {
    let base =
      ProcessInfo.processInfo.environment["IDLESCREEN_FUZZ_SCRATCH"].map {
        URL(fileURLWithPath: $0, isDirectory: true)
      } ?? FileManager.default.temporaryDirectory
    let url =
      base
      .appendingPathComponent("idlescreen-fuzz-\(ProcessInfo.processInfo.processIdentifier)")
    try? FileManager.default.createDirectory(
      at: url,
      withIntermediateDirectories: true
    )
    return url
  }()

  /// Overwrites `name` in the scratch directory with `data`. A failed write is
  /// a broken environment, not rejected input, so it traps rather than letting
  /// a run pass without exercising the decoder.
  public static func write(_ data: Data, named name: String) -> URL {
    let url = directory.appendingPathComponent(name)
    do {
      try data.write(to: url)
      return url
    } catch {
      fatalError("fuzz scratch write to \(url.path) failed: \(error)")
    }
  }

  public static func url(named name: String) -> URL {
    directory.appendingPathComponent(name)
  }
}
