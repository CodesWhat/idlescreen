import Foundation

/// Panorama consumers share their scene time and snapshot. Each distinct seed
/// keeps only its latest raster, so an animating tank holds one frame instead
/// of a history. A byte bound caps what several active scenes can hold, and an
/// evicted or superseded raster's storage renders the next frame when nothing
/// else still references it.
@MainActor
final class IdleScreenAquariumFrameCache {
  static let shared = IdleScreenAquariumFrameCache()
  /// Four scenes.
  static let defaultByteLimit =
    4 * IdleScreenAquarium.width * IdleScreenAquarium.height * MemoryLayout<SIMD4<Float>>.stride

  private struct Entry {
    var time: TimeInterval
    let seed: UInt64
    var pixels: [SIMD4<Float>]
    var bytes: Int { pixels.count * MemoryLayout<SIMD4<Float>>.stride }
  }
  /// Least recently used first.
  private var entries: [Entry] = []
  let byteLimit: Int
  private(set) var generatedFrameCount = 0
  var cachedFrameCount: Int { entries.count }
  var cachedByteCount: Int { entries.reduce(0) { $0 + $1.bytes } }

  init(byteLimit: Int = IdleScreenAquariumFrameCache.defaultByteLimit) {
    self.byteLimit = byteLimit
  }

  func frame(at time: TimeInterval, seed: UInt64) -> [SIMD4<Float>] {
    let time = time.isFinite ? max(0, time) : 0
    var storage: [SIMD4<Float>] = []
    var entry: Entry
    if let index = entries.firstIndex(where: { $0.seed == seed }) {
      entry = entries.remove(at: index)
      if entry.time == time {
        entries.append(entry)
        return entry.pixels
      }
      // The scene advanced: its superseded raster becomes the render target.
      swap(&storage, &entry.pixels)
    } else {
      entry = .init(time: time, seed: seed, pixels: [])
    }
    entry.time = time
    let needed =
      IdleScreenAquarium.width * IdleScreenAquarium.height * MemoryLayout<SIMD4<Float>>.stride
    while !entries.isEmpty, cachedByteCount + needed > byteLimit {
      var evicted = entries.removeFirst()
      if storage.isEmpty { swap(&storage, &evicted.pixels) }
    }
    entry.pixels = IdleScreenAquarium.frame(at: time, seed: seed, reusing: &storage)
    generatedFrameCount += 1
    entries.append(entry)
    return entry.pixels
  }

  func clear() {
    entries = []
  }
}
