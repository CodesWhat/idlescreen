import Testing

@testable import IdleScreenRenderer

@Suite("Shared aquarium frame cache")
@MainActor
struct AquariumFrameCacheTests {
  private let frameBytes =
    IdleScreenAquarium.width * IdleScreenAquarium.height * MemoryLayout<SIMD4<Float>>.stride

  private func address(_ pixels: [SIMD4<Float>]) -> UnsafeRawPointer? {
    pixels.withUnsafeBufferPointer { UnsafeRawPointer($0.baseAddress) }
  }

  @Test func matchingConsumersReuseOneRasterAndTeardownClears() {
    let cache = IdleScreenAquariumFrameCache()
    let first = cache.frame(at: 12, seed: 42)
    #expect(first == cache.frame(at: 12, seed: 42))
    #expect(cache.generatedFrameCount == 1)
    #expect(first != cache.frame(at: 12, seed: 43))
    #expect(cache.generatedFrameCount == 2)
    cache.clear()
    #expect(cache.cachedFrameCount == 0 && cache.cachedByteCount == 0)
  }

  @Test func aFrameBuildsInDonatedStorage() {
    var storage = [SIMD4<Float>](
      repeating: .zero, count: IdleScreenAquarium.width * IdleScreenAquarium.height)
    let donated = address(storage)
    let pixels = IdleScreenAquarium.frame(at: 3, seed: 42, reusing: &storage)
    #expect(address(pixels) == donated)
    #expect(storage.isEmpty)
    #expect(pixels == IdleScreenAquarium.frame(at: 3, seed: 42))
  }

  @Test func oneAnimatedSceneKeepsOnlyItsLatestRaster() {
    let cache = IdleScreenAquariumFrameCache()
    for step in 0..<40 { _ = cache.frame(at: Double(step) * 0.5, seed: 42) }
    #expect(cache.cachedFrameCount == 1)
    #expect(cache.generatedFrameCount == 40)
    #expect(cache.cachedByteCount == frameBytes)
    // Only the current time is retained.
    _ = cache.frame(at: 19.5, seed: 42)
    #expect(cache.generatedFrameCount == 40)
    _ = cache.frame(at: 0, seed: 42)
    #expect(cache.generatedFrameCount == 41)
  }

  @Test func interleavedDistinctScenesStillReuseTheirCurrentFrames() {
    let cache = IdleScreenAquariumFrameCache()
    for step in 0..<6 {
      let time = Double(step)
      let a = cache.frame(at: time, seed: 42)
      let b = cache.frame(at: time, seed: 7)
      // A second pass at the same instant is two cache hits.
      #expect(a == cache.frame(at: time, seed: 42))
      #expect(b == cache.frame(at: time, seed: 7))
    }
    #expect(cache.generatedFrameCount == 12)
    #expect(cache.cachedFrameCount == 2)
  }

  @Test func storageIsReusedOnlyWhenNoSnapshotStillSharesIt() {
    let cache = IdleScreenAquariumFrameCache()
    func renderAndDrop(_ time: Double) -> UnsafeRawPointer? {
      address(cache.frame(at: time, seed: 42))
    }
    let previous = renderAndDrop(1)
    #expect(previous != nil)
    #expect(renderAndDrop(2) == previous)
    #expect(renderAndDrop(3) == previous)

    let retained = cache.frame(at: 4, seed: 42)
    let retainedAddress = address(retained)
    let next = cache.frame(at: 5, seed: 42)
    #expect(address(next) != retainedAddress)
    #expect(retained == IdleScreenAquarium.frame(at: 4, seed: 42))
    #expect(next == IdleScreenAquarium.frame(at: 5, seed: 42))
  }

  @Test func aggregateBytesStayWithinTheLimitAcrossScenes() {
    let cache = IdleScreenAquariumFrameCache(byteLimit: 2 * frameBytes)
    for seed in 0..<5 {
      _ = cache.frame(at: 1, seed: UInt64(seed))
      #expect(cache.cachedByteCount <= 2 * frameBytes)
    }
    #expect(cache.cachedFrameCount == 2)
    // The two newest survive; the oldest was evicted and must re-render.
    let generated = cache.generatedFrameCount
    _ = cache.frame(at: 1, seed: 4)
    _ = cache.frame(at: 1, seed: 3)
    #expect(cache.generatedFrameCount == generated)
    _ = cache.frame(at: 1, seed: 0)
    #expect(cache.generatedFrameCount == generated + 1)
    // One scene larger than the limit is still kept so it can be reused.
    let tiny = IdleScreenAquariumFrameCache(byteLimit: 1)
    _ = tiny.frame(at: 1, seed: 0)
    _ = tiny.frame(at: 1, seed: 0)
    #expect(tiny.generatedFrameCount == 1)
  }
}
