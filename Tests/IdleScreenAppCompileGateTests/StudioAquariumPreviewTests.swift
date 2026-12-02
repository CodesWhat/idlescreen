import AppKit
import Foundation
import IdleScreenRenderer
import Testing

@MainActor
private final class FakePreviewSurface: IdleScreenStudioAquariumPreviewSurface {
  let hostView = NSView()
  var onProcessTerminated: (@MainActor () -> Void)?
  var loadError: (any Error)?
  var restoreError: (any Error)?
  var holdLoad = false
  private var loadContinuation: CheckedContinuation<Void, Never>?
  private(set) var events: [String] = []
  private(set) var restored: [Data] = []
  private(set) var budgets: [(fps: Double, ceiling: Int)] = []
  private(set) var releaseCount = 0
  var released: Bool { releaseCount > 0 }

  func load(sceneURL: URL) async throws {
    events.append("load")
    if holdLoad { await withCheckedContinuation { loadContinuation = $0 } }
    if let loadError { throw loadError }
  }

  func finishLoad() {
    loadContinuation?.resume()
    loadContinuation = nil
  }

  func restoreCheckpoint(_ data: Data) async throws {
    events.append("restore")
    restored.append(data)
    if let restoreError { throw restoreError }
  }

  func applyBudget(framesPerSecond: Double, rasterCeiling: Int) async throws {
    events.append("budget")
    budgets.append((framesPerSecond, rasterCeiling))
  }

  func resume() async throws { events.append("resume") }

  func releaseResources() { releaseCount += 1 }
}

@Suite("Studio aquarium preview", .serialized, .timeLimit(.minutes(1)))
@MainActor
struct StudioAquariumPreviewTests {
  private let sceneURL = URL(fileURLWithPath: "/tmp/index.html")

  private func waitFor(
    _ preview: IdleScreenStudioAquariumPreview, _ phase: IdleScreenStudioAquariumPreview.Phase
  ) async {
    for _ in 0..<500 where preview.phase != phase { await Task.yield() }
  }

  @Test func startLoadsRestoresTheCheckpointAppliesTheBudgetAndRuns() async {
    let surface = FakePreviewSurface()
    let checkpoint = Data("checkpoint".utf8)
    let preview = IdleScreenStudioAquariumPreview(
      makeSurface: { surface }, sceneURL: { sceneURL }, readCheckpoint: { checkpoint })
    preview.start()
    #expect(preview.phase == .loading && preview.isPresenting)
    await waitFor(preview, .running)
    #expect(preview.phase == .running)
    #expect(preview.hostView === surface.hostView)
    #expect(surface.restored == [checkpoint])
    #expect(surface.budgets.count == 1)
    #expect(surface.budgets.first?.fps == 30 && surface.budgets.first?.ceiling == 648)
    #expect(surface.events == ["load", "restore", "budget", "resume"])
    #expect(!surface.released)
  }

  @Test func noCheckpointSkipsTheRestoreAndKeepsTheDefaultPreset() async {
    let surface = FakePreviewSurface()
    let preview = IdleScreenStudioAquariumPreview(
      makeSurface: { surface }, sceneURL: { sceneURL }, readCheckpoint: { nil })
    preview.start()
    await waitFor(preview, .running)
    #expect(preview.phase == .running)
    #expect(surface.events == ["load", "budget", "resume"])
  }

  @Test func aRejectedCheckpointIsLoggedAndTheTankStillRuns() async {
    let surface = FakePreviewSurface()
    surface.restoreError = IdleScreenAquariumWebSurface.SurfaceError.invalidState
    let preview = IdleScreenStudioAquariumPreview(
      makeSurface: { surface }, sceneURL: { sceneURL }, readCheckpoint: { Data("bad".utf8) })
    preview.start()
    await waitFor(preview, .running)
    #expect(preview.phase == .running)
    #expect(surface.events == ["load", "restore", "budget", "resume"])
  }

  @Test func aMissingSceneFailsWithoutCreatingASurface() {
    var created = 0
    let preview = IdleScreenStudioAquariumPreview(
      makeSurface: {
        created += 1
        return FakePreviewSurface()
      }, sceneURL: { nil }, readCheckpoint: { nil })
    preview.start()
    #expect(preview.phase == .failed && created == 0 && preview.hostView == nil)
    preview.stop()
    #expect(preview.phase == .idle)
  }

  @Test func aFailedLoadReleasesTheSurfaceAndStaysFailedUntilStop() async {
    let surface = FakePreviewSurface()
    surface.loadError = IdleScreenAquariumWebSurface.SurfaceError.runtimeUnavailable("WebGL")
    var created = 0
    let preview = IdleScreenStudioAquariumPreview(
      makeSurface: {
        created += 1
        return surface
      }, sceneURL: { sceneURL }, readCheckpoint: { nil })
    preview.start()
    await waitFor(preview, .failed)
    #expect(preview.phase == .failed && !preview.isPresenting)
    #expect(surface.released && preview.hostView == nil)
    preview.start()
    #expect(preview.phase == .failed && created == 1)
    preview.stop()
    #expect(preview.phase == .idle)
    preview.start()
    #expect(created == 2)
    preview.stop()
  }

  @Test func startIsANoOpWhileLoadingOrRunning() async {
    let surface = FakePreviewSurface()
    var created = 0
    let preview = IdleScreenStudioAquariumPreview(
      makeSurface: {
        created += 1
        return surface
      }, sceneURL: { sceneURL }, readCheckpoint: { nil })
    preview.start()
    preview.start()
    await waitFor(preview, .running)
    preview.start()
    #expect(created == 1 && preview.phase == .running)
    preview.stop()
  }

  @Test func stopDuringLoadingReleasesAndALateCompletionChangesNothing() async {
    let surface = FakePreviewSurface()
    surface.holdLoad = true
    let preview = IdleScreenStudioAquariumPreview(
      makeSurface: { surface }, sceneURL: { sceneURL }, readCheckpoint: { Data("x".utf8) })
    preview.start()
    await Task.yield()
    #expect(preview.phase == .loading)
    preview.stop()
    #expect(preview.phase == .idle && surface.released && preview.hostView == nil)
    surface.finishLoad()
    for _ in 0..<50 { await Task.yield() }
    #expect(preview.phase == .idle)
    #expect(surface.restored.isEmpty && !surface.events.contains("resume"))
  }

  @Test func terminationDuringLoadFailsOnceAndALateLoadErrorIsDropped() async {
    let surface = FakePreviewSurface()
    surface.holdLoad = true
    surface.loadError = IdleScreenAquariumWebSurface.SurfaceError.runtimeUnavailable("late")
    let preview = IdleScreenStudioAquariumPreview(
      makeSurface: { surface }, sceneURL: { sceneURL }, readCheckpoint: { nil })
    preview.start()
    await Task.yield()
    surface.onProcessTerminated?()
    #expect(preview.phase == .failed && surface.releaseCount == 1)
    surface.finishLoad()
    for _ in 0..<50 { await Task.yield() }
    #expect(preview.phase == .failed && surface.releaseCount == 1)
    preview.stop()
  }

  @Test func aLateFailureAfterStopDoesNotChangeThePhase() async {
    let surface = FakePreviewSurface()
    surface.holdLoad = true
    surface.loadError = IdleScreenAquariumWebSurface.SurfaceError.stopped
    let preview = IdleScreenStudioAquariumPreview(
      makeSurface: { surface }, sceneURL: { sceneURL }, readCheckpoint: { nil })
    preview.start()
    await Task.yield()
    preview.stop()
    surface.finishLoad()
    for _ in 0..<50 { await Task.yield() }
    #expect(preview.phase == .idle)
  }

  @Test func webProcessTerminationFailsAndReleases() async {
    let surface = FakePreviewSurface()
    let preview = IdleScreenStudioAquariumPreview(
      makeSurface: { surface }, sceneURL: { sceneURL }, readCheckpoint: { nil })
    preview.start()
    await waitFor(preview, .running)
    let terminated = surface.onProcessTerminated
    #expect(terminated != nil)
    terminated?()
    #expect(preview.phase == .failed && surface.released && preview.hostView == nil)
    preview.start()
    #expect(preview.phase == .failed)
    preview.stop()
  }

  @Test(
    arguments: [
      ("aquarium", IdleScreenRendererMode.generative, false, false, true),
      ("aquarium", .camera, false, false, false),
      ("pixelMaterials", .generative, false, false, false),
      ("aquarium", .generative, true, false, false),
      ("aquarium", .generative, false, true, false),
    ])
  func shouldPresentOnlyForTheMotionAquariumOnANonQuietDisplay(
    pattern: String, mode: IdleScreenRendererMode, quiet: Bool, reduceMotion: Bool,
    expected: Bool
  ) {
    #expect(
      IdleScreenStudioAquariumPreview.shouldPresent(
        patternRawValue: pattern, mode: mode, isQuietDisplay: quiet, reduceMotion: reduceMotion)
        == expected)
  }

  @Test func theDefaultCheckpointReaderIsEmptyInTheCompileGate() async {
    #expect(await IdleScreenStudioAquariumPreview.readEditorCheckpoint() == nil)
  }
}
