import AppKit
import Foundation
import IdleScreenRenderer
import Testing

@MainActor
private final class FakeAquarium3DSurface: IdleScreenSaverAquarium3DSurface {
  enum Script { case succeed, failLoad, hang }

  let hostView = NSView(frame: .zero)
  var onProcessTerminated: (@MainActor () -> Void)?
  var script = Script.succeed
  private(set) var released = false
  private(set) var appliedPerformance: IdleScreenSaverAquarium3DPerformance?
  private(set) var resumed = false
  private(set) var restoredBytes: Int?

  func load(sceneURL: URL) async throws {
    switch script {
    case .succeed: return
    case .failLoad:
      throw IdleScreenAquariumWebSurface.SurfaceError.runtimeUnavailable("WebGL unavailable: test")
    case .hang:
      try await Task.sleep(for: .seconds(60))
    }
  }

  func restoreCheckpoint(_ data: Data) async throws { restoredBytes = data.count }

  func applyPerformance(_ performance: IdleScreenSaverAquarium3DPerformance) async throws {
    appliedPerformance = performance
  }

  func resume() async throws { resumed = true }

  func releaseResources() {
    released = true
    hostView.removeFromSuperview()
  }
}

@MainActor
@Suite("Saver 3D aquarium host")
struct IdleScreenSaverAquarium3DHostTests {
  private let missingCheckpoint = URL(fileURLWithPath: "/tmp/idlescreen-no-such-checkpoint.json")

  private func makeHost(
    script: FakeAquarium3DSurface.Script = .succeed,
    sceneURL: URL? = URL(fileURLWithPath: "/tmp/idlescreen-test-scene.html"),
    performance: @escaping () -> IdleScreenSaverAquarium3DPerformance = { .plugged },
    power: PowerBox = PowerBox(),
    surfaces: SurfaceBox
  ) -> IdleScreenSaverAquarium3DHost {
    IdleScreenSaverAquarium3DHost(
      makeSurface: {
        let surface = FakeAquarium3DSurface()
        surface.script = script
        surfaces.all.append(surface)
        return surface
      },
      sceneURL: { sceneURL },
      performance: performance,
      observePower: { handler in
        power.handler = handler
        power.observerCount += 1
        return { power.handler = nil }
      })
  }

  @MainActor
  final class PowerBox {
    var handler: (@MainActor () -> Void)?
    var observerCount = 0
  }

  @MainActor
  final class SurfaceBox {
    fileprivate var all: [FakeAquarium3DSurface] = []
  }

  private func settle(_ host: IdleScreenSaverAquarium3DHost) async {
    for _ in 0..<200 where host.phase == .loading { await Task.yield() }
  }

  @Test("engage loads, applies the performance budget, resumes, and reaches running")
  func engageRuns() async throws {
    let boxes = SurfaceBox()
    let host = makeHost(performance: { .conserving }, surfaces: boxes)
    let container = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 400))

    host.engage(in: container, checkpointURL: missingCheckpoint)
    #expect(host.phase == .loading)
    #expect(host.isPresenting)
    #expect(container.subviews.count == 1)

    await settle(host)
    let surface = try #require(boxes.all.first)
    #expect(host.phase == .running)
    #expect(surface.resumed)
    #expect(surface.appliedPerformance == .conserving)
    #expect(surface.hostView.alphaValue == 1)

    host.engage(in: container, checkpointURL: missingCheckpoint)
    #expect(boxes.all.count == 1)
    host.teardown()
  }

  @Test("a power change while running re-applies the budget, and teardown stops observing")
  func powerChangeReappliesBudget() async throws {
    let boxes = SurfaceBox()
    let power = PowerBox()
    var current = IdleScreenSaverAquarium3DPerformance.plugged
    let host = makeHost(performance: { current }, power: power, surfaces: boxes)
    let container = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 400))
    host.engage(in: container, checkpointURL: missingCheckpoint)
    await settle(host)
    let surface = try #require(boxes.all.first)
    #expect(surface.appliedPerformance == .plugged)

    current = .conserving
    let handler = try #require(power.handler)
    handler()
    for _ in 0..<200 where surface.appliedPerformance != .conserving { await Task.yield() }
    #expect(surface.appliedPerformance == .conserving)

    host.teardown()
    #expect(power.handler == nil)
  }

  @Test("a failed load falls back to the pixel tank and stays failed until teardown")
  func failedLoadFallsBack() async throws {
    let boxes = SurfaceBox()
    let host = makeHost(script: .failLoad, surfaces: boxes)
    let container = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 400))

    host.engage(in: container, checkpointURL: missingCheckpoint)
    await settle(host)
    let surface = try #require(boxes.all.first)
    #expect(host.phase == .failed)
    #expect(!host.isPresenting)
    #expect(surface.released)
    #expect(container.subviews.isEmpty)

    host.engage(in: container, checkpointURL: missingCheckpoint)
    #expect(boxes.all.count == 1)

    host.teardown()
    #expect(host.phase == .idle)
  }

  @Test("a web process crash after running falls back to the pixel tank")
  func processCrashFallsBack() async throws {
    let boxes = SurfaceBox()
    let host = makeHost(surfaces: boxes)
    let container = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 400))
    host.engage(in: container, checkpointURL: missingCheckpoint)
    await settle(host)
    let surface = try #require(boxes.all.first)
    #expect(host.phase == .running)

    surface.onProcessTerminated?()

    #expect(host.phase == .failed)
    #expect(!host.isPresenting)
    #expect(surface.released)
    #expect(container.subviews.isEmpty)
  }

  @Test("a missing runtime resource fails without creating a surface")
  func missingRuntimeFails() {
    let boxes = SurfaceBox()
    let host = makeHost(sceneURL: nil, surfaces: boxes)
    host.engage(
      in: NSView(frame: .zero), checkpointURL: missingCheckpoint)
    #expect(host.phase == .failed)
    #expect(boxes.all.isEmpty)
  }

  @Test("teardown during loading releases the surface and returns to idle")
  func teardownWhileLoading() async throws {
    let boxes = SurfaceBox()
    let host = makeHost(script: .hang, surfaces: boxes)
    let container = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 400))
    host.engage(in: container, checkpointURL: missingCheckpoint)
    await Task.yield()
    let surface = try #require(boxes.all.first)
    #expect(host.phase == .loading)

    host.teardown()

    #expect(host.phase == .idle)
    #expect(surface.released)
    #expect(container.subviews.isEmpty)
    #expect(!host.isPresenting)
  }

  @Test("start/stop cycles each build and release exactly one surface")
  func repeatedCyclesDoNotLeak() async throws {
    let boxes = SurfaceBox()
    let host = makeHost(surfaces: boxes)
    let container = NSView(frame: NSRect(x: 0, y: 0, width: 640, height: 400))
    for _ in 0..<3 {
      host.engage(in: container, checkpointURL: missingCheckpoint)
      await settle(host)
      host.teardown()
    }
    #expect(boxes.all.count == 3)
    #expect(boxes.all.allSatisfy { $0.released })
    #expect(container.subviews.isEmpty)
  }

  @Test("the conserving budget is slower and smaller than the plugged one")
  func budgets() {
    #expect(IdleScreenSaverAquarium3DPerformance.plugged.framesPerSecond == 30)
    #expect(
      IdleScreenSaverAquarium3DPerformance.conserving.framesPerSecond
        < IdleScreenSaverAquarium3DPerformance.plugged.framesPerSecond)
    #expect(
      IdleScreenSaverAquarium3DPerformance.conserving.rasterCeiling
        < IdleScreenSaverAquarium3DPerformance.plugged.rasterCeiling)
  }
}
