import AppKit
import Foundation
import IdleScreenCore
import IdleScreenRenderer
import Testing

@MainActor
private final class FakePreviewSurface: IdleScreenStudioAquariumPreviewSurface {
  let hostView = NSView()
  var onProcessTerminated: (@MainActor () -> Void)?
  var loadError: (any Error)?
  var restoreError: (any Error)?
  var holdLoad = false
  var failsHoldStill = false
  var failsPause = false
  var onResume: (@MainActor () -> Void)?
  private var loadContinuation: CheckedContinuation<Void, Never>?
  private var loadDidEnter = false
  private var loadEnteredWaiter: CheckedContinuation<Void, Never>?
  private(set) var events: [String] = []
  private(set) var restored: [Data] = []
  private(set) var budgets: [(fps: Double, ceiling: Int)] = []
  private(set) var releaseCount = 0
  var released: Bool { releaseCount > 0 }

  struct StubFailure: Error {}

  /// Returns once `load` has been entered, including when that happened before the call.
  func waitForLoadEntered() async {
    if loadDidEnter { return }
    await withCheckedContinuation { loadEnteredWaiter = $0 }
  }

  func load(sceneURL: URL) async throws {
    events.append("load")
    loadDidEnter = true
    loadEnteredWaiter?.resume()
    loadEnteredWaiter = nil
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

  private(set) var presentations: [IdleScreenAquariumWebSurface.Presentation] = []
  func present(_ presentation: IdleScreenAquariumWebSurface.Presentation) async throws {
    presentations.append(presentation)
  }
  func shrimpStock() async throws -> [IdleScreenAquariumWebSurface.StockAnimal] { [] }
  func applyBudget(framesPerSecond: Double, rasterCeiling: Int) async throws {
    events.append("budget")
    budgets.append((framesPerSecond, rasterCeiling))
  }

  func resume() async throws {
    events.append("resume")
    onResume?()
  }

  func pause() async throws {
    events.append("pause")
    if failsPause { throw StubFailure() }
  }

  func holdStill() async throws {
    events.append("holdStill")
    if failsHoldStill { throw StubFailure() }
  }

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
      makeSurface: { surface }, sceneURL: { sceneURL }, readCheckpoint: { checkpoint },
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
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

  @Test func theFirstFrameUsesTheSelectedViewBeforeResume() async {
    let surface = FakePreviewSurface()
    let preview = IdleScreenStudioAquariumPreview(
      makeSurface: { surface }, sceneURL: { sceneURL }, readCheckpoint: { Data([1]) },
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
    let initial = IdleScreenAquariumWebSurface.Presentation(view: "macro", shrimpID: "shrimp-1")
    surface.onResume = { [weak surface] in
      #expect(surface?.presentations == [initial])
    }
    preview.start { initial }
    await waitFor(preview, .running)
    #expect(preview.phase == .running)
    #expect(surface.presentations == [initial])
  }

  @Test func quietHoursChangeResidentsWithoutRestartingThePreview() async throws {
    let surface = FakePreviewSurface()
    let preview = IdleScreenStudioAquariumPreview(
      makeSurface: { surface }, sceneURL: { sceneURL }, readCheckpoint: { nil },
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
    let agents = IdleScreenAgentIntegrationConfiguration(
      codexEnabled: true, claudeEnabled: true, quietHours: .init(startMinute: 600, endMinute: 601))
    let aquarium = IdleScreenConfiguration.default.creative.aquarium
    let start = try #require(
      Calendar.current.date(
        from: DateComponents(
          year: 2026, month: 12, day: 20, hour: 10)))
    func at(_ offset: TimeInterval) -> IdleScreenAquariumWebSurface.Presentation {
      aquarium.presentation(isPrimary: true, agents: agents, at: start.addingTimeInterval(offset))
    }
    preview.start { at(-1) }
    await waitFor(preview, .running)
    for offset: TimeInterval in [-1, 0, 1, 59, 60] {
      await preview.update(at(offset))
    }
    #expect(surface.presentations.map(\.jelly) == ["idle", "off", "idle"])
    #expect(surface.presentations.map(\.crab) == ["idle", "off", "idle"])
    #expect(surface.events == ["load", "budget", "resume"])
  }

  @Test func startupRechecksPresentationAfterLoadingAndBeforeReveal() async {
    let surface = FakePreviewSurface()
    surface.holdLoad = true
    let preview = IdleScreenStudioAquariumPreview(
      makeSurface: { surface }, sceneURL: { sceneURL }, readCheckpoint: { nil },
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
    var selected = IdleScreenAquariumWebSurface.Presentation(view: "macro", jelly: "idle")
    preview.start { selected }
    await surface.waitForLoadEntered()
    selected = .init(view: "follow", jelly: "idle")
    surface.onResume = { selected = .init(view: "follow", jelly: "off") }
    surface.finishLoad()
    await waitFor(preview, .running)
    #expect(preview.phase == .running)
    #expect(surface.presentations.map(\.view) == ["follow", "follow"])
    #expect(surface.presentations.map(\.jelly) == ["idle", "off"])
  }

  @Test func changingViewsReusesTheRunningTank() async {
    let surface = FakePreviewSurface()
    let preview = IdleScreenStudioAquariumPreview(
      makeSurface: { surface }, sceneURL: { sceneURL }, readCheckpoint: { nil },
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
    preview.start()
    await waitFor(preview, .running)
    await preview.update(.init(view: "macro", shrimpID: "shrimp-1"))
    await preview.update(.init(view: "glyphs", lighting: "warm"))
    #expect(surface.presentations.map(\.view) == ["macro", "glyphs"])
    #expect(surface.events == ["load", "budget", "resume"])
    #expect(preview.phase == .running)
    preview.stop()
    await preview.update(.init(view: "follow"))
    #expect(surface.presentations.count == 2)
  }

  @Test func noCheckpointSkipsTheRestoreAndKeepsTheDefaultPreset() async {
    let surface = FakePreviewSurface()
    let preview = IdleScreenStudioAquariumPreview(
      makeSurface: { surface }, sceneURL: { sceneURL }, readCheckpoint: { nil },
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
    preview.start()
    await waitFor(preview, .running)
    #expect(preview.phase == .running)
    #expect(surface.events == ["load", "budget", "resume"])
  }

  @Test func aRejectedCheckpointIsLoggedAndTheTankStillRuns() async {
    let surface = FakePreviewSurface()
    surface.restoreError = IdleScreenAquariumWebSurface.SurfaceError.invalidState
    let preview = IdleScreenStudioAquariumPreview(
      makeSurface: { surface }, sceneURL: { sceneURL }, readCheckpoint: { Data("bad".utf8) },
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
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
      }, sceneURL: { nil }, readCheckpoint: { nil },
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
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
      }, sceneURL: { sceneURL }, readCheckpoint: { nil },
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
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
      }, sceneURL: { sceneURL }, readCheckpoint: { nil },
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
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
      makeSurface: { surface }, sceneURL: { sceneURL }, readCheckpoint: { Data("x".utf8) },
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
    preview.start()
    await surface.waitForLoadEntered()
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
      makeSurface: { surface }, sceneURL: { sceneURL }, readCheckpoint: { nil },
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
    preview.start()
    await surface.waitForLoadEntered()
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
      makeSurface: { surface }, sceneURL: { sceneURL }, readCheckpoint: { nil },
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
    preview.start()
    await surface.waitForLoadEntered()
    preview.stop()
    surface.finishLoad()
    for _ in 0..<50 { await Task.yield() }
    #expect(preview.phase == .idle)
  }

  @Test func webProcessTerminationFailsAndReleases() async {
    let surface = FakePreviewSurface()
    let preview = IdleScreenStudioAquariumPreview(
      makeSurface: { surface }, sceneURL: { sceneURL }, readCheckpoint: { nil },
      reduceMotion: { false }, observeReduceMotion: { _ in {} })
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
      ("aquarium", IdleScreenRendererMode.generative, false, true),
      ("aquarium", .camera, false, false),
      ("pixelMaterials", .generative, false, false),
      ("aquarium", .generative, true, false),
    ])
  func shouldPresentOnlyForTheAquariumOnANonQuietDisplay(
    pattern: String, mode: IdleScreenRendererMode, quiet: Bool, expected: Bool
  ) {
    #expect(
      IdleScreenStudioAquariumPreview.shouldPresent(
        patternRawValue: pattern, mode: mode, isQuietDisplay: quiet) == expected)
  }

  // MARK: Reduce Motion

  @MainActor
  private final class MotionBox {
    var enabled = false
    var handler: (@MainActor () -> Void)?
    var observerCount = 0
    var stopCount = 0
  }

  private func makeMotionPreview(
    _ surface: FakePreviewSurface, motion: MotionBox
  ) -> IdleScreenStudioAquariumPreview {
    IdleScreenStudioAquariumPreview(
      makeSurface: { surface }, sceneURL: { sceneURL }, readCheckpoint: { nil },
      reduceMotion: { motion.enabled },
      observeReduceMotion: { handler in
        motion.handler = handler
        motion.observerCount += 1
        return {
          motion.handler = nil
          motion.stopCount += 1
        }
      })
  }

  private func fire(_ handler: (@MainActor () -> Void)?) throws {
    let handler = try #require(handler)
    handler()
  }

  private func waitUntil(_ condition: () -> Bool) async {
    for _ in 0..<500 where !condition() { await Task.yield() }
  }

  /// Lets any follow-up the handler started run, for the assertions that nothing happened.
  private func drain() async {
    for _ in 0..<50 { await Task.yield() }
  }

  @Test func reduceMotionOnHoldsOneStillFrameAndNeverResumes() async {
    let surface = FakePreviewSurface()
    let motion = MotionBox()
    motion.enabled = true
    let preview = makeMotionPreview(surface, motion: motion)
    preview.start()
    await waitFor(preview, .running)
    #expect(preview.phase == .running)
    #expect(surface.events == ["load", "budget", "holdStill"])
    #expect(motion.observerCount == 1)
    preview.stop()
  }

  @Test func turningReduceMotionOffWhileRunningResumesOnceAndRepeatsAreNoOps() async throws {
    let surface = FakePreviewSurface()
    let motion = MotionBox()
    motion.enabled = true
    let preview = makeMotionPreview(surface, motion: motion)
    preview.start()
    await waitFor(preview, .running)

    motion.enabled = false
    try fire(motion.handler)
    await waitUntil { surface.events.contains("resume") }
    #expect(surface.events == ["load", "budget", "holdStill", "resume"])
    #expect(preview.phase == .running)

    try fire(motion.handler)
    await drain()
    #expect(surface.events == ["load", "budget", "holdStill", "resume"])
    preview.stop()
  }

  @Test func turningReduceMotionOnWhileRunningPausesOnceAndRepeatsAreNoOps() async throws {
    let surface = FakePreviewSurface()
    let motion = MotionBox()
    let preview = makeMotionPreview(surface, motion: motion)
    preview.start()
    await waitFor(preview, .running)
    #expect(surface.events == ["load", "budget", "resume"])

    motion.enabled = true
    try fire(motion.handler)
    await waitUntil { surface.events.contains("pause") }
    #expect(surface.events == ["load", "budget", "resume", "pause"])

    try fire(motion.handler)
    await drain()
    #expect(surface.events == ["load", "budget", "resume", "pause"])
    #expect(preview.phase == .running)
    preview.stop()
  }

  @Test func reduceMotionTurningOnDuringStartupIsPickedUpOnceRunning() async {
    let surface = FakePreviewSurface()
    let motion = MotionBox()
    surface.onResume = { motion.enabled = true }
    let preview = makeMotionPreview(surface, motion: motion)
    preview.start()
    await waitFor(preview, .running)
    await waitUntil { surface.events.contains("pause") }
    #expect(surface.events == ["load", "budget", "resume", "pause"])
    #expect(preview.phase == .running)
    preview.stop()
  }

  @Test func stopStopsTheReduceMotionObserverExactlyOnce() async {
    let surface = FakePreviewSurface()
    let motion = MotionBox()
    let preview = makeMotionPreview(surface, motion: motion)
    preview.start()
    await waitFor(preview, .running)
    #expect(motion.observerCount == 1)
    preview.stop()
    preview.stop()
    #expect(motion.stopCount == 1 && motion.handler == nil)
  }

  @Test func aStillFrameThatFailsFallsBackAndNeverRegistersTheObserver() async {
    let surface = FakePreviewSurface()
    surface.failsHoldStill = true
    let motion = MotionBox()
    motion.enabled = true
    let preview = makeMotionPreview(surface, motion: motion)
    preview.start()
    await waitFor(preview, .failed)
    #expect(preview.phase == .failed && surface.released && preview.hostView == nil)
    #expect(motion.observerCount == 0)
    preview.stop()
  }

  @Test func aPauseThatFailsAfterReduceMotionTurnsOnFailsThePreviewAndStopsObserving() async throws
  {
    let surface = FakePreviewSurface()
    surface.failsPause = true
    let motion = MotionBox()
    let preview = makeMotionPreview(surface, motion: motion)
    preview.start()
    await waitFor(preview, .running)
    motion.enabled = true
    try fire(motion.handler)
    await waitFor(preview, .failed)
    #expect(preview.phase == .failed && surface.released)
    #expect(motion.stopCount == 1)
    preview.stop()
  }

  @Test func theDefaultCheckpointReaderIsEmptyInTheCompileGate() async {
    #expect(await IdleScreenStudioAquariumPreview.readEditorCheckpoint() == nil)
  }
}
