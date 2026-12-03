import CoreGraphics
import Foundation
import MetalKit
import Testing

@testable import IdleScreenRenderer

@Suite("Aquarium framing and frame clock")
struct AquariumPresentationTests {
  @MainActor
  @Test func aquariumRequestsSixtyFramesFromTheFirstPreviewFrame() throws {
    #expect(IdleScreenProceduralPatterns.framesPerSecond(patternRawValue: "aquarium") == 60)
    let view = MTKView(frame: .init(x: 0, y: 0, width: 384, height: 216))
    var configuration = IdleScreenRendererConfiguration.default
    configuration.patternRawValue = "aquarium"
    let renderer = try IdleScreenRenderer(
      metalView: view, configuration: configuration, automaticallyDraws: false)
    defer { renderer.shutdown() }
    #expect(renderer.preferredFramesPerSecond(at: 0) == 60)
    #expect(view.preferredFramesPerSecond == 60)
  }

  @Test func explicitFrameTimeWinsAndRetainsLongRunningFractions() {
    let first = IdleScreenAquariumFrameClock.resolve(explicit: 30_000_000.125, automatic: 0)
    let second = IdleScreenAquariumFrameClock.resolve(explicit: 30_000_000.125, automatic: 99)
    #expect(first == second)
    #expect(first == 30_000_000.125)
    #expect(first.truncatingRemainder(dividingBy: 1) == 0.125)
    #expect(IdleScreenAquariumFrameClock.resolve(explicit: .nan, automatic: 0) == 0)
    #expect(IdleScreenAquariumFrameClock.resolve(explicit: nil, automatic: 7) == 7)
  }

  @MainActor
  private func drawnFrameCounts(reduceMotion: Bool) throws -> (first: Int, second: Int) {
    let view = MTKView(frame: .init(x: 0, y: 0, width: 384, height: 216))
    var configuration = IdleScreenRendererConfiguration.default
    configuration.patternRawValue = "aquarium"
    configuration.reduceMotion = reduceMotion
    let renderer = try IdleScreenRenderer(
      metalView: view, configuration: configuration, automaticallyDraws: false)
    defer { renderer.shutdown() }
    let cache = IdleScreenAquariumFrameCache.shared
    #expect(renderer.draw(at: 0))
    let first = cache.generatedFrameCount
    #expect(renderer.draw(at: 500))
    #expect(renderer.proceduralDebugState?.instanceCount == 384 * 216)
    return (first, cache.generatedFrameCount)
  }

  @MainActor
  @Test func reducedMotionHoldsTheTankStill() throws {
    let counts = try drawnFrameCounts(reduceMotion: true)
    #expect(counts.second == counts.first)
  }

  @MainActor
  @Test func animatedTankAdvancesBetweenDraws() throws {
    let counts = try drawnFrameCounts(reduceMotion: false)
    #expect(counts.second > counts.first)
  }

  @Test(arguments: [
    CGSize(width: 200, height: 400), CGSize(width: 2_000, height: 500),
    CGSize(width: 800, height: 450),
  ])
  func fittedContentPreservesProportions(size: CGSize) {
    let framing = IdleScreenAquariumFraming(logicalSize: size, viewport: .full, worldWidth: 384)
    let rect = framing.contentRect
    #expect(abs((rect.width * size.width) / (rect.height * size.height) - 384.0 / 216) < 0.0001)
    #expect(framing.coordinate(u: 0.5, v: 0.5)?.x == 192)
    #expect(framing.coordinate(u: 0.5, v: 0.5)?.y == 108)
    #expect(framing.columns * framing.rows <= 1152 * 432)
  }

  @Test func wideDisplayExposesMoreWorldWithoutGrowingSprites() {
    let framing = IdleScreenAquariumFraming(
      logicalSize: .init(width: 768, height: 216), viewport: .full, worldWidth: 768)
    #expect(framing.contentRect.width == 1)
    #expect(framing.contentRect.height == 1)
    #expect(framing.coordinate(u: 0.75, v: 0.5)?.x == 576)
  }
}
