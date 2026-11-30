import Foundation
import Testing

@testable import IdleScreenRenderer

@Suite("Aquarium shared scene clock")
@MainActor
struct AquariumSceneClockTests {
  /// A manually advanced wall clock. Reference-date seconds, so the tick grid
  /// lines up with whole multiples of the cadence.
  final class Wall {
    var seconds: TimeInterval
    init(_ seconds: TimeInterval) { self.seconds = seconds }
    var date: Date { Date(timeIntervalSinceReferenceDate: seconds) }
  }

  private let cadence = 0.25

  private func clock(_ wall: Wall) -> IdleScreenAquariumSceneClock {
    IdleScreenAquariumSceneClock(cadence: cadence, now: { wall.date })
  }

  @Test func consumersInOneTickShareOneFrameIDAndDate() {
    let wall = Wall(100.01)
    let clock = clock(wall)
    let first = clock.sample()
    wall.seconds = 100.12
    let second = clock.sample()
    wall.seconds = 100.2499
    let third = clock.sample()
    #expect(first == second && second == third)
    #expect(first.date == Date(timeIntervalSinceReferenceDate: 100))
    #expect(clock.publishedCount == 1)
    wall.seconds = 100.25
    let next = clock.sample()
    #expect(next.frameID == first.frameID + 1)
    #expect(next.date == Date(timeIntervalSinceReferenceDate: 100.25))
    #expect(clock.publishedCount == 2)
  }

  @Test func theClockNeverRunsBackwardsAndSkipsMissedTicks() {
    let wall = Wall(50.3)
    let clock = clock(wall)
    let start = clock.sample()
    wall.seconds = 52.6
    let jumped = clock.sample()
    #expect(jumped.frameID > start.frameID + 1)
    wall.seconds = 10
    #expect(clock.sample() == jumped)
    wall.seconds = .nan
    #expect(clock.sample() == jumped)
  }

  @Test func staggeredConsumersRenderOneWorldRasterPerTick() {
    let wall = Wall(1_000_000)
    let clock = clock(wall)
    let cache = IdleScreenAquariumFrameCache()
    // Three views whose callbacks interleave, some just either side of a boundary.
    let offsets: [[TimeInterval]] = [
      [0.00, 0.2501, 0.5001],
      [0.10, 0.2499, 0.4999],
      [0.24, 0.3000, 0.5100],
    ]
    var seenTimes: [Double: Set<Double>] = [:]
    let schedule = offsets.enumerated().flatMap { view, times in times.map { (view, $0) } }
      .sorted { $0.1 < $1.1 }
    var ticks = Set<UInt64>()
    for (_, offset) in schedule {
      wall.seconds = 1_000_000 + offset
      let sample = clock.sample()
      ticks.insert(sample.frameID)
      let elapsed = clock.elapsed()
      seenTimes[Double(sample.frameID), default: []].insert(elapsed)
      _ = cache.frame(at: elapsed, seed: 42)
    }
    #expect(seenTimes.values.allSatisfy { $0.count == 1 })
    #expect(clock.publishedCount == ticks.count)
    // One raster per distinct tick no matter how many consumers asked.
    #expect(cache.generatedFrameCount == ticks.count)
    #expect(ticks.count == 3)
  }

  @Test func advancingTicksInvalidateTheRaster() {
    let wall = Wall(2_000_000)
    let clock = clock(wall)
    let cache = IdleScreenAquariumFrameCache()
    func render() -> [SIMD4<Float>] { cache.frame(at: clock.elapsed(), seed: 42) }
    let first = render()
    wall.seconds += 0.1
    #expect(render() == first)
    #expect(cache.generatedFrameCount == 1)
    wall.seconds += 0.2
    #expect(render() != first)
    #expect(cache.generatedFrameCount == 2)
  }

  @Test func elapsedFollowsTheCanonicalTickNotTheCallersInstant() {
    let wall = Wall(5_000_000.1)
    let clock = clock(wall)
    #expect(clock.elapsed() == 5_000_000)
    wall.seconds = 5_000_000.2
    #expect(clock.elapsed() == 5_000_000)
    wall.seconds = 5_000_000.3
    #expect(clock.elapsed() == 5_000_000.25)
  }

  @Test func theLastConsumerLeavingResetsTheClock() {
    let wall = Wall(6_000_000)
    let clock = clock(wall)
    let first = clock.register()
    let second = clock.register()
    #expect(clock.consumerCount == 2)
    let before = clock.sample()
    clock.unregister(first)
    wall.seconds -= 100
    #expect(clock.sample() == before)
    clock.unregister(second)
    #expect(clock.consumerCount == 0)
    #expect(clock.sample().frameID < before.frameID)
  }

  @Test func explicitTimeStaysExactForDeterministicCaptures() {
    #expect(IdleScreenAquariumFrameClock.resolve(explicit: 123.456, automatic: 9) == 123.456)
  }
}
