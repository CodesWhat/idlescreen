import CryptoKit
import Darwin
import Foundation

actor IdleScreenPlantedTankStore {
  enum StoreError: Error, Equatable, LocalizedError {
    case staleRevision
    case busy
    case tooLarge
    case savedFileTooLarge
    case invalidDocument
    case invalidExport

    var errorDescription: String? {
      switch self {
      case .staleRevision:
        "The saved tank changed in another window or app. Reopen it before saving."
      case .busy: "Another app is saving this tank. Choose Reopen tank, then repeat the change."
      case .tooLarge: "This tank is too big to save. Remove some items and try again."
      case .savedFileTooLarge:
        "The saved tank is too big to open. IdleScreen left the file alone. Move it somewhere else, then choose Reopen tank to start a new tank."
      case .invalidDocument:
        "IdleScreen can't read the saved tank and left the file alone. Move it somewhere else, then choose Reopen tank to start a new tank."
      case .invalidExport:
        "This change couldn't be saved. The saved tank is unchanged, and Reopen tank goes back to it."
      }
    }

    /// The saved file itself is the problem, so reopening reads the same thing until the file is moved.
    var isDamagedFile: Bool { self == .invalidDocument || self == .savedFileTooLarge }
  }

  struct Snapshot: Sendable {
    let data: Data?
    let revision: String?
  }

  private struct Header: Decodable {
    struct Tank: Decodable {
      let format: String
      let schemaVersion: Int
    }
    let schemaVersion: Int
    let tank: Tank
  }

  let fileURL: URL
  private let maximumBytes = 4_194_304

  init(fileURL: URL) { self.fileURL = fileURL }

  func read() throws -> Snapshot {
    let handle: FileHandle
    do {
      handle = try FileHandle(forReadingFrom: fileURL)
    } catch {
      let failure = error as NSError
      if failure.domain == NSCocoaErrorDomain,
        [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(failure.code)
      {
        return Snapshot(data: nil, revision: nil)
      }
      throw error
    }
    defer { try? handle.close() }
    let data = try handle.read(upToCount: maximumBytes + 1) ?? Data()
    guard data.count <= maximumBytes else { throw StoreError.savedFileTooLarge }
    try validate(data)
    return Snapshot(data: data, revision: digest(data))
  }

  func write(_ data: Data, expectedRevision: String?) throws -> String {
    // The same checks as a read, but a failure here is our own export, not the saved file.
    do {
      try validate(data)
    } catch StoreError.invalidDocument {
      throw StoreError.invalidExport
    }
    try FileManager.default.createDirectory(
      at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    let descriptor = Darwin.open(
      fileURL.appendingPathExtension("lock").path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW,
      mode_t(0o600))
    guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    defer { _ = Darwin.close(descriptor) }
    guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else { throw StoreError.busy }
    defer { _ = flock(descriptor, LOCK_UN) }
    guard try read().revision == expectedRevision else { throw StoreError.staleRevision }
    try data.write(to: fileURL, options: .atomic)
    return digest(data)
  }

  private func validate(_ data: Data) throws {
    guard data.count <= maximumBytes else { throw StoreError.tooLarge }
    guard let header = try? JSONDecoder().decode(Header.self, from: data),
      header.schemaVersion == 1, header.tank.schemaVersion == 1,
      header.tank.format == "idlescreen.aquarium"
    else { throw StoreError.invalidDocument }
  }

  private func digest(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }
}
