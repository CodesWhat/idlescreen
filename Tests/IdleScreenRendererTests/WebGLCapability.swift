import AppKit
import Foundation
import Testing
import WebKit

@testable import IdleScreenRenderer

/// Whether this host can create a WebGL context at all. Hosted macOS runners sometimes have none
/// for the whole test process, which fails every WebGL-dependent test the same way no matter what
/// the code does. The probe loads the bundled aquarium once per process and caches the answer.
///
/// Suites gate with `.enabled("WebGL is unavailable on this runner") { await WebGLCapability.shouldRun() }`.
///
/// `xcodebuild test` hides the caller's environment from the test process and forwards only
/// variables prefixed `TEST_RUNNER_` (with the prefix stripped), so each variable below is set as
/// `TEST_RUNNER_<name>`. `scripts/test-modern-schemes.sh` does that for CI.
///
/// - `IDLESCREEN_REQUIRE_WEBGL=1`: an unavailable probe doesn't skip, so the suites run and fail.
/// - `IDLESCREEN_RUN_WEBGL_STRESS=1`: run the many-surface stress tests on a hosted runner too.
/// - `IDLESCREEN_FORCE_NO_WEBGL=1`: test-only hook that hides WebGL from every page the helper loads.
enum WebGLCapability {
  private actor Probe {
    private var result: Bool?

    func isAvailable() async -> Bool {
      if let result { return result }
      let value = await Self.run()
      result = value
      if !value {
        print(
          "IdleScreen test: WebGL unavailable on this host; "
            + (WebGLCapability.requireWebGL
              ? "IDLESCREEN_REQUIRE_WEBGL=1 so the WebGL suites run and will fail"
              : "WebGL suites skipped (set IDLESCREEN_REQUIRE_WEBGL=1 to fail instead)"))
      }
      return value
    }

    @MainActor
    private static func run() async -> Bool {
      guard let sceneURL = IdleScreenAquariumRuntime.sceneURL else { return false }
      let surface = IdleScreenAquariumWebSurface()
      defer { surface.releaseResources() }
      surface.view.frame = NSRect(x: 0, y: 0, width: 320, height: 180)
      do {
        // Same transient-refusal retry the suites use, so one bad first context isn't a verdict.
        try await surface.loadRetryingTransientWebGLFailure(sceneURL: sceneURL)
        try await surface.shutdown()
        return true
      } catch {
        return !WebGLCapability.isWebGLUnavailable(error)
      }
    }
  }

  /// Only the specific WebGL-context failure counts as "unavailable". Any other failure (a scene
  /// that doesn't initialize, a navigation error) leaves the suites enabled so their own loads
  /// report it instead of being skipped.
  static func isWebGLUnavailable(_ error: any Error) -> Bool {
    guard case IdleScreenAquariumWebSurface.SurfaceError.runtimeUnavailable(let detail) = error
    else { return false }
    return detail.hasPrefix("WebGL unavailable")
  }

  private static let probe = Probe()

  static var forcedUnavailable: Bool {
    ProcessInfo.processInfo.environment["IDLESCREEN_FORCE_NO_WEBGL"] == "1"
  }

  /// Hides WebGL from a page the way a runner without it does, so every load fails with the real
  /// "WebGL unavailable" error. Applied by the test load helper when `IDLESCREEN_FORCE_NO_WEBGL=1`.
  @MainActor static var hideWebGLScript: WKUserScript {
    WKUserScript(
      source: """
        (() => {
          const original = HTMLCanvasElement.prototype.getContext;
          HTMLCanvasElement.prototype.getContext = function (type, ...rest) {
            if (!/webgl/i.test(String(type))) return original.call(this, type, ...rest);
            // Hiding WebGL must not blind the refusal recorder when it is the outer wrapper.
            window.__idleScreenWatchWebGLCanvas?.(this);
            return null;
          };
        })();
        """, injectionTime: .atDocumentStart, forMainFrameOnly: true)
  }

  /// Records why WebKit refused a context. The scene only shows a generic "could not start", so the
  /// load helper reads this list to log the real reason when a hosted runner fails.
  ///
  /// `webglcontextcreationerror` fires on the canvas and doesn't bubble, so a canvas that isn't in
  /// the document (the scene creates detached ones) never reaches a `window` listener. The script
  /// wraps `getContext` on `HTMLCanvasElement` and `OffscreenCanvas` and listens on each canvas
  /// that asks for WebGL. The `window` capture listener still covers attached canvases; a
  /// `WeakSet` of seen events records an event once when both listeners see it.
  /// `window.__idleScreenWatchWebGLCanvas` lets `hideWebGLScript` attach the same listener when it
  /// is the outer wrapper and never calls through.
  @MainActor static var creationErrorScript: WKUserScript {
    WKUserScript(
      source: """
        (() => {
          const record = (event) => {
            if (seenEvents.has(event)) return;
            seenEvents.add(event);
            (window.__idleScreenWebGLCreationErrors ||= []).push(String(event.statusMessage || ''));
          };
          const seenEvents = new WeakSet();
          const watched = new WeakSet();
          const watch = (canvas) => {
            if (watched.has(canvas)) return;
            watched.add(canvas);
            canvas.addEventListener('webglcontextcreationerror', record);
          };
          window.__idleScreenWatchWebGLCanvas = watch;
          window.addEventListener('webglcontextcreationerror', record, true);
          const wrap = (Canvas) => {
            const original = Canvas.prototype.getContext;
            Canvas.prototype.getContext = function (type, ...rest) {
              if (/webgl/i.test(String(type))) watch(this);
              return original.call(this, type, ...rest);
            };
          };
          wrap(HTMLCanvasElement);
          if (typeof OffscreenCanvas !== 'undefined') wrap(OffscreenCanvas);
        })();
        """, injectionTime: .atDocumentStart, forMainFrameOnly: true)
  }

  static var requireWebGL: Bool {
    ProcessInfo.processInfo.environment["IDLESCREEN_REQUIRE_WEBGL"] == "1"
  }

  /// Stress tests create dozens of surfaces in a loop and take minutes on a hosted runner's virtual
  /// GPU. They run everywhere except hosted CI, where they run only when asked for explicitly.
  static var stressTestsEnabled: Bool {
    let environment = ProcessInfo.processInfo.environment
    guard environment["GITHUB_ACTIONS"] == "true" else { return true }
    return environment["IDLESCREEN_RUN_WEBGL_STRESS"] == "1" || requireWebGL
  }

  static let stressSkipReason: Comment =
    "WebGL stress tests are slow on the hosted runner's virtual GPU; set IDLESCREEN_RUN_WEBGL_STRESS=1 or IDLESCREEN_REQUIRE_WEBGL=1 to run them on CI"

  /// True when the dependent tests should run: WebGL works, or the host demands it so a missing
  /// context must show up as failures.
  static func shouldRun() async -> Bool {
    let available = await probe.isAvailable()
    return available || requireWebGL
  }
}

@Suite("WebGL capability classification")
struct WebGLCapabilityClassificationTests {
  @Test func onlyTheWebGLContextFailureIsUnavailable() {
    typealias Failure = IdleScreenAquariumWebSurface.SurfaceError
    #expect(
      WebGLCapability.isWebGLUnavailable(
        Failure.runtimeUnavailable("WebGL unavailable: no context")))
    #expect(
      !WebGLCapability.isWebGLUnavailable(Failure.runtimeUnavailable("scene did not initialize")))
    #expect(!WebGLCapability.isWebGLUnavailable(URLError(.badURL)))
  }
}

/// Loads a fixture page with the diagnostic scripts installed and runs JavaScript against it, so
/// the recorder is tested without needing a real WebGL context.
@MainActor
private final class CreationErrorFixture: NSObject, WKNavigationDelegate {
  private let webView: WKWebView
  private var loaded: CheckedContinuation<Void, any Error>?

  init(scripts: [WKUserScript]) {
    let configuration = WKWebViewConfiguration()
    for script in scripts { configuration.userContentController.addUserScript(script) }
    webView = WKWebView(frame: .zero, configuration: configuration)
    super.init()
    webView.navigationDelegate = self
  }

  func load() async throws {
    try await withCheckedThrowingContinuation { continuation in
      loaded = continuation
      webView.loadHTMLString("<!doctype html><html><body></body></html>", baseURL: nil)
    }
  }

  /// Runs `script` (a function body returning a JSON-encodable value) and returns its JSON text.
  func json(_ script: String) async throws -> String {
    let wrapped = "JSON.stringify((() => { \(script) })())"
    let value = try await webView.evaluateJavaScript(wrapped)
    return try #require(value as? String)
  }

  func release() {
    webView.navigationDelegate = nil
    webView.stopLoading()
    webView.configuration.userContentController.removeAllUserScripts()
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    loaded?.resume()
    loaded = nil
  }

  func webView(
    _ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error
  ) {
    loaded?.resume(throwing: error)
    loaded = nil
  }
}

@Suite("WebGL creation error script")
@MainActor
struct WebGLCreationErrorScriptTests {
  /// An unknown context type that still matches `/webgl/i`: the script treats it as WebGL, but the
  /// browser returns null without trying a real context, so a runner's own refusal can't add an
  /// entry that these exact-match checks would trip over.
  private static let fixtureType = "webgl-fixture"

  private static let dispatchRefusal = """
    const refuse = (target) => target.dispatchEvent(
      new WebGLContextEvent('webglcontextcreationerror', { statusMessage: 'fixture refusal' }));
    """

  private func makeFixture(
    hidingWebGL: Bool = false, hideFirst: Bool = false
  ) async throws -> CreationErrorFixture {
    var scripts = [WebGLCapability.creationErrorScript]
    if hidingWebGL {
      if hideFirst {
        scripts.insert(WebGLCapability.hideWebGLScript, at: 0)
      } else {
        scripts.append(WebGLCapability.hideWebGLScript)
      }
    }
    let fixture = CreationErrorFixture(scripts: scripts)
    try await fixture.load()
    return fixture
  }

  @Test(.timeLimit(.minutes(1)))
  func recordsARefusalFromADetachedCanvas() async throws {
    let fixture = try await makeFixture()
    defer { fixture.release() }
    let recorded = try await fixture.json(
      """
      \(Self.dispatchRefusal)
      const canvas = document.createElement('canvas');
      canvas.getContext('\(Self.fixtureType)');
      refuse(canvas);
      return window.__idleScreenWebGLCreationErrors;
      """)
    #expect(recorded == #"["fixture refusal"]"#)
  }

  @Test(.timeLimit(.minutes(1)))
  func recordsAnAttachedCanvasEventOnce() async throws {
    let fixture = try await makeFixture()
    defer { fixture.release() }
    let recorded = try await fixture.json(
      """
      \(Self.dispatchRefusal)
      const canvas = document.createElement('canvas');
      document.body.appendChild(canvas);
      canvas.getContext('\(Self.fixtureType)');
      refuse(canvas);
      return window.__idleScreenWebGLCreationErrors;
      """)
    #expect(recorded == #"["fixture refusal"]"#)
  }

  @Test(.timeLimit(.minutes(1)))
  func aTwoDimensionalContextAttachesNoListener() async throws {
    let fixture = try await makeFixture()
    defer { fixture.release() }
    let recorded = try await fixture.json(
      """
      \(Self.dispatchRefusal)
      const canvas = document.createElement('canvas');
      canvas.getContext('2d');
      refuse(canvas);
      return window.__idleScreenWebGLCreationErrors || [];
      """)
    #expect(recorded == "[]")
  }

  @Test(.timeLimit(.minutes(1)), arguments: [false, true])
  func stillRecordsWhenWebGLIsHidden(hideFirst: Bool) async throws {
    let fixture = try await makeFixture(hidingWebGL: true, hideFirst: hideFirst)
    defer { fixture.release() }
    let result = try await fixture.json(
      """
      \(Self.dispatchRefusal)
      const canvas = document.createElement('canvas');
      const context = canvas.getContext('webgl');
      refuse(canvas);
      return { context, errors: window.__idleScreenWebGLCreationErrors };
      """)
    #expect(result == #"{"context":null,"errors":["fixture refusal"]}"#)
  }
}
