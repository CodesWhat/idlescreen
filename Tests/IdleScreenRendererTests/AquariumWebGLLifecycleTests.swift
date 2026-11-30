import AppKit
import Foundation
import Testing
import WebKit

@testable import IdleScreenRenderer

/// Hosted runners cap live WebGL contexts per process, so a surface that outlives its test starves
/// every later one (PR #81: after the first "WebGL unavailable", every later case failed).
extension WebGLSurfaceSuites {
  @Suite(
    "Aquarium WebGL context lifecycle", .timeLimit(.minutes(5)),
    .enabled("WebGL is unavailable on this runner") { await WebGLCapability.shouldRun() })
  @MainActor
  struct AquariumWebGLLifecycleTests {
    @Test func disposeLosesTheLiveWebGLContext() async throws {
      let surface = IdleScreenAquariumWebSurface()
      defer { surface.releaseResources() }
      try await surface.loadRetryingTransientWebGLFailure(
        sceneURL: #require(IdleScreenAquariumRuntime.sceneURL))
      let before = try await surface.view.evaluateJavaScript(
        """
        (() => {
          const canvas = document.querySelector('canvas');
          window.__probe = canvas.getContext('webgl2') || canvas.getContext('webgl');
          return window.__probe ? (window.__probe.isContextLost() ? 'lost' : 'live') : 'none';
        })()
        """)
      #expect(before as? String == "live")
      let after = try await surface.view.evaluateJavaScript(
        "window.idleScreenScene.dispose(); window.__probe.isContextLost()")
      #expect(after as? Bool == true)
    }

    @Test(.enabled(if: WebGLCapability.stressTestsEnabled, WebGLCapability.stressSkipReason))
    func fiftySurfacesReleaseEveryWebViewAndContext() async throws {
      var released: [WeakView] = []
      for _ in 0..<50 {
        let surface = IdleScreenAquariumWebSurface()
        released.append(WeakView(surface.view))
        try await surface.loadRetryingTransientWebGLFailure(
          sceneURL: #require(IdleScreenAquariumRuntime.sceneURL))
        try await surface.shutdown()
      }
      for _ in 0..<40 where released.contains(where: { $0.view != nil }) {
        try await Task.sleep(for: .milliseconds(50))
      }
      #expect(released.filter { $0.view != nil }.count == 0)
    }

    /// Hosted runners cap WebGL contexts, so each torn-down surface has to give back its web view and
    /// its WebContent process, which owns the page's GPU connection. A retain cycle through the
    /// message handlers or a navigation delegate would keep both alive for the rest of the run.
    @Test func sequentialSurfacesReleaseTheirWebViewsAndWebContentProcesses() async throws {
      var released: [WeakView] = []
      var processes: [pid_t] = []
      for _ in 0..<6 {
        let surface = IdleScreenAquariumWebSurface()
        defer { surface.releaseResources() }
        released.append(WeakView(surface.view))
        try await surface.loadRetryingTransientWebGLFailure(
          sceneURL: #require(IdleScreenAquariumRuntime.sceneURL))
        if let process = Self.webContentProcess(of: surface.view) { processes.append(process) }
        try await surface.shutdown()
      }
      for _ in 0..<300
      where released.contains(where: { $0.view != nil }) || processes.contains(where: Self.isAlive)
      {
        try await Task.sleep(for: .milliseconds(50))
      }
      #expect(released.filter { $0.view != nil }.isEmpty, "a torn-down surface kept its web view")
      #expect(
        processes.filter(Self.isAlive).isEmpty, "a torn-down surface kept its WebContent process")
    }

    @Test func aFailedLoadStillFreesItsWebViewOnceReleased() async throws {
      let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
        "idlescreen-webgl-\(UUID().uuidString)", isDirectory: true)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: directory) }
      let page = directory.appendingPathComponent("index.html")
      try "<!doctype html><title>no scene</title>".write(
        to: page, atomically: true, encoding: .utf8)
      var probe = WeakView(nil)
      do {
        let surface = IdleScreenAquariumWebSurface()
        probe = WeakView(surface.view)
        // A page with no scene fails without WebGL, so this ignores an earlier
        // process-wide WebGL loss and always exercises the real failure.
        await #expect(throws: IdleScreenAquariumWebSurface.SurfaceError.self) {
          try await surface.loadRetryingTransientWebGLFailure(
            sceneURL: page, tracker: WebGLProcessLoss.Tracker(),
            policy: .init(isHostedCI: false, requireWebGL: false), hideWebGL: false)
        }
        #expect(surface.state == .failed)
        surface.releaseResources()
      }
      for _ in 0..<40 where probe.view != nil {
        try await Task.sleep(for: .milliseconds(50))
      }
      #expect(probe.view == nil)
    }

    @Test func surfaceDroppedWithoutReleaseStillFreesItsWebView() async throws {
      var probe = WeakView(nil)
      do {
        let surface = IdleScreenAquariumWebSurface()
        probe = WeakView(surface.view)
        try await surface.loadRetryingTransientWebGLFailure(
          sceneURL: #require(IdleScreenAquariumRuntime.sceneURL))
        try await surface.resume()
      }
      for _ in 0..<40 where probe.view != nil {
        try await Task.sleep(for: .milliseconds(50))
      }
      #expect(probe.view == nil)
    }

    @Test func retryHelperOnlyRetriesWebGLContextFailures() async throws {
      let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
        "idlescreen-webgl-\(UUID().uuidString)", isDirectory: true)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: directory) }
      let page = directory.appendingPathComponent("index.html")
      try "<!doctype html><title>no scene</title>".write(
        to: page, atomically: true, encoding: .utf8)
      let surface = IdleScreenAquariumWebSurface()
      defer { surface.releaseResources() }
      var attempts = 0
      // Fresh tracker and local policy: this tests the retry decision itself,
      // not WebGL, so an earlier process-wide loss must not skip it.
      await #expect(throws: IdleScreenAquariumWebSurface.SurfaceError.self) {
        try await surface.loadRetryingTransientWebGLFailure(
          sceneURL: page, tracker: WebGLProcessLoss.Tracker(),
          policy: .init(isHostedCI: false, requireWebGL: false), hideWebGL: false,
          onAttempt: { attempts += 1 })
      }
      #expect(attempts == 1, "a non-WebGL failure was retried")
      #expect(surface.state == .failed)
    }

    /// WebKit's private process identifier for the view, read through KVC only when the view
    /// answers it. Without it the test still checks the view is freed.
    private static func webContentProcess(of view: WKWebView) -> pid_t? {
      let key = "_webProcessIdentifier"
      guard view.responds(to: NSSelectorFromString(key)) else { return nil }
      let identifier = (view.value(forKey: key) as? NSNumber)?.int32Value ?? 0
      return identifier > 0 ? identifier : nil
    }

    private static func isAlive(_ process: pid_t) -> Bool {
      kill(process, 0) == 0 || errno == EPERM
    }

    private struct WeakView {
      weak var view: WKWebView?
      init(_ view: WKWebView?) { self.view = view }
    }
  }
}
